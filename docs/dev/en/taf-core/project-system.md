# taf-core Project System

The project system lives in `taf-core/project/` and owns the local workflow from taf-app creation to checking, compilation, build, run, and publish.

## Role

The project system puts a single `.taf` file into a maintainable application project. It describes project metadata through `taffish.toml` and then calls `taffish-core` for compilation.

## Core Files

| File | Role |
| --- | --- |
| `i18n.lisp` | Register project human messages and render localized status/errors without changing project data. |
| `common.lisp` | Shared project constants, paths, and helpers. |
| `digest.lisp` | Wrap [`han.digest`](../../../../vendor/han/docs/user/digest.md) for file and UTF-8 string hashes used by project and Hub identity checks. |
| `new.lisp` | Create taf-app project skeletons. |
| `check.lisp` | Check `taffish.toml` and entry files. Hash the original bytes of `docs/interface.cwl` with `han.digest:sha256-octets` when the descriptor is present. |
| `interface-reader.lisp` | Decode UTF-8 strictly, reject duplicate JSON keys and retain numeric spelling on request. The MCP runner also uses `decode-utf8-octets`. |
| `interface-metadata.lisp`, `interface-io.lisp` | Check CWL metadata and input/output declarations. |
| `interface-profile.lisp`, `interface-v1.lisp`, `interface-v1-form.lisp` | Select the profile, check identity and validate the frozen `help-v1` fields, scenarios and complete examples. |
| `interface-form.lisp`, `interface-form-rules.lisp` | Check older forms under their original rules and provide shared validation of references, predicates and example values. |
| `interface-bind-values.lisp`, `interface-bind-conditions.lisp`, `interface-bind-plan.lisp`, `interface-bind.lisp` | Assess one invocation and plan supported wrapper arguments without execution. See the [Core API](../api/taf-core-api.md#interface-api). |
| `compile.lisp` | Compile project TAF. |
| `build.lisp` | Build distributable artifacts. |
| `run.lisp` | Run in project context. |
| `publish.lisp` | Publication-related logic. |

## Role Of taffish.toml

`taffish.toml` is the core metadata file of a taf-app project. `project/check.lisp` reads it and checks:

1. Package name.
2. Kind, such as tool or flow.
3. Whether release is a positive integer.
4. Whether main points to a `.taf` entry.
5. Whether dependency fields are valid.

The current implementation contains a small TOML parser focused on the subset needed by TAFFISH projects. Do not treat it as a full TOML implementation.

## Relationship With taffish-core

The project system should not implement TAF compilation itself. It should:

1. Read project metadata.
2. Locate the entry `.taf`.
3. Prepare required context.
4. Call `taffish-core` to compile.
5. Place results in the project or target directory.

If the project system starts parsing TAF syntax directly, the responsibility boundary has been crossed.

## Modification Guide

When changing the project system, also check:

1. Whether the new project skeleton still passes `project-check`.
2. Whether `taffish.toml` field changes affect existing taf-apps.
3. Whether build or publish artifacts can still be described by the Hub index.
4. Whether README, completion, and CLI help need updates.
5. Whether English/Chinese human output changes while generated shell, project
   metadata, history, and publish state remain language-invariant.
