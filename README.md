# openspec-presets

A minimal collection of [OpenSpec Presets](https://openspec.dev/docs/presets) and lightweight schemas with no language or framework assumptions.

> "A preset is a YAML file that holds an OpenSpec setup: a schema, plus any context, rules, operation guidance, and lifecycle actions."
> — [OpenSpec Presets](https://openspec.dev/docs/presets) (introduced in [v2.4.0](https://github.com/Fission-AI/OpenSpec/releases/tag/v2.4.0))

Presets standardize **how** coding agents plan, verify, and archive changes across repositories, keeping repo-specific context in each project and shared specs in [OpenSpec stores](https://openspec.dev/docs/stores).

## Presets

| Preset     | Flow                                | Best for                                       | After apply                                                                                          |
| ---------- | ----------------------------------- | ---------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| `standard` | `proposal → specs & design → tasks` | Everyday features and behavior changes         | Runs checks, an independent verification subagent, triage & fixes, then syncs specs and archives     |
| `quick`    | `proposal → specs → tasks`          | Small fixes and doc updates _(no `design.md`)_ | Same verify-and-archive loop for behavior changes, skipping the subagent on `skip_specs: true` edits |
| `spike`    | `proposal → tasks`                  | Timeboxed experiments _(no spec deltas)_       | Verifies probe receipts and leaves archiving manual                                                  |

## Quickstart

Install [OpenSpec](https://openspec.dev) `2.4+` on every machine and CI runner (`<2.4` ignores presets). With `mise`:

```sh
mise use github:Fission-AI/OpenSpec@2   # install OpenSpec 2.x
openspec --version                      # 2.4+ required
openspec init                           # skip if openspec/ already exists
```

Link only the presets a project needs. Start with `standard` for day-to-day changes, and add `quick` for small fixes or `spike` for timeboxed experiments. When linking multiple presets, whichever is listed first becomes the default. Presets added later are appended to `use:` in `openspec/config.yaml`.

```sh
# Link one preset
openspec preset add standard https://github.com/t-silvers/openspec-presets

# Or link several together
openspec preset add standard quick spike https://github.com/t-silvers/openspec-presets
```

### Starting a change

In chats, use OpenSpec as usual. New changes use the default preset automatically. Name another preset in the prompt to override it:

```text
Propose a change to add OAuth login.
Use the quick preset to fix the CLI help typo.
Start a spike to compare SQLite and DuckDB caching.
```

In the CLI, pass `--preset` for a non-default flow:

```sh
openspec new change add-auth
openspec new change fix-typo --preset quick
openspec new change probe-cache --preset spike
```

## How Presets Are Pinned & Updated

- **Pinned by commit SHA.** `openspec preset add` writes a fixed Git commit SHA into `openspec/config.yaml`. Commit that file so teammates and CI resolve the same version.
- **Fetched once and cached.** OpenSpec downloads the pinned commit on demand into `~/.local/share/openspec/presets/` and never auto-updates. For offline sandboxes, run `openspec list` once online to warm the cache.
- **Immutable history.** Removing or rewriting a pinned commit breaks cold fetches. This repo blocks force-pushes and deletion on `main` so pinned SHAs stay reachable.
- **Public vs. private repos.** Public collections fetch anonymously anywhere. Private collections require Git read credentials (or a CI deploy key) for cold fetches.
- **Updated per consumer.** Newer commits here do not affect linked repos automatically. Update from inside a consumer repo and review the printed diff before committing, as presets guide agents and run `auto` lifecycle actions:

```sh
openspec preset update
```

## Project-Specific Settings

Presets cover the shared workflow. Each repository's `openspec/config.yaml` still owns project-specific settings (`context`, `rules`, `operations`, and `lifecycle`). OpenSpec applies preset settings first, then merges project settings on top.

## Using with OpenSpec Stores

Presets define **how** changes run. [OpenSpec stores](https://openspec.dev/docs/stores) hold **what** shared specs live outside code repos.

- **`repo-local` and `store-optional` projects:** Compose presets and store `references:` in each project's `openspec/config.yaml`. Referencing a store only exposes its specs for reading. It does not inherit the store's presets or configuration:

  ```yaml
  presets:
    - repo: https://github.com/t-silvers/openspec-presets
      sha: <commit-sha>
      use: [standard, quick, spike]
  references:
    - org-specs   # commit private store names in private repos only
  ```

- **Standalone store repos:** A separate Git repository dedicated to specs and changes (a [store](https://openspec.dev/docs/stores)) can link presets in its own `openspec/config.yaml` to govern changes made inside that store.
- **`store-only` projects (`store: <id>`):** A code repo with no local `specs/` or `changes/` delegates all planning to its configured store. It inherits that store's presets automatically and cannot declare `presets:` in its own `config.yaml`.

## Developing & Verifying

Run the verification suite locally (tested in CI against OpenSpec `2.4.0` and `2.4.1`):

```sh
mise trust && mise install
mise exec -- task check
```

To test uncommitted edits to this repo from another project, link the local folder instead of the Git URL:

```sh
openspec preset add standard ../openspec-presets
```
