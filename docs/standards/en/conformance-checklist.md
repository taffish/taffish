# TAFFISH Conformance Checklist

This page is the broader manual checklist for deciding whether a `.taf` file,
a taf-app project, a Hub index, or a local installation conforms to TAFFISH
Specification Draft v0.2. The repository already has external conformance
tests for delivered binaries, compiler, project, Hub, system, and localization
workflows, but they do not yet encode every item on this page.

## Result Classes

| Result | Meaning |
| --- | --- |
| Pass | Satisfies all required items and does not clearly rely on unstable behavior. |
| Warning | Satisfies the required items but relies on legacy fields, current implementation details, or unstable behavior. |
| Fail | Violates required items and may cause parsing, build, install, runtime, or uninstall failures. |

Recommended inspection record:

```text
target:
scope:
result: pass/warning/fail
checked_at:
notes:
```

## `.taf` File Checks

### Required

- The file is not empty.
- The main structure contains at most one `ARGS` block and one `RUN` block.
- If `ARGS` exists, it appears before `RUN`.
- A `RUN` block exists, or the file can be normalized into a file with a `RUN` block.
- Every non-empty runtime subtag has content.
- `ARGS` subtag headers do not contain `::...::` parameter tokens.
- All `::...::` parameter tokens are closed.
- Ordinary parameters that are not declared and do not have defaults are not used in code.
- Built-in parameters use only reserved names, such as `*USER*`, `*HOMEDIR*`, and `*WORKDIR*`.
- Subtags are recognized by an emitter, or are explicitly documented as experimental extensions.

### Recommended

- Complex files should write `RUN` explicitly instead of relying on bare-code normalization.
- Complex tools should write `ARGS` explicitly so parameter entry points are readable.
- Shell quoting around parameter tokens should be clear and reviewable.
- Container image references should use explicit tags rather than implicit `latest`.
- `[[taf:...]]` dependency references in flows should be synchronizable back to `[dependencies]`.
- Write inline start/end markers in source, not in substituted values. Quote
  literal `]]` in source arguments; keep each call on one line.
- Check argument counts and bytes, not just displayed shell: empty strings,
  quotes, `$HOME`, backslashes, delimiter-looking data, nested flows, and delayed
  variables. See [Argument Passing](argument-passing.md).

### Warnings

- Uses the `<taffish>` inline composition syntax.
- Uses `taf-app` command mode.
- Uses dynamic parameter tokens in subtag headers.
- Uses `$RUN-ARGS` in a container tag to pass complex shell fragments.

## taf-app Project Checks

### Required

- The project root contains `taffish.toml`.
- `[package].name` is non-empty, contains only ASCII letters, digits, `-`, and `_`, and does not start with `-` or `.`.
- `[package].kind` is `tool` or `flow`.
- `[package].version` is non-empty and contains no space or tab.
- `[package].release` is a positive integer.
- `[package].main` is a project-relative path to a `.taf` file.
- `[repository].url` is a Git repository URL. Local checks accept other hosts. `taf publish` requires a canonical GitHub URL.
- `[command].name` starts with `taf-`.
- `[runtime].pipe` and `[runtime].command_mode` are booleans.
- `docs/help.md` exists.
- For local `taf check`, a missing `docs/interface.cwl` or a valid template is allowed. A present description must pass static checks for the supported profile and project identity.
- New or migrated descriptions use English `help-v1`. Check the five input sections, at least one basic usage per entry and at least one complete example per basic usage. Review stdin, result destinations and potential writes against the actual release. Record coverage gaps and the evidence for those checks.
- The main `.taf` file can be parsed.
- If `[container].dockerfile` exists, the path stays inside the project and the file exists.
- If `[container].image` exists, its image tag equals `<version>-r<release>`.
- If `[container].image` exists, the static container image in the main `.taf` file matches it.
- If `[container].image` or `[container].dockerfile` exists, valid `[smoke]` metadata exists.
- `[smoke].backend`, when present, is `docker`, `podman`, or `apptainer`.
- `[smoke].timeout`, when present, is a positive integer.
- `[smoke].exist` and `[smoke].test`, when present, are string arrays, and at least one of them is non-empty.
- `[smoke].exist` and `[smoke].test` do not contain default `TODO` placeholders.
- A Flow declares the commands referenced by `[[taf:...]]` in `[dependencies]`, including exact versions where specified. After synchronization with `taf build`, review the changes and rerun `taf check`.
- For `taf publish`, `LICENSE` exists, is nonempty and contains no placeholder. With `--release`, `release.md` has a nonempty first line with a real summary.

### Recommended

- `README.md` should describe what the app does.
- Tool projects usually set `pipe = true` and `command_mode = true`.
- Flow projects usually set `pipe = false` and `command_mode = false`.
- Containerized tools should provide both a Dockerfile and an explicit image.
- `[dependencies]` should prefer exact version ids instead of long-term `latest` dependencies.
- Public Hub candidates should add `[meta]` with domain, category, summary, and keywords for discovery.
- Tool apps wrapping third-party software should add `[upstream]` with upstream name, version, URL, open-source license, citation, DOI, and PMID when available.

### Warnings

- Uses legacy `[container].platforms`.
- Uses `latest` or `*` in `[dependencies]`.
- Mixes canonical repository URLs with mirror source identities.
- Public Hub candidate lacks `[meta]`, or a third-party tool wrapper lacks `[upstream]`.
- `README.md` still contains unfinished TODO-like placeholders.

## Hub Index Checks

### Required

- The top-level value is a JSON object.
- `schema_version` equals `taffish.index/v1`.
- The top-level `packages` field exists and is an object.
- The top-level `commands` field exists and is an object.
- Every package entry is an object.
- Every package entry has a `versions` object.
- Each package’s `latest` is an existing key in `versions` or `null` when no default is recommended. A lower recommended version is valid.
- Every installable version record contains `version` and `release`.
- Every installable version record contains `command.name`.
- Every installable version record can resolve a source URL.
- Every command entry points to an existing `package`. A non-null `version` must exist in that package’s `versions`.
- Exact artifact names follow `<command>-v<version>-r<release>`.

### Recommended

- A version record should contain `version_id`, equal to `<version>-r<release>`.
- A version record should contain `tag`, equal to `v<version-id>`.
- A version record should contain `kind`, `license`, `repository_url`, and `repository_slug`.
- `source` should contain a canonical GitHub URL and ref.
- Release-tag records should write the indexed Git commit to `source.commit`.
- `container.image_tag` should equal the version id.
- Containerized version records should include `smoke` metadata, image digest, and supported platforms.
- `runtime.pipe` and `runtime.command_mode` should come from the project TOML.
- Command information in the package entry and the version record should be consistent.

### Warnings

- `source` only provides `local_path`, unless this is a development or test index.
- Dependency values use `latest`, `*`, or `null`.
- The index mixes canonical GitHub URLs and mirror URLs as identities.

## Install Metadata Checks

### Required

- The file is located at `<home>/apps/<package-name>/<version-id>/install.json`.
- `schema_version` equals `taffish.install/v1`.
- `name`, `version_id`, and `artifact_name` are non-empty.
- `command_name` is non-empty or null.
- `command_file`, `launcher_file`, `bin_dir`, `install_root`, and `source_dir` are non-empty.
- `launcher_file` exists.
- `install_root` exists.
- `source_dir` exists.
- The versioned launcher executes `command_file`.
- If a command alias exists, it points to the highest installed version of that command in the same scope and bin directory, independently of the index recommendation.

### Recommended

- `installed_at` uses UTC `YYYY-MM-DDTHH:MM:SSZ`.
- `repository_url` remains the canonical GitHub URL.
- `resolved_source_url` records the actual source after source rewrite.
- `source_ref` is consistent with the index record.
- `source_commit` is recorded when possible.
- If `source_commit` is present, `source_commit_actual` equals it and `source_commit_verified` is true.

### Warnings

- `command_file` does not exist while metadata still exists.
- The shared `command_launcher_file` recorded for this command is missing or unrecognized. Check the alias once per command and bin directory, even when several versions are installed.
- `source_commit` is missing, so reproduction depends only on a tag or branch.
- `source_commit` is present but not verified, so the installed source path is not fully auditable.

## Config/Home Checks

### Required

- If `config.toml` exists, its schema is `taffish.config/v1`.
- The config contains no unknown section.
- If `[index].url` exists, it is a non-empty string.
- `[[source.rewrite]].from` and `[[source.rewrite]].to` are non-empty strings.
- If `[[source.rewrite]].enabled` exists, it is a boolean.
- If top-level `language` exists, it resolves to `auto`, a built-in language,
  or a currently valid external locale pack.
- The active home resolves to either user scope or system scope.
- Before install or update, the active home has the required directories or can create them through `taf doctor --init`.

### Recommended

- China mirrors should be implemented through source rewrite, not by changing canonical index records into mirror identities.
- The canonical GitHub organization should be `taffish`.
- The Gitee mirror organization should be `taffish-org`.
- The user-scope command bin should be in `PATH`.

### Warnings

- `TAFFISH_CONFIG` points to a file that overrides source rewrite without documenting why.
- System scope is initialized in a non-root environment.
- The command bin is not in `PATH`.

## Localization Checks

### Required

- Built-in `en` and `zh` remain available without external locale files.
- `auto` follows a recognized host locale and falls back deterministically to
  English when no supported locale can be resolved.
- The CLI resolves language once per invocation; lower renderers do not
  independently re-read config or locale environment variables.
- Command and option tokens, exit codes, JSON keys and enum values, generated
  shell, persisted history, and MCP protocol schemas remain language-invariant.
- Missing or invalid external translations fall back by key or help file and do
  not disable valid sibling entries.
- Raw output owned by taf-apps or external processes is passed through rather
  than translated.

### Recommended

- External locale directories use canonical locale IDs and UTF-8 text.
- User locale packs shadow system packs deterministically without overriding
  the built-in English or Chinese catalogs.
- Translation placeholders exactly match the English baseline.

### Warnings

- A script parses human CLI text instead of requesting JSON or another machine
  interface.
- A language pack depends on replacing command names, option names, schema
  fields, or semantic status values.

## Runtime/Container Checks

### Required

- The image in a container tag is non-empty.
- Requested backends are `container`, `docker`, `podman`, `apptainer`, or a `/`-joined combination of them.
- The selected backend exists in available backends.
- If `force-backend` is set, it is `apptainer`, `podman`, or `docker`.
- If Docker, Podman, or Apptainer is missing, the generated shell reports an error and exits.
- When Apptainer auto-pulls from a Docker/OCI source and converts to SIF, missing `mksquashfs` is an error.

### Recommended

- The default backend order should prefer Apptainer, then Podman, then Docker.
- Generated shell should preserve the container debug prelude.
- Structured container `$@[backend: ARGS]` blocks should apply only to matching backends.
- `TAFFISH_DOCKER_RUN_ARGS`, `TAFFISH_PODMAN_RUN_ARGS`, and `TAFFISH_APPTAINER_RUN_ARGS` should append local runtime args after tag args.
- Container execution should mount home and workdir unless configuration explicitly disables them.
- Unescaped user input should not be concatenated directly into shell commands.
- Image tags should align with taf-app version ids.

### Warnings

- Uses complex `$RUN-ARGS`.
- Disables home/workdir mounts.
- Relies on Apptainer remote auto-pull without pre-caching SIF files.
- Relies on Docker-only behavior in HPC contexts.

## History Checks

### Required

- The history file uses JSON Lines.
- Each line is an independent JSON object.
- Write failure does not change the main command exit code.
- When a wrapper records an `exec` event, it includes `status` and `exit_code`.

### Recommended

- Records `id`, `time`, `command`, `args`, and `cwd`.
- Project commands record project name, version, release, repository, and container image.
- Time uses UTC.

### Warnings

- History lacks `source_commit` or snapshot information, reducing auditability.
- `TAF_HISTORY_MODE=off` is used for formal reproduction without separate provenance records.

## Pre-Release Aggregate Checks

Before releasing a taf-app, at least run:

1. `.taf` file checks.
2. taf-app project checks. For tools and flows, the commit to publish contains a valid `docs/interface.cwl` with profile `help-v1` and status `ready` matching the package, command, repository and full version, including `-rN`. Partial coverage is allowed. [App parameter description](taffish-project-spec.md#app-parameter-description)
3. Runtime/container checks if the app uses a container.
4. Review the publication plan with `taf publish --release --dry-run` when preparing a GitHub Release.

After indexing, verify the [user path](../../architecture/en/app-release-lifecycle.md) for the exact version, including `-rN`. Check the index record, install from that record and inspect the installation metadata. Run the versioned launcher on a small example and check its exit status and output separately.

Before releasing TAFFISH itself, at least run:

1. The complete Common Lisp unit suite.
2. `test/run-tests.sh` against the final three binaries on each release
   platform.
3. Schema version and compatibility-policy checks.
4. Source rewrite and old install metadata read checks.
5. Install, run, and uninstall checks for key example apps when release scope
   affects those paths.

The taffish-hub repositories have their own build, smoke, index, and publication
gates; this local checklist does not replace them.

## From Checklist To Automated Conformance Tests

`test/run-tests.sh` is the entry point for the current external suites:

1. `test/binary-smoke.sh`.
2. `test/taffish`.
3. `test/taf-project`.
4. `test/taf-hub`.
5. `test/taf-system`.
6. `test/i18n`.
7. `test/installer`.
8. `test/cli-boundary`.

See the [External Test Guide](../../../test/README.md) for prerequisites,
filters, the GPG verification gate and explicit skips, root-only installer checks, and CLI
error-boundary probes. A passing aggregate count does not prove that every
conditional branch ran or replace independent release-manifest verification.

These suites deliberately remain narrower than the full written contract. A
future dedicated interface may expose more of this checklist as commands such
as:

1. `taf conformance taf <file>`: check a single `.taf` file.
2. `taf conformance project <dir>`: check a taf-app project.
3. `taf conformance index <index.json>`: check a Hub index.
4. `taf conformance install <home>`: check local installation state.

Until full checklist coverage exists, this page remains the manual reference
for implementation changes, Hub curation, and taf-app review.
