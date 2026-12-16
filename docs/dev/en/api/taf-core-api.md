# taf-core API

`taf-core` is the business API behind the `taf` command. It covers project, Hub, and system capabilities. Many functions read and write files, run external commands, operate git, or install apps.

## Default Variables

Stability: semi-stable.

| Variable | Meaning |
| --- | --- |
| `*default-github-host*` | Default GitHub host, currently `github.com`. |
| `*default-github-owner*` | Default GitHub owner, currently `taffish`. |
| `*default-container-registry*` | Default container registry, currently `ghcr.io`. |
| `*default-docker-base-image*` | Default base image for `taf new --docker`. |
| `*default-index-repository*` | Default index repository. |
| `*default-index-branch*` | Default index branch. |

These variables affect default repositories, images, and index URLs. Changing them affects new projects and default Hub behavior.

## Project API

### `taf.core:project-new`

Stability: stable.

```lisp
(taf.core:project-new name args)
```

Role: create a taf-app project skeleton.

Side effects: creates directories and files.

Return: currently reports mainly through stdout; return value is not a stable contract.

Common errors:

1. Invalid project name.
2. Target directory already exists.
3. Invalid version, release, license, or repo.

### `taf.core:project-check`

Stability: stable.

```lisp
(taf.core:project-check &optional start-dir verbose dependency-check-p)
```

Reads the project and main TAF, then statically checks `docs/interface.cwl` when present. A missing description or valid template passes. An invalid or unsupported description signals an error.

Return fields include:

```text
:root-dir :toml-file :name :kind :version :release :license
:repository-url :command-name :main-path :main-file :help-file
:target-dir :runtime-pipe :runtime-command-mode :container-image
:dependencies :smoke :dockerfile :container-build-platforms
```

The result always includes `:interface-status` (`:missing`, `:template` or `:ready`). For a present file, the additional fields report its profile, revision, coverage, diagnostics and SHA-256. [Project check result](../taf-core/project-check.md#output-project-plist)

Side effects: prints a summary when verbose by default; does not modify files.

### `taf.core:project-compile`

Stability: stable.

```lisp
(taf.core:project-compile &optional args start-dir &rest options)
```

Role: compile the project's main TAF file and return a shell string.

Supported option:

```lisp
:container-backend
```

Side effects: no file writes, but detects external commands and CPU count.

### `taf.core:project-run`

Stability: stable.

```lisp
(taf.core:project-run :args args
                      :start-dir start-dir
                      :container-backend backend
                      :input input
                      :output output
                      :error-output error-output)
```

Role: compile project TAF into a temporary shell script and run it.

Side effects: creates and cleans up a temporary directory, executes shell.

Return:

```lisp
(:exit-code code :stdout stdout :stderr stderr)
```

### `taf.core:project-build`

Stability: stable.

```lisp
(taf.core:project-build :command-p t
                        :image-p nil
                        :backend backend
                        :user-home user-home
                        :system-home system-home
                        :start-dir start-dir
                        :verbose t)
```

Role: build a command wrapper and optional container image.

Side effects:

1. Writes `target/`.
2. Copies a source snapshot.
3. Runs chmod on the wrapper.
4. May rewrite `[dependencies]` for flow projects.
5. Runs Docker or Podman build when `:image-p t`.

Command-wrapper output is content-addressed through a private build manifest.
An unchanged valid wrapper/snapshot returns without rewriting either artifact;
rebuild replacement is staged and rolls back to the last valid pair on failure.
Flow dependency synchronization may rewrite `taffish.toml` before the check,
even when the command result is `:up-to-date`.

Return:

```lisp
(:project project :command command-result :image image-result)
```

The command plist preserves its existing fields and additively reports
`:status`, `:source-sha256`, `:wrapper-sha256`, and `:manifest-file`.

### `taf.core:project-publish`

Stability: semi-stable.

```lisp
(taf.core:project-publish :start-dir start-dir
                          :dry-run t
                          :build-p nil
                          :channel :latest
                          :prompt-p nil
                          :create-repo-p nil
                          :repo-visibility :public
                          :lock-repo-p t
                          :release-p nil
                          :remote-tags remote-tags
                          :commit-message message
                          :verbose t)
```

Role: publish a project to GitHub.

The default `:dry-run t` checks eligibility without publishing. Both planning and publication require the [ready `help-v1` description](../taf-core/project-publish.md).

Publication is version-order-independent: it does not require the current
version to exceed an earlier one. With `:release-p t`, `:channel :latest`
(the default) creates a formal GitHub Release marked Latest; `:pre` creates a
GitHub prerelease without setting Latest; `:no-latest` creates a formal Release
without setting Latest. With `:release-p nil`, publication remains tag-only.

Non-dry-run side effects:

1. `git init`.
2. `git remote add`.
3. `git add/commit/tag/push`.
4. Optional `gh repo create`.
5. Optional `gh release create`.
6. Writes a publish journal under the TAFFISH user home.

Safety note: TAFFISH does not take over GitHub login. Authentication must be configured externally by the user.

Publication uses an inspect/ensure state machine. Repeating the same call after
an interruption resumes matching partial state, while conflicting commit, tag,
repository, policy, or Release identities fail without overwrite. The result
keeps the legacy fields and additionally reports `:outcome`, `:phases`,
`:resumed-p`, `:complete-p`, `:journal-file`, `:warnings`, and `:build-status`.
With `:build-p t`, build is ensured before commit and is skipped after a
matching release commit/tag identity is established.

Retry with the same channel and release intent. A matching existing Release is
not edited and does not reclaim Latest from a later publication. The legacy
`:remote-latest` result is only a remote-tag sorting diagnostic, not the GitHub
Latest designation, and is not used to allow or reject publication.

## Interface API

The view, planning and Flow help functions are semi-stable. Compilation for
isolation and byte decoding are internal adapters. These Lisp interfaces can
evolve independently of the [MCP contract](../../../standards/en/mcp-interface-spec.md).

```lisp
(taf.core:installed-interface-view target &key version (scope :user) user-home system-home)
(taf.core:evaluate-interface-invocation document entry scenario values &optional context)
(taf.core:plan-interface-invocation document entry scenario values &optional context)
```

1. Read the installed version first. Only `:status :ready` carries a verified local `:document`. Keep its profile, revision, source, SHA-256 and review status with the selected installation. The reader neither updates the catalog nor repairs the installation.
2. Select an entry ID and scenario key in the verified `help-v1` document. Pass `values` as a JSON object keyed by input ID. The evaluator returns a JSON object with effective inputs, rule outcomes, logical words when known, risks, gaps and diagnostics. Missing interaction or stream information can limit the plan.
3. Use the planner for wrapper arguments. Inspect the returned plist's `:status`, `:diagnostics`, `:assessment` and any `:collection-restriction`. A ready argument plan grants no permission and runs no command.

Both calls require a previously checked `ready` document. An unknown profile string makes the evaluator signal an error and the planner return `:status "unsupported"` with an empty `:argv`. Missing or non-string profiles give the planner `:status "invalid"`. Neither call replaces full document validation.

When a numerical spelling matters, wrap document and input reads and evaluation in `taf.core:with-interface-number-tokens`. Use `taf.core:parse-unique-json` for the input object. `taf.core:interface-number-lexemes` and `taf.core:interface-default-lexemes` recover recorded spellings from that read. Do not reconstruct them from a rounded number.

### `taf.core:flow-step-help`

```lisp
(taf.core:flow-step-help step &key (scope :user) entry scenario)
```

Pass one step plist from [`analyze-taf-flow`](taffish-core-api.md#taffishcoreanalyze-taf-flow).
Choose the local scope (`:user` or `:system`) and optionally a child entry ID
and scenario key. Inspect the returned plist's `:status`.

| Status | Meaning |
| --- | --- |
| `"dynamic"` | No literal App command to look up. |
| `"unavailable"` | No verified local `help-v1` description. Check `:reason`. |
| `"select-entry"` | No unique entry was selected. Inspect `:candidates`, which can be empty. |
| `"observations"` | Inspect `:help-query`, `:inputs` and `:unresolved-from` for the extent of static option matching. |

An unknown scenario for a matched entry signals an error. The reader cannot
verify what a later shell resolves or whether the App will accept the arguments.

### `taf.core:flow-slot-help`

```lisp
(taf.core:flow-slot-help view process scenario key &optional (trail #()))
```

Pass a ready parent installation view, its selected `help-v1` process object,
the scenario and slot keys, and optionally the vector of ancestors excluding
this parent. A slot outside that scenario signals an error. The JSON result
extends `trail` with the parent. If `helpResolved` is true, use `helpQuery`
for the child. Otherwise inspect `reason` for a missing target, identity or
input mismatch, cycle or depth limit. The parent's `provided` declarations
alone cannot establish an override.

Both helpers read at most one child in the same local scope. They do not
consult the Index, install or repair Apps, forward arguments or run a step.

### `taf.core:compile-isolated-invocation`

```lisp
(taf.core:compile-isolated-invocation kind path args &key command base-command (cpus 1))
```

This internal adapter compiles a program for an isolated `/work` context. Pass the effective positive integer CPU budget as `:cpus` to bind `*CPUS*`. It defaults to 1 and is independent of host CPU detection. The caller enforces the runtime ceiling.
Pass the argument list without the launcher name. For `:file` or `:project`,
supply a workspace TAF file or project directory. For `:app`, pass the verified
installation view's frozen `:main-file` as `path`, its versioned `:artifact`
as `:command` and the binding plan's `:base-command` vector.

The adapter reads local files. It signals errors for invalid paths, a TAF source
over 1 MiB, invalid UTF-8, binding failures, nested `[[taf:` markers or
unsupported container layouts. The returned plist includes `:program`, `:file`,
`:image`, `:backend`, `:source-sha256`, `:manifest-sha256` and `:program-sha256`.
Compilation does not stage files or execute the program. Eligibility checks
and independent user approval remain separate [MCP steps](../taffish-mcp/usage.md).

### `taf.core:decode-utf8-octets`

```lisp
(taf.core:decode-utf8-octets bytes)
```

This internal helper decodes an octet vector into a string in memory.
Malformed or truncated UTF-8 signals an error with a byte offset. It never
substitutes replacement characters or performs file I/O.

## Hub API

### `taf.core:hub-update`

Stability: stable.

Reads a remote or local index, writes `index/current.json` and a snapshot, and returns `:scope`, `:home`, `:source`, `:current-file`, `:snapshot-file`, `:timestamp` and `:bytes`.

The keyword `:sync-interface-catalog` defaults to `nil`. The CLI command `taf update` passes `t` to synchronize the optional catalog advertised by the index. This can download files and update the local catalog cache. With this option, the result also contains an `:interface-catalog` plist. Its `:status` reports catalog success or failure separately from the index update. [Interface catalog](../taf-core/hub-index-query.md#interface-catalog)

### `taf.core:hub-info` / `hub-info-many`

Stability: stable.

Role: resolve package, command, or artifact queries from the local index.

Side effects: prints results when verbose by default; does not modify files.

Return: resolution plist containing `:package-name`, `:version-id`, `:record`, and related fields.

### `taf.core:hub-search`

Stability: stable.

Role: search the local index.

Return: plist containing `:query`, `:terms`, `:total`, and `:matches`.

### `taf.core:hub-install` / `hub-install-many`

Stability: stable.

Role: install Hub apps.

Side effects:

1. Clone or copy source.
2. Call `project-build`.
3. Write install root.
4. Write launcher.
5. Write install metadata.
6. Recursively install dependencies.

Supports `dry-run-p`. Dry-run should not write files.

Optional `:repair-p` defaults to `nil`. With `t`, these APIs preflight the whole
selected set read-only and rebuild only existing indexed identities whose
source, identity, managed paths and fixed source commit pass repair checks.
Verified targets are skipped. Any blocked target prevents batch writes; absent
explicit targets, unknown schemas, private sources and custom launchers are
blocked. Repair does not recursively install dependencies and rejects `:force-p`;
the single-target API also rejects caller-supplied `:record` in repair mode.
Use `:dry-run-p t` to preview; explicit single/multiple repair otherwise applies.
The opt-in result is `taffish.repair-plan/v1`; ordinary-call results are unchanged.
See [repair policy](../taf-core/hub-maintenance.md#explicit-repair) for staging,
backups, validation, rollback and interrupted-journal limits. No MCP repair
parameter or execution entry is added.

Safety note: source URLs are resolved through system config rewrite rules. Installation runs git and build logic.

### `taf.core:hub-install-from-project`

```lisp
(taf.core:hub-install-from-project &key (start-dir (han.os:current-directory))
  (scope :user) user-home system-home system-bin-dir force-p dry-run-p prompt-p (verbose t))
```

This semi-stable entry implements [local project installation](../taf-core/hub-install-uninstall.md).
It checks the project, derives a record from `taffish.toml` and returns the
`hub-install` result. Invalid project metadata signals an error. It skips
Index lookup and automatic dependency installation. Only a bundled interface
is eligible. Use `:dry-run-p t` to preview. By default, installation can copy
and build the project and write launchers and metadata in the selected scope.

### `taf.core:hub-install-all`

Stability: stable.

Role: plan or install all indexed apps selected by kind.

Side effects: same as `hub-install` for each package when `yes-p` is true.

Supports `dry-run-p`; dry-run is the expected default at the CLI and MCP
planner layers. Optional `prune-old-p` removes older local versions only after
successful non-dry-run installation.

By default, `:repair-p t` selects only already-installed index.latest identities
within `:kind` and `:scope`. Truly absent identities are counted and skipped;
existing roots with damaged metadata are blocked. It neither upgrades other
versions nor installs missing apps/dependencies. Use an explicit `hub-install`
target with `:version-id` for one older identity, or `:all-installed-p t` for
all installed versions. Repair rejects `:force-p` and
`:prune-old-p`; it previews unless `:yes-p t` and `:dry-run-p nil`. It uses the
same all-target preflight and `taffish.repair-plan/v1` result as above.

`:all-installed-p` defaults to `nil` and requires `:repair-p t`. With `t`, targets
come from all installed local versions rather than index.latest. Missing or
unresolvable records remain blocked. Kind/scope filtering, preview/yes, and the
existing safety preflight still apply. The repair result adds `selection` with
`index-latest`, `installed-all-versions`, or `explicit`; existing fields and
ordinary-install results are unchanged.

### `taf.core:hub-outdated`

Stability: stable.

Role: compare local install metadata with the local index and report outdated,
current, ahead, missing-index, local-project, or not-installed states.

Side effects: prints when verbose by default; does not modify files.

### `taf.core:hub-upgrade`

Stability: stable.

Role: plan or install newer indexed versions for locally installed apps.

Side effects: same as `hub-install` for outdated packages when `yes-p` is true.
Local/private `local-project` installs are skipped.

Supports `dry-run-p`; dry-run should not write files.

### `taf.core:hub-prune`

Stability: stable.

Role: remove reliably older same-source versions while retaining a valid installed
index.latest. Missing or invalid targets are skipped; private/unknown/conflicting
origins and newer or ambiguously ordered identities are protected.

Side effects:

1. Delete older install roots.
2. Delete older artifact launchers.
3. Refresh the unversioned command alias.

Supports `dry-run-p`. It does not remove Docker/Podman/Apptainer images,
Apptainer caches, or SIF files.

### Package Maintenance Output

Ordinary `hub-install-all` (without repair), `hub-outdated`, `hub-upgrade`, and `hub-prune` return or print
the same package-plan structure. JSON output preserves every item. Default text
output suppresses healthy unchanged items, but still shows validation warnings
and missing-target/source blockers. A version can be current while its integrity
is unverified. With no changes, warnings or blockers, it reports `no changes`.

Repeated diagnostics are grouped by issue type/state and policy within the scope,
with counts and at most three examples per group; repeated skip rows are omitted.
The complete structured evidence remains available. Human stderr progress uses
TTY in-place stages/counts and rate-limited log lines. `:verbose nil`, JSON and
MCP suppress progress; probe caches are local to a read-only scan, not mutations.

Online targets follow index.latest, never a locally recomputed maximum.
An exact valid target is current even when a newer local version also exists;
maintenance does not automatically downgrade. See the [Hub version policy](../taf-core/hub-system.md#version-selection-and-safe-pruning).

### `taf.core:hub-uninstall` / `hub-uninstall-many`

Stability: stable.

Role: uninstall local apps.

Side effects:

1. Delete install root.
2. Delete artifact launcher.
3. Delete or refresh command alias.

Supports `dry-run-p`.

### `taf.core:hub-list`

Stability: stable.

Role: list local installations or local index content.

Modes:

```text
:local / :installed
:online / :index
```

Supports JSON output, with JSON schema `taffish.list/v1`.

### `taf.core:hub-which` / `hub-which-many`

Stability: stable.

Role: locate paths for installed apps, including launcher, command file, source, and metadata.

Supports JSON output, with JSON schema `taffish.which/v1`.

## System API

### `taf.core:system-config`

Stability: stable.

Role: return the current effective config, home, bin, index, images, cache, and related paths.

Side effects: prints when verbose by default; does not write files.

### `taf.core:system-config-path`

Stability: stable.

Role: return active/user/system/explicit config file paths.

### `taf.core:system-config-init`

Stability: stable.

Role: write a config template.

Side effects: creates or overwrites config files. System scope requires root.

Profiles:

```text
:github
:china
```

### `taf.core:system-config-language`

Stability: additive public API.

Role: inspect configured/displayed language details and available built-in or
external locale packs, or update the selected scope's top-level `language`
field.

Side effects: read-only when `:language` is nil; otherwise preserves all
non-language config text while writing the selected config file. System scope
requires root. External language IDs must be present in current discovery.

### `taf.core:system-doctor`

Stability: stable.

Role: return legacy directory/executable/PATH checks plus structured diagnostics
for config, index, command paths, shell completion, Vim/Neovim, Apptainer SIF
policy, and bounded container-backend readiness.

Additive controls:

```lisp
:shell :auto|:bash|:zsh|:fish
:detail-p boolean
:json-p boolean
:check :environment|:index|:hub
:targets list-of-strings
```

The result preserves `:status`, `:directories`, `:executables`, and `:paths`,
and adds `:diagnostic-status` and `:diagnostics`. Rendering is controlled by
`:verbose`; JSON uses schema `taffish.doctor/v1`.

Default Hub text uses bounded issue/policy summaries (at most three examples per
group); `:detail-p t` corresponds to CLI `--verbose` and retains full inspections.
`:verbose` controls rendering, not evidence completeness. Returned plists and
JSON retain all diagnostics. Hub scans batch read-only probes; human progress is
stderr-only, TTY in-place or rate-limited for logs, and absent from JSON/MCP.

`:check` defaults to `:environment`. `:index` and `:hub` are offline, read-only
checks with additive `:check` / `:exit-code` and per-item `:inspection` evidence.
Only `:hub` accepts `:targets` (app or command names); specialized checks reject
init and non-default shell selection. Exit code 1 means invalid/unknown checks,
0 includes warnings. Returned legacy fields remain present; skipped default
environment groups have empty lists. See [doctor contract](../taf-core/system-history-doctor.md).

Side effects: none by default. It creates missing TAFFISH-owned directories
only when `init-p t`. System-scope init requires root. It never edits shell or
editor configuration, changes permissions, starts services, pulls images, or
runs containers.

### `taf.core:system-history`

Stability: stable.

Role: inspect, locate, or clear history JSONL.

Side effects: deletes the history file when `clear-p t`.

### `taf.core:system-record-history-event`

Stability: semi-stable.

Role: append a history event.

Default `safe t` means write failure returns nil and does not interrupt the main flow.

The internal adapter `system-record-wrapper-history` accepts a destination path
and the generated wrapper's field stream. It uses the same locked append as
native events. See the [history contract](../../../standards/en/history-spec.md).

## API Call Safety Table

| API | Main side effects |
| --- | --- |
| `project-new` | Creates project files. |
| `project-run` | Executes generated shell. |
| `project-build` | May rewrite Flow dependencies, replace target artifacts or build an image. |
| `project-publish` | Performs git/gh publication operations. |
| `hub-update` | Writes the index and may access the network. Enabling `:sync-interface-catalog` also allows catalog cache updates. |
| `hub-install` | Clones/copies/builds/writes launchers. |
| `hub-install-from-project` | Copies and builds local project files and writes installation metadata and launchers. |
| `hub-install-all` | May clone/copy/build/write many launchers when `yes-p` is true. |
| `hub-upgrade` | May install newer app versions when `yes-p` is true. |
| `hub-prune` | Deletes older local install roots and launchers when `yes-p` is true. |
| `hub-uninstall` | Deletes install directories and launchers. |
| `system-config-init` | Writes config. |
| `system-config-language :language <value>` | Narrowly updates the top-level language field; system scope requires root. |
| `system-doctor :init-p t` | Creates directories. |
| `system-history :clear-p t` | Deletes history. |

New code calling these APIs should make side-effect permission explicit and prefer dry-run or verbose controls.
