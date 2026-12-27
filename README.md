# openspec-presets

A minimal, declarative collection of [OpenSpec](https://openspec.dev/docs/presets) 2.4+ process presets and lean custom schemas — plain YAML and Markdown with zero build step and zero stack assumptions.

| Preset | Schema | Artifact Graph | Post-Apply Workflow |
| --- | --- | --- | --- |
| `standard` | `spec-driven` (built-in) | `proposal → specs & design → tasks` | Mechanical checks + fresh adversarial `openspec-verify-change` subagent → critical main-agent triage & fix → sync specs & archive |
| `quick` | `quick` (`schemas/quick/`) | `proposal → specs → tasks` | Drops `design` (`skip_specs: true` for docs/refactors); same adversarial verify → triage → sync & archive loop on behavioral changes (skips subagent on trivial `skip_specs: true` edits) |
| `spike` | `spike` (`schemas/spike/`) | `proposal → tasks` (auto `skip_specs: true`) | Timeboxed discovery (`Question / Criteria` → `Probes / Receipts / Decision`); verifies probe receipts and leaves archival to an explicit human decision |

Built-in `spec-driven` already ships strong planning rules; these presets add only post-apply verification/triage/closure automation and the two lean artifact graphs OpenSpec does not bundle.

## Usage

### Pin from Git (recommended)
```sh
openspec preset add standard quick spike https://github.com/t-silvers/openspec-presets
openspec preset update   # review YAML + schema template diffs before committing
```

### Link a Local Checkout (for authoring presets)
```sh
openspec preset add standard quick spike ../openspec-presets
```

The first preset in `use:` is the default for `openspec new change`; select others per change:

```sh
openspec new change add-auth                  # uses standard (default)
openspec new change fix-cli-typo --preset quick
openspec new change probe-cache --preset spike
openspec new change custom-only --schema spec-driven
```

## Project Overlays, Stores & Offline Use

- **Overlays:** Keep repository-specific `context`, stack rules, and custom hooks in each project's `openspec/config.yaml`. OpenSpec merges preset settings before local settings.
- **Action ID namespace:** Reserve `opsx-` for this collection; prefix local lifecycle action IDs with `<project>-<purpose>` so IDs never collide. Inspect `openspec lifecycle actions --json` (both `.error` and `.presets[].error`) when debugging hooks.
- **Standalone stores:** Presets work identically in registered standalone OpenSpec stores (`openspec store setup` / `--store <id>`).
- **Offline sandboxes:** Run `openspec list` online from the repository root before entering a sandbox so `$XDG_DATA_HOME/openspec/presets/` (default `~/.local/share/openspec/presets/`) is warm and readable.

## Stability & Trust

- **Compatibility floor:** Tested in CI against OpenSpec `2.4.0` and `2.4.1`.
- **Immutable pins:** Published commits on `main` are never force-pushed or rewritten; tagged releases (`v0.1.0`, etc.) mark human-readable review checkpoints, and breaking action-ID or preset removals are documented in release notes.
- **Review updates:** Presets inject instructions into coding agents — review the pinned SHA and `openspec preset update` diff before committing, just as you would any executable dependency.

## Verification

```sh
mise trust && mise install
mise exec -- task check
```

Runs `mise fmt --check`, `shellcheck`, and an offline end-to-end harness ([tests/verify.sh](tests/verify.sh)) against the real `openspec` CLI covering bare preset-only consumers, overlay merge order, `opsx-<preset>-` action-ID uniqueness, custom schema validation, real `openspec archive`, standalone stores, add/update collision rejection, disallowed keys, and read-only offline cache resolution.
