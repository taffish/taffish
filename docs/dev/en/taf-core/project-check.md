# project/check

`project/check.lisp` is the center of the TAFFISH project contract. It reads `taffish.toml`, checks project files and the main TAF, and returns the standard project plist.

## Role

`%read-checked-project` validates the project structure, `taffish.toml`, help file and main TAF. Compilation and builds use this reader, including compilation for `taf run` and source builds during installation. These operations can build a legacy App with no parameter description.

`taf check` calls `project-check`, which also reads `docs/interface.cwl` and validates it offline against the project identity and declared profile. A missing file or valid template passes local checking. An invalid or unsupported description raises an error.

For `help-v1`, check English section headings, declared types, references, evidence, coverage, rules and example inputs. The same evaluator used for a request checks each complete example. A placeholder resource describes an input without opening it. Conditions that remain unknown cannot establish that a hard rule is satisfied. Review wording, actual tool behavior and file effects separately.

The decoded `taffish:profile` must equal `help-v1` exactly. Other strings fail at `/taffish:profile`, including in templates. `taf publish` requires a valid `ready` description under `help-v1` matching the package, command, repository and full packaging version. Publish checks the working tree during planning and verifies the description in the candidate Git commit before publication. Partial coverage is allowed. [App parameter description](../../../standards/en/taffish-project-spec.md#app-parameter-description)

## TOML Subset

The current implementation contains a small TOML parser supporting the subset TAFFISH needs:

1. Section.
2. key/value.
3. Quoted string.
4. String array.
5. Boolean.
6. Non-negative integer literal.

It is not a full TOML implementation. Do not treat it as a general TOML parser during maintenance.

## Required Sections And Fields

`project-check` reads:

| section | field | requirement |
| --- | --- | --- |
| `[package]` | `name` | Non-empty and follows project naming rules. |
| `[package]` | `kind` | `tool` or `flow`. |
| `[package]` | `version` | Non-empty and contains no whitespace. |
| `[package]` | `release` | Positive integer. |
| `[package]` | `main` | Project-relative path; must be `.taf`. |
| `[repository]` | `url` | Git repository URL. The GitHub requirement applies to `taf publish`. |
| `[command]` | `name` | Must start with `taf-`. |
| `[runtime]` | `pipe` | Boolean. |
| `[runtime]` | `command_mode` | Boolean. |

License, container image, Dockerfile, build platforms, `[meta]` and
`[upstream]` are optional. Declaring `image` or `dockerfile` under `[container]`
makes `[smoke]` mandatory. A Flow must list the commands it references in
`[dependencies]`, including any versions it pins.

## Optional Ecosystem Metadata

`project-check` currently keeps `[meta]` and `[upstream]` optional. It does not
require them, and it does not turn their absence into a local project error.
They still need to use the restricted TOML subset when present.

`project-check` does not currently interpret or normalize `[meta]` and
`[upstream]` fields into the returned project plist. Hub/index producers are
responsible for consuming ecosystem metadata such as `[upstream].repository`,
the compatibility alias `[upstream].repo`, `[upstream].license`, and scholarly
attribution fields like `[upstream].citation`, `[upstream].doi`, and
`[upstream].pmid`.

This boundary is intentional:

1. Local private apps and experiments should stay lightweight.
2. Public Hub/index producers may apply stricter curation rules.
3. Official ecosystem metadata requirements should evolve without breaking old
   local projects.

## Main TAF Check

`%check-taf-main-file` confirms that the main file exists and calls:

```lisp
taffish.core:parse-taf
```

This means `taf check` performs static TAF syntax checks, but does not bind real parameters or execute anything.

## Flow Dependency Check

For flow projects, `project-check` scans `<taffish>` blocks for:

```text
[[taf: ...]]
```

and requires `[dependencies]` in `taffish.toml` to declare those dependencies.

Dependency discovery shares the compiler's private source-boundary scanner.
Quoted `]]` inside an inline call does not end it; markers inside parameter
tokens or their defaults do not create dependencies. Scanning reuses parsed
source tokens, without binding input, evaluating defaults, or inferring a
dynamically supplied command name. Dependency version validation is unchanged.

Full-line source comments, including indented comments and empty or unclosed
inline-looking markers, produce no dependencies, matching emitter behavior.
SPACE and TAB both delimit a literal `taf-*` command name. This scan does not
implement general shell parsing for comments after code or dynamic names.

If an inline dependency is an exact artifact name, such as a form containing `-v...-r...`, dependencies must contain the corresponding version. Otherwise an existing declaration or `latest` semantics can be used.

When a dependency is missing, the error suggests running `taf build` to synchronize.

## Container Image Check

If `[container].image` exists, `project-check` verifies:

1. The image tag equals `<version>-r<release>`.
2. The main TAF contains a static container tag using that image.
3. The static container image in main TAF matches `taffish.toml`.

This keeps project metadata, container image, and TAF entry from drifting apart.

## Smoke Metadata Check

If a project declares `[container].image` or `[container].dockerfile`,
`project-check` requires `[smoke]` and validates:

1. `backend` is `docker`, `podman`, or `apptainer` when present.
2. `timeout` is a positive integer when present.
3. `exist` and `test` are string arrays when present.
4. At least one of `exist` or `test` is non-empty.

This check is intentionally declarative. It does not run containers. Smoke
execution belongs to Hub/index automation, which can test the final published
image and record digest/platform metadata.

## Output Project Plist

`project-check` returns a plist. Important fields include:

| Field | Meaning |
| --- | --- |
| `:root-dir` | Project root directory. |
| `:toml-file` | Path to `taffish.toml`. |
| `:name` | Package name. |
| `:kind` | `:tool` or `:flow`. |
| `:version` | Package version. |
| `:release` | Release integer. |
| `:repository-url` | Project Git repository URL. |
| `:command-name` | Logical command name. |
| `:main-path` | Main relative path. |
| `:main-file` | Main absolute path. |
| `:help-file` | `docs/help.md`. |
| `:interface-status` | `:missing`, `:template` or `:ready`. |
| `:interface-profile`, `:interface-revision`, `:interface-sha256` | Profile, description revision and SHA-256 of the original file bytes, when present. |
| `:interface-entry-coverage`, `:interface-stale-translations`, `:interface-binding-notes` | Entry coverage and two stable result fields. The stale translation count is `0` and the binding notes are `nil`. |
| `:target-dir` | target directory. |
| `:runtime-pipe` | Declared pipeline support. |
| `:runtime-command-mode` | Declared command mode support. The compiler uses the TAF block and arguments to select the mode. |
| `:container-image` | Image. |
| `:dependencies` | Normalized dependencies. |
| `:smoke` | Normalized smoke metadata plist or nil. |
| `:dockerfile` | Dockerfile relative path. |
| `:container-build-platforms` | Build platforms. |

## Modification Guide

Be very careful when changing `project-check`, because it defines the project standard:

1. When adding `taffish.toml` fields, decide whether they are required and whether old projects remain compatible.
2. When changing dependency rules, update automatic synchronization in `project-build`.
3. When changing container image rules, update `taf new` and Hub index behavior.
4. Error messages should give users an actionable repair direction.
