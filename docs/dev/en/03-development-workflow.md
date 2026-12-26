# Development Workflow And Maintenance Rules

This page records the basic workflow for maintaining TAFFISH source code. It is not a user installation tutorial and not a test report.

## Locate The Layer First

Before changing code, decide which layer the request belongs to:

| Requirement type | Preferred location |
| --- | --- |
| Human language resolution, catalogs, and fallback | `taffish-i18n` |
| TAF syntax, argument binding, compile output | `taffish-core` |
| `taffish` command-line arguments and output format | `taffish-cli` |
| Project creation, checking, build, run, publish | `taf-core/project/` |
| Hub index, search, install, uninstall, lookup | `taf-core/hub/` |
| TAFFISH home, config, history, diagnostics | `taf-core/system/` |
| `taf` subcommand dispatch and CLI text | `taf-cli` |
| Conservative structured AI access | `taffish-mcp` |
| Cross-module base capabilities | `vendor/han` |

If a change seems to touch many layers at once, first check whether responsibilities are unclear. One of TAFFISH's most important maintenance principles is: keep the language core clean, and keep upper ecosystem logic in `taf-core`.

## Recommended Reading Paths

When working on `taffish-core`, read in this order:

```text
package.lisp
model.lisp
lexer.lisp
parser.lisp
input.lisp
binder.lisp
emitter/model.lisp
emitter/registry.lisp
emitter/builtins/*.lisp
compiler.lisp
main.lisp
```

When working on `taf-core`, first read:

```text
package.lisp
project/common.lisp
system/home.lisp
system/config.lisp
```

Then enter the relevant subsystem, such as `project/check.lisp` or `hub/info.lisp`.

## Updating Han

Keep `vendor/han` at a single [verified revision](han/README.md). Check the minimum version in both ASDF systems and rebuild in a fresh image. Run [Han’s own tests](build-from-source.md) separately from TAFFISH. For 0.5, include paths containing brackets and backslashes. Check the actual file selected in CLI, project and MCP compilation, plus history append, lock contention and callback errors. A successful exit alone can hide a different file being selected.

For Han 0.5.1 on x86-64 Linux, check the [build requirements](build-from-source.md#requirements) and the [target host's runtime capabilities](../../../install/README.md#linux-runtime-requirements) separately. Exercise process startup, an installed App lookup and an invocation preview. Check the result of each query, including the distinction between `not-installed` and `inspection-failed`.

When testing an upgrade or rollback, stop older writers first and use a separate home. Verify the existing history and lock names before resuming writes. [Upgrade checklist](../../../install/README.md#upgrade-and-removal)

## Self-Check After Changes

After each change, ask at least:

1. Does this change alter a public API?
2. Does it alter the `.taf` to shell output contract?
3. Does it alter the format or defaults of `taffish.toml`, Hub index, or config?
4. Should README, completion, install scripts, or docs be updated?
5. Does it affect GitHub and Gitee mirror scenarios?
6. Does it accidentally translate or otherwise change JSON, generated shell,
   command tokens, MCP schemas, or other machine interfaces?

## Testing Notes

The Common Lisp unit suite is the first implementation check:

```sh
sbcl --load load-taffish.dev.lisp \
  --eval '(multiple-value-bind (passed failed) (han.test:run-all-tests) (han.host:quit (if (and (plusp passed) (zerop failed)) 0 1)))' \
  --quit
```

For changes to CLI behavior, generated shell, project or Hub workflows, processes, or delivered programs, build the three commands from the repository root and test those executables explicitly.

```sh
work=$(mktemp -d) &&
sh test/ci-build.sh "$work/bin" &&
./test/run-tests.sh \
  --taf "$work/bin/taf" \
  --taffish "$work/bin/taffish" \
  --taffish-mcp "$work/bin/taffish-mcp"
```

`test/ci-build.sh` uses a separate SBCL build path. For changes to `load-taffish.lisp` or its build scripts, also run the [loader tests](../../../test/loader-build.py) for the implementation on each host. They build in a temporary source copy and check cache reuse, single-command rebuilds and preservation of existing executables after a compiler error.

```sh
# macOS with SBCL
python3 -I test/loader-build.py sbcl

# Linux with LispWorks
python3 -I test/loader-build.py lispworks
```

Verify host, process, path and stream changes on macOS/SBCL and Linux/LispWorks. Public CI also builds and tests the three CCL commands on Apple Silicon macOS. Maintainers validate the proprietary LispWorks build on Linux separately.

The runner infers the version from `taffish.asd` and isolates host state. For changes to entry points or error reporting, append `--filter cli-boundary/` to the same command to run the focused regressions. [External test guide](../../../test/README.md)

These regressions check startup failures, compiler diagnostics, unusable output streams,
interrupts, and MCP recovery. Probes keep a controlling terminal open and enforce
a timeout. Closed descriptor numbers can be reused during runtime startup, so
write-failure tests must use a reliable fixture such as a read-only descriptor
or a broken pipe, not assume that closing stdout/stderr guarantees failure.

## Release Evidence

For 0.13.1, follow the [build guide](build-from-source.md#binary-smoke-test) to verify the signed archive manifest, install the native package in strict GPG mode and run the full external suite on the three installed programs. Test the upgrade from the signed 0.13.0 release in the same scope and prefix on both platforms. Record the platform, executable digests, test results and installation receipts in the release acceptance record.

For the [bundled Skill](../../../test/README.md#bundled-skill), check both the custom prefix and a standard personal installation. Verify which copy each link points to and check the service mode through the launcher. On shared systems, confirm access from an ordinary user account.

Distribute executable and archive checksums with their respective signed manifests. Keep the public Release body focused on user-visible changes and upgrade notes. Verify CI on the candidate commit before tagging. After publication, test installation from the actual GitHub and Gitee tags.

## Documentation Sync

The five English specifications listed in [taffish.asd](../../../taffish.asd) are build inputs for [MCP reference resources](../../../taffish-mcp/reference.lisp). When one changes, check its translation, rebuild `taffish-mcp` and add `--filter taf-system/mcp-reference` to the external test command above. Test the newly built executable against the same source tree.

When adding files or changing module responsibilities, update:

1. [ASDF System And Module Map](01-asdf-system-map.md)
2. The corresponding module README
3. Related standard documents

If the change is only an internal implementation improvement, it may be enough to add a note in the corresponding module's "Implementation Notes" or "Modification Guide".

## Documentation Publication Status

`docs/` is part of the public source repository. Treat it as a maintained contract surface: avoid private notes, stale temporary judgments, and unpublished research or collaboration details. When behavior changes, update the relevant developer, standards, or architecture document in the same change set.
