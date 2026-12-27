#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
scratch=$(mktemp -d)
trap 'chmod -R u+w -- "$scratch" 2>/dev/null || true; rm -rf -- "$scratch"' EXIT

export HOME="$scratch/home"
export XDG_CONFIG_HOME="$scratch/config"
export XDG_DATA_HOME="$scratch/data"
export XDG_CACHE_HOME="$scratch/cache"
export OPENSPEC_TELEMETRY=0
export GIT_CONFIG_GLOBAL="$scratch/gitconfig"
export GIT_CONFIG_NOSYSTEM=1
export GIT_ALLOW_PROTOCOL=file
export GIT_SSH_COMMAND=false
export GIT_SSH_VARIANT=ssh
unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
mkdir -p "$HOME" "$XDG_DATA_HOME" "$scratch/schema-check/openspec/schemas"
git config --global url.file:///dev/null/.insteadOf https://
shopt -s nullglob

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
reject() { ! "$@" > "$scratch/rejected" 2>&1 || fail "Unexpected success: $*"; }

check_inventory() {
  jq -e --args '
    .error == null and
    ([.presets[].name] == $ARGS.positional) and
    all(.presets[]; .error == null) and
    all(.presets[];
      .name as $p |
      all((.hooks // [])[].actions[]; .id | startswith("opsx-\($p)-"))
    ) and
    ([.presets[].hooks[]?.actions[]?.id] | length == (unique | length))
  ' "$@"
}

write_overlay() {
  cat > "$1" <<'YAML'
schema: spec-driven
context: Synthetic project overlay for preset verification.
rules:
  proposal:
    - Name the affected consumer surface.
lifecycle:
  actions:
    project-precheck:
      instructions: Check project prerequisites before applying changes.
    project-review:
      instructions: Check project-specific invariants after applying changes.
  triggers:
    - on: change.apply.before
      action: project-precheck
      mode: auto
    - on: change.apply.completed
      action: project-review
      mode: suggest
YAML
}

write_delta() {
  local dir="$1/specs/$2"
  mkdir -p "$dir"
  cat > "$dir/spec.md" <<EOF
## Purpose

Verify observable $2 capability behavior for isolated preset archiving tests.

## ADDED Requirements

### Requirement: Emit expected $2 status
The system SHALL return deterministic $2 status output for enabled items.

#### Scenario: Enabled item queried
- **GIVEN** an enabled $2 item
- **WHEN** the caller requests its status
- **THEN** the response reports the item as enabled
EOF
}

echo "==> 1. Tracked files contain no absolute host paths"
status=0
git -C "$root" grep -nE '(^|[[:space:][:punct:]])/(User[s]|Volume[s]|hom[e])/' || status=$?
case "$status" in
  0) fail "Tracked files contain absolute host paths" ;;
  1) ;;
  *) fail "git grep failed ($status)" ;;
esac

echo "==> 2. Validate every collection schema under schemas/*/"
(
  cd "$scratch/schema-check"
  for dir in "$root"/schemas/*/; do
    schema=${dir%/}; schema=${schema##*/}
    case "$schema" in
      quick|spike) ;;
      *) fail "Unregistered schema in harness: $schema" ;;
    esac
    cp -R "${dir%/}" openspec/schemas/
    openspec schema validate "$schema" --json | jq -e --arg s "$schema" '.name == $s and .valid' >/dev/null
  done
)

echo "==> 3. Discover presets, verify opsx-<preset>-* uniqueness, overlay merge, strict validation, and real archive"
mkdir -p "$scratch/consumer/openspec"
(
  cd "$scratch/consumer"
  git init -q
  write_overlay openspec/config.yaml

  presets=(standard)
  for f in "$root"/presets/*.yaml; do
    p=${f##*/}; p=${p%.yaml}
    case "$p" in
      standard) ;;
      quick|spike) presets+=("$p") ;;
      *) fail "Unregistered preset in harness: $p" ;;
    esac
  done

  openspec preset add "${presets[@]}" "$root" >/dev/null
  openspec lifecycle actions --json | check_inventory "${presets[@]}" >/dev/null
  openspec doctor >/dev/null

  # --- standard (default) ---
  openspec new change std-feature --json | jq -e '.change.preset == "standard" and .change.schema == "spec-driven"' >/dev/null
  d=openspec/changes/std-feature
  printf '%s\n' '# Proposal' 'Add standard capability.' > "$d/proposal.md"
  printf '%s\n' '# Design' 'Keep implementation direct.' > "$d/design.md"
  printf '%s\n' '# Tasks' '- [x] 1.1 Implement and verify.' > "$d/tasks.md"
  write_delta "$d" std-feature
  openspec instructions apply --change std-feature --json | jq -e '
    .state == "all_done" and ((.missingPrerequisites // []) == []) and .lifecycleError == null and
    ([.lifecycle.before[].id] == ["project-precheck"]) and
    ([.lifecycle.completed[] | [.id, .mode]] == [
      ["opsx-standard-verify", "auto"],
      ["opsx-standard-triage", "auto"],
      ["opsx-standard-archive", "auto"],
      ["project-review", "suggest"]
    ]) and
    (.lifecycle.completed[0].instructions | contains("openspec-verify-change") and contains("adversarial subagent")) and
    (.lifecycle.completed[1].instructions | contains("Fix") and contains("Reject") and contains("Ask User") and contains("CRITICAL")) and
    (.lifecycle.completed[2].instructions | contains("openspec-archive-change") and contains("Sync now"))' >/dev/null
  openspec instructions archive --change std-feature --json | jq -e '
    .lifecycleError == null and
    ([.lifecycle.before[] | [.id, .mode]] == [["opsx-standard-archive-gate", "auto"]])' >/dev/null
  openspec validate --all --strict >/dev/null
  openspec archive std-feature --yes --json | jq -e '.archive.specsUpdated == true' >/dev/null
  test -f openspec/specs/std-feature/spec.md
  openspec validate --all --strict >/dev/null

  # --- quick (behavioral fix, zero design) ---
  openspec new change quick-fix --preset quick --json | jq -e '.change.preset == "quick" and .change.schema == "quick"' >/dev/null
  d=openspec/changes/quick-fix
  openspec instructions proposal --change quick-fix --json | jq -e '.schemaName == "quick" and (.template | contains("## Affected Capabilities"))' >/dev/null
  printf '%s\n' '# Quick Change' 'Fix one narrow behavior.' > "$d/proposal.md"
  printf '%s\n' '# Tasks' '- [x] 1.1 Fix and test.' > "$d/tasks.md"
  write_delta "$d" quick-fix
  openspec status --change quick-fix --json | jq -e '
    .schemaName == "quick" and .isPlanningComplete and
    ([.artifacts[] | [.id, .status]] == [["proposal", "done"], ["specs", "done"], ["tasks", "done"]])' >/dev/null
  openspec instructions apply --change quick-fix --json | jq -e '
    .state == "all_done" and ((.missingPrerequisites // []) == []) and .lifecycleError == null and
    ([.lifecycle.completed[] | [.id, .mode]] == [
      ["opsx-quick-verify", "auto"],
      ["opsx-quick-triage", "auto"],
      ["opsx-quick-archive", "auto"],
      ["project-review", "suggest"]
    ]) and
    (.lifecycle.completed[0].instructions | contains("openspec-verify-change") and contains("skip_specs: true"))' >/dev/null
  openspec instructions archive --change quick-fix --json | jq -e '
    .lifecycleError == null and ([.lifecycle.before[].id] == ["opsx-quick-archive-gate"])' >/dev/null
  openspec validate --all --strict >/dev/null
  openspec archive quick-fix --yes --json | jq -e '.archive.specsUpdated == true' >/dev/null
  test -f openspec/specs/quick-fix/spec.md
  openspec validate --all --strict >/dev/null

  # --- quick (doc-only with skip_specs: true) ---
  openspec new change quick-docs --preset quick --json >/dev/null
  d=openspec/changes/quick-docs
  printf '%s\n' '# Quick Change' 'Clarify README wording.' > "$d/proposal.md"
  printf '%s\n' '# Tasks' '- [x] 1.1 Update README.' > "$d/tasks.md"
  printf 'skip_specs: true\n' >> "$d/.openspec.yaml"
  openspec status --change quick-docs --json | jq -e '
    .isPlanningComplete and
    ([.artifacts[] | [.id, .status]] == [["proposal", "done"], ["specs", "skipped"], ["tasks", "done"]])' >/dev/null
  openspec instructions apply --change quick-docs --json | jq -e '.state == "all_done" and ((.missingPrerequisites // []) == [])' >/dev/null
  openspec validate --all --strict >/dev/null
  openspec archive quick-docs --yes --json | jq -e '.archive.specsUpdated == false' >/dev/null
  openspec validate --all --strict >/dev/null

  # --- spike (auto skip_specs, proposal -> tasks, no auto-archive) ---
  openspec new change spike-probe --preset spike --json | jq -e '.change.preset == "spike" and .change.schema == "spike"' >/dev/null
  d=openspec/changes/spike-probe
  grep -qx 'skip_specs: true' "$d/.openspec.yaml"
  openspec instructions apply --change spike-probe --json | jq -e '(.missingPrerequisites | sort) == ["proposal", "tasks"]' >/dev/null
  openspec instructions proposal --change spike-probe --json | jq -e '
    .template | contains("## Question") and contains("## Timebox") and contains("## Success & Abort Criteria")' >/dev/null
  openspec instructions tasks --change spike-probe --json | jq -e '
    .template | contains("## Probes") and contains("## Observed Receipts vs. Hypotheses") and contains("## Decision & Promotion Path")' >/dev/null
  printf '%s\n' '# Spike Proposal' 'Evaluate cache behavior.' > "$d/proposal.md"
  printf '%s\n' '# Spike Tasks & Receipts' '- [x] 1.1 Run probe and record decision.' > "$d/tasks.md"
  openspec status --change spike-probe --json | jq -e '
    .isPlanningComplete and ([.artifacts[] | [.id, .status]] == [["proposal", "done"], ["tasks", "done"]])' >/dev/null
  openspec instructions apply --change spike-probe --json | jq -e '
    .state == "all_done" and ((.missingPrerequisites // []) == []) and .lifecycleError == null and
    ([.lifecycle.completed[].id] == ["opsx-spike-verify-receipts", "project-review"])' >/dev/null
  openspec instructions archive --change spike-probe --json | jq -e '
    .lifecycleError == null and ([.lifecycle.before[].id] == ["opsx-spike-archive-gate"])' >/dev/null
  openspec validate --all --strict >/dev/null
  openspec archive spike-probe --yes --json | jq -e '.archive.specsUpdated == false' >/dev/null
  openspec validate --all --strict >/dev/null

  # --- explicit schema-only receives local settings alone ---
  openspec new change local-only --schema spec-driven --json | jq -e '.change.preset == null and .change.schema == "spec-driven"' >/dev/null
  openspec instructions apply --change local-only --json | jq -e '
    .lifecycleError == null and ([.lifecycle.completed[].id] == ["project-review"])' >/dev/null
)

echo "==> 4. Bare preset-only consumer (no local schema or context in config.yaml)"
mkdir -p "$scratch/bare-consumer/openspec"
(
  cd "$scratch/bare-consumer"
  git init -q
  : > openspec/config.yaml
  openspec preset add standard quick spike "$root" >/dev/null
  ! grep -q '^schema:' openspec/config.yaml || fail "Expected preset-only config without top-level schema"
  openspec new change bare-quick --preset quick --json | jq -e '.change.preset == "quick" and .change.schema == "quick"' >/dev/null
  d=openspec/changes/bare-quick
  printf '%s\n' '# Quick Change' 'Verify preset-only config.' > "$d/proposal.md"
  printf '%s\n' '# Tasks' '- [x] 1.1 Done.' > "$d/tasks.md"
  printf 'skip_specs: true\n' >> "$d/.openspec.yaml"
  openspec validate --all --strict >/dev/null
  openspec archive bare-quick --yes --json | jq -e '.archive.specsUpdated == false' >/dev/null
)

echo "==> 5. Standalone openspec store links presets cleanly"
(
  openspec store setup test-store --path "$scratch/my-store" --no-init-git --json </dev/null >/dev/null
  cd "$scratch/my-store"
  write_overlay openspec/config.yaml
  openspec preset add standard quick spike "$root" >/dev/null
  openspec lifecycle actions --store test-store --json | check_inventory standard quick spike >/dev/null
  openspec new change store-probe --preset spike --store test-store --json |
    jq -e '.change.preset == "spike" and .change.schema == "spike"' >/dev/null
  printf '%s\n' '# Spike' 'Store probe.' > openspec/changes/store-probe/proposal.md
  printf '%s\n' '# Tasks' '- [x] 1.1 Done.' > openspec/changes/store-probe/tasks.md
  openspec validate --all --strict --store test-store >/dev/null
  openspec archive store-probe --yes --store test-store --json | jq -e '.archive.specsUpdated == false' >/dev/null
)

echo "==> 6. Lifecycle action collisions and disallowed preset keys are rejected"
mkdir -p "$scratch/collision/openspec"
(
  cd "$scratch/collision"
  git init -q
  cat > openspec/config.yaml <<'YAML'
schema: spec-driven
lifecycle:
  actions:
    opsx-standard-triage:
      instructions: Intentional duplicate action ID.
  triggers:
    - on: change.apply.completed
      action: opsx-standard-triage
      mode: suggest
YAML
  cp openspec/config.yaml "$scratch/collision-orig.yaml"
  reject openspec preset add standard "$root"
  grep -Fq 'opsx-standard-triage' "$scratch/rejected"
  cmp "$scratch/collision-orig.yaml" openspec/config.yaml

  printf 'schema: spec-driven\n' > openspec/config.yaml
  openspec preset add standard "$root" >/dev/null
  openspec new change col-change >/dev/null
  write_delta openspec/changes/col-change col-change
  sed -n '/^lifecycle:/,$p' "$scratch/collision-orig.yaml" >> openspec/config.yaml
  openspec lifecycle actions --json > "$scratch/col-inv.json"
  if check_inventory standard < "$scratch/col-inv.json" >/dev/null 2>&1; then
    fail "check_inventory accepted a colliding preset"
  fi
  jq -e '.presets[0].error | tostring | contains("opsx-standard-triage")' "$scratch/col-inv.json" >/dev/null
  reject openspec validate --all --strict

  mkdir -p "$scratch/bad-collection/presets"
  printf 'schema: spec-driven\n' > openspec/config.yaml
  for field in 'store: {}' 'references: []' 'githubCopilot: {}' 'presets: []'; do
    printf 'schema: spec-driven\n%s\n' "$field" > "$scratch/bad-collection/presets/invalid.yaml"
    reject openspec preset add invalid "$scratch/bad-collection"
    grep -Fq "sets ${field%%:*}, which a preset can't set" "$scratch/rejected"
  done
)

echo "==> 7. Pinned Git fetch, read-only offline cache, preset update diff, and update collision rejection"
mkdir -p "$scratch/git-consumer/openspec" "$scratch/remotes/collection.git"
(
  cd "$scratch/git-consumer"
  git init -q
  write_overlay openspec/config.yaml

  export PRESET_GIT_ROOT="$scratch/remotes" PRESET_GIT_LOG="$scratch/git-requests"
  unset PRESET_GIT_OFFLINE GIT_SSH_COMMAND
  export GIT_SSH="$scratch/local-git-ssh"
  cat > "$GIT_SSH" <<'SH'
#!/bin/sh
set -eu
host=; cmd=
for arg do host=$cmd; cmd=$arg; done
[ "$host $cmd" = "git@presets.test git-upload-pack 'collection.git'" ] || { echo "unexpected: $host $cmd" >&2; exit 1; }
printf 'collection.git\n' >> "$PRESET_GIT_LOG"
[ "${PRESET_GIT_OFFLINE:-}" != 1 ] || { echo "offline" >&2; exit 1; }
exec git-upload-pack "$PRESET_GIT_ROOT/collection.git"
SH
  chmod +x "$GIT_SSH"

  col="$PRESET_GIT_ROOT/collection.git"
  git -C "$col" init -q
  cp -R "$root/presets" "$root/schemas" "$col/"
  git -C "$col" add .
  git -C "$col" -c user.name='Tests' -c user.email=tests@example.invalid commit -qm 'v1'

  url=git@presets.test:collection.git
  openspec preset add standard quick "$url" >/dev/null
  openspec list --json >/dev/null

  (
    export PRESET_GIT_OFFLINE=1
    chmod -R a-w "$XDG_DATA_HOME"
    : > "$PRESET_GIT_LOG"
    openspec new change offline-quick --preset quick --json |
      jq -e '.change.preset == "quick" and .change.schema == "quick"' >/dev/null
    openspec instructions proposal --change offline-quick --json |
      jq -e '.template | contains("## Affected Capabilities")' >/dev/null
    [[ ! -s "$PRESET_GIT_LOG" ]] || fail "Warm read-only cache attempted Git access"
    chmod -R u+w "$XDG_DATA_HOME"
    XDG_DATA_HOME="$scratch/cold-data" reject openspec list --json
    jq -e 'any(.status[]; .code == "preset_download_failed")' "$scratch/rejected" >/dev/null
  )

  printf '\n# Updated preset note\n' >> "$col/presets/standard.yaml"
  printf '\n## Updated template note\n' >> "$col/schemas/quick/templates/proposal.md"
  git -C "$col" add .
  git -C "$col" -c user.name='Tests' -c user.email=tests@example.invalid commit -qm 'v2'
  openspec preset update "$url" > "$scratch/update.diff"
  grep -F '+# Updated preset note' "$scratch/update.diff" >/dev/null
  grep -F '+## Updated template note' "$scratch/update.diff" >/dev/null

  # Upstream update colliding with a project-local action ID must fail without mutating config.yaml
  cp openspec/config.yaml "$scratch/pre-collision-config.yaml"
  sed '/^  actions:$/a\
    project-review:\
      instructions: Intentional colliding upstream action.
' "$col/presets/standard.yaml" > "$scratch/colliding-standard.yaml"
  mv "$scratch/colliding-standard.yaml" "$col/presets/standard.yaml"
  git -C "$col" add .
  git -C "$col" -c user.name='Tests' -c user.email=tests@example.invalid commit -qm 'v3-collision'
  reject openspec preset update "$url"
  grep -Fq 'project-review' "$scratch/rejected"
  cmp "$scratch/pre-collision-config.yaml" openspec/config.yaml
)

echo "ALL PRESET & SCHEMA CHECKS PASSED"
