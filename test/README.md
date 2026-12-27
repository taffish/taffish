# TAFFISH External Tests

This directory contains shell-level tests for built TAFFISH binaries. These
tests complement the Common Lisp unit tests by exercising the delivered
`taf`, `taffish`, and `taffish-mcp` commands as external programs.

The full suite requires a POSIX shell, standard macOS or Linux command-line
utilities, Git, `curl`, Python 3.9 or later and all three binaries for the host
OS and architecture. The [repair tests](taf-hub/repair.py) use `Path.is_relative_to()`.
The runner needs an available UTF-8 locale (`C.UTF-8` or `en_US.UTF-8`, including
their `.utf8` spellings). The [catalog tests](taf-hub/interface-catalog.py) need
permission to listen on a temporary loopback port at `127.0.0.1`.
Run from a complete checkout because the i18n contract also inspects the
tracked Bash, Zsh and Fish completion fixtures.

Run [signed package preparation](ci-release-payloads.sh) as a non-root user.
It checks personal Skill links that the installer skips when root selects user scope.
On Linux, read the [LispWorks runtime terms](../licenses/LISPWORKS-RUNTIME.txt) first. Under revision 2, installing or using TAFFISH means you accept the terms. Run the checks only if you agree and are authorized to accept them.

From the repository root, verify the signed platform archives and run the full suite against the installed native commands.

```sh
scratch=$(mktemp -d) &&
  bash test/ci-release-payloads.sh "$scratch/release" &&
  ./test/run-tests.sh --target-dir "$scratch/release/target"
```

Signed package preparation also requires `bash`, `gpg`, `gpgv` and `shasum`.
On macOS it also calls `lipo` and `otool`. The runner infers the version from `taffish.asd`. When working with versioned executables directly under `target/`, you can omit `--target-dir` or add `--version VERSION` to select a different version.

For local unsuffixed builds:

```sh
./test/run-tests.sh \
  --taf ./target/taf \
  --taffish ./target/taffish \
  --taffish-mcp ./target/taffish-mcp
```

On x86-64 Linux, review the [source build requirements](../docs/dev/en/build-from-source.md#requirements)
before loading the development system. Building the Han Lisp 0.5.1 launcher
requires a C11 compiler named `cc`, system development headers, writable
cache and temporary directories, and access to `getrandom`.

For a current-source SBCL development build that leaves official `target/`
payloads untouched, use a new empty directory outside the checkout:

```sh
build_dir=$(mktemp -d)
sh test/ci-build.sh "$build_dir"
./test/run-tests.sh \
  --taf "$build_dir/taf" \
  --taffish "$build_dir/taffish" \
  --taffish-mcp "$build_dir/taffish-mcp"
```

The build script keeps compilation caches and logs in the selected directory. Public CI runs source builds with SBCL on macOS and Linux and with CCL on Apple Silicon macOS. On unsigned builds, only `installer/gpg-verification` may skip. The two signed-payload jobs require the entire external suite to pass without skips. Maintainers separately build and test the official Linux executables with LispWorks.

For the ECL or Clozure CL developer build, select an installed implementation and a new output directory outside the checkout:

```sh
work=$(mktemp -d)
sh test/source-build.sh ecl "$work/ecl"
# Or: sh test/source-build.sh ccl "$work/ccl"
```

This checks that compiler failure leaves no partial output and that a second build refuses an occupied directory. It builds all three commands and exercises their binary smoke, arguments, stdin and terminal progress using paths with spaces. The argument checks compare option-like values byte for byte and verify that `taf run -b` and `--backend` select the same backend in nested Flows. The resulting commands remain in the chosen directory under `bin/`. See the [source build instructions](../docs/dev/en/build-from-source.md) for prerequisites and running the full suite.

To test the root loader, choose the installed implementation. Set `LISPWORKS` to the executable path if needed.

```sh
python3 -I test/loader-build.py sbcl
python3 -I test/loader-build.py lispworks
python3 -I test/loader-build.py ccl
python3 -I test/loader-build.py ecl
```

Each test uses the `target/` of a temporary source copy, builds all three commands, rebuilds MCP alone and checks that a forced compiler error leaves existing programs and release files intact. The SBCL and LispWorks tests also check that a full build compiles Han and TAFFISH once, subsequent builds start fresh, and staging cleanup leaves the caller's cache alone.

Rerun only cases whose names contain a literal substring:

```sh
./test/run-tests.sh --target-dir "$scratch/release/target" --filter publish-resumes
```

The filter is a literal case-name substring. A filter matching no cases fails
instead of reporting a vacuous success.

Use `--filter cli-boundary/` for executable error-boundary regression tests.
These exercise startup path errors, normal compiler diagnostics, unavailable
stderr, broken stdout pipes, SIGINT, and MCP recovery after failed requests.
Every child has a live controlling terminal and an eight-second timeout so an
interactive debugger cannot be mistaken for a successful EOF exit. Both captured
output and terminal output are checked for raw debugger diagnostics. MCP request
and error-reporting stdout must stay protocol-only. SIGINT separately preserves
LispWorks delivery's existing fixed `Interrupted - quitting` stdout notification
and failure exit; the suite does not redefine its global signal handlers.
Linux additionally tests `/dev/full` writes.
Unwritable-output probes use read-only descriptors and broken pipes. Merely
closing stdout/stderr before startup is not a portable write-failure fixture:
the runtime may reuse those descriptor numbers when opening its terminal.
Closed-stderr help probes therefore also force an independent stdout pipe failure;
they still require failure exit, no stdout pollution, and no debugger output.
The MCP transport probe sends a valid `ping` with no reader on its response
pipe. It checks exit status 1 with read-only or closed stderr, and with stderr
on `/dev/full` on Linux. A separate startup failure keeps stdout open and
checks it stays empty when stderr is read-only. The session recovery test
sends a second request after malformed JSON.
Tests do not run containers or contact a remote service. They require rebuilt
binaries containing the error-boundary fix; old binaries intentionally fail.

Each run uses isolated `HOME`, XDG, temporary, TAFFISH home, Git config, and
language state. The ordinary conformance baseline also fixes the child-process
locale to `C`, so Git and other host tools cannot make assertions depend on the
machine's configured language. The i18n suite overrides that baseline
explicitly where locale selection is the behavior under test.

For the complete offline publish subset, use `--filter taf-project/publish`.
It includes version-independent admission (PLINK2-style and maintenance
versions), explicit Latest/Pre-release/non-Latest creation, channel conflicts,
strict Release identity, old/new/missing journals, post-create outage recovery,
tag-only compatibility, and no-op retries that preserve a later Latest pointer.
`taf-project/publish-concurrent-channels` pauses one publisher during preflight
and checks competing channels, dry runs and recovery after a lost tag response.
`taf-project/run-stdin-process-boundary` tests all eight combinations of open
and closed standard descriptors with binary input and a nonzero exit status.
If a separate `taf --version <&-` probe reproduces the CCL heap startup
failure, that development runtime exercises explicit `/dev/null` redirection
instead. Both official runtimes must handle descriptors closed by the caller.

The fake GitHub transport requires `--verify-tag` and an explicit Latest policy;
these tests do not create any real repository, tag, Release, or container image.

Publish conformance additionally injects a non-English missing-tag diagnostic
through fake Git. This proves that publish state reconciliation uses exact refs
and exit status rather than parsing localized human-readable Git errors.

Successful runs remove the isolated root by default. Failed runs preserve it
automatically and print the path; every case has a complete stdout/stderr log
under `<test-root>/logs/`. Preserve a successful run for inspection with either:

```sh
./test/run-tests.sh --target-dir "$scratch/release/target" --keep-tmp
TAFFISH_TEST_KEEP_TMP=1 ./test/run-tests.sh --target-dir "$scratch/release/target"
```

Current suites:

- `binary-smoke.sh`: binary startup, version/help, minimal compilation,
  project, and MCP startup smoke checks.
- `taffish/conformance.sh`: real `taffish` source/stdin compilation behavior,
  argument binding, error paths, and container runtime-argument compilation.
  Tests that inspect generated container commands, including binary smoke, put
  temporary Docker, Podman, and Apptainer commands on the compiler's `PATH`.
  The test fails if the compiler calls one. Coverage includes generic
  `<container:...>` backend selection for structured `$@[...]` arguments,
  plus concurrent delivered-binary
  compilation to catch temporary-file collisions and process cross-talk.
  `--filter taffish/container-runtime-` then runs generated scripts against
  recording backends to check cold and warm image caches, stream separation,
  failed pulls, exit codes and literal home and working directory paths.
  `taffish/argument-contract.py` adds offline compiler cases for scalar text, block
  token forwarding/display, raw and quoted `*ARGV*`, command-mode shell text,
  three-level compilation, delayed expansion, empty input, source-only inline
  boundaries and non-evaluating failure diagnostics. Run
  `--filter taffish/argument-contract`. Argument counts and
  contents are checked after actual shell execution, including quotes, `$HOME`,
  backslashes, whitespace, and Unicode. Nested tests use shell-only `--compile`
  adapters that invoke the real compiler, not installed Hub apps or containers.
  Empty strings, mixed quotes and `]]` are also checked through nested calls.
  `--filter taffish/argument-contract-inline-` includes SPACE/TAB/mixed separators,
  an explicit `--compile` followed by TAB, and full or indented comment lines
  containing valid, empty or unclosed inline markers. A harmless child records
  NUL-delimited argv and detects accidental entry into its run branch. Project
  checks/builds must discover only real dependencies without invoking children;
  live compilation and frozen wrappers must agree after the source changes.
  MCP source/file compilation must return valid shell without invoking children;
  the test harness then executes that text separately to check its semantics.
  These regressions require rebuilt binaries containing the inline fixes. The
  old release candidates intentionally fail; no real apps or containers run.
  See the bilingual
  [argument guide](../docs/standards/en/argument-passing.md).
- `taf-project/conformance.sh`: `taf-project/inline-source-boundaries` checks
  matching source dependency discovery, live compilation and frozen wrappers.
  The suite also exercises real `taf new/check/compile/build` project
  workflows, built-wrapper behavior, concurrent wrapper pipelines, `taf run`
  stdin forwarding, exact build idempotency including dotless version strings,
  and offline publish transaction recovery at each remote boundary. Fake
  Git/GitHub commands record mutations, exit status, stdout/stderr, and
  before/after state snapshots without contacting a remote service.
  `--filter taf-project/flow-backend` runs three nested projects with built
  wrappers and recording backends. It checks explicit and ambient choices,
  concrete and generic steps, wrapper arguments and the shell environment.
  `--filter taf-project/utf8-project-writes` checks UTF-8 output through
  `taf run` and a built wrapper, Flow manifest contents and permission bits
  after a dependency change, and unchanged inode and mtime on a repeat build.
  `--filter taf-project/wrapper-history-concurrency` runs 32 instances of a
  generated wrapper and eight native history writers against one file. It matches
  each wrapper's PID, original arguments (including long UTF-8 strings), working directory and
  exit code to its record. It also holds the history lock during append and
  clear, then checks that operations resume after the lock holder is killed.
  While holding the history lock, the caller checks the exit status of both a
  successful tool and a failing tool and reads their stdout and stderr to EOF.
  After unlocking, it checks the corresponding asynchronous records, including
  the original arguments and exit status. It also checks disabled recording and
  history paths containing literal shell and pathname metacharacters.
- `taf-hub/conformance.sh`: real local Hub package-maintenance workflows,
  including `install --all`, `outdated`, `upgrade --prune-old`, and `prune`
  against a temporary local index and local source projects. It also checks
  that default text output hides unchanged/current apps while JSON output keeps
  structured detail, and verifies repeat-install, dry-run, and uninstall
  filesystem invariants.
  `taf-hub/version-order.py` covers upstream version selection by numeric packaging release,
  IDs shaped like command names, missing and ambiguous targets, batch checks before the first
  install or uninstall (including forced removal), mixed numeric versions,
  authoritative index.latest (including a nonmaximum latest), aliases without an
  index, invalid/missing retention targets, private/unknown/conflicting sources,
  failed upgrades, kind/scope isolation, and CLI/MCP dry-run agreement. It checks
  recursive version collisions and launcher ownership on install and removal.
  `taf-project/flow-dependency-identity` checks explicit dependencies when a
  command or version contains `-v`, including ambiguous declarations. Run the Hub
  subset with `--filter taf-hub/version-order-`. These require freshly built
  binaries containing the shared comparator and maintenance fix.
  `taf-hub/diagnostics.py` includes fifteen offline cases for legacy manifests,
  safe batch continuation, aggregate preflight failures, protected pruning,
  malformed index/installation records, read permissions and symlinks,
  localized guidance, CLI exit codes and MCP read-only diagnostics. Run them
  with `--filter taf-hub/diagnostics-`. Each case has its own fixture namespace;
  missing old evidence is never regenerated by the tests' commands.
  These cases also cover mismatched metadata paths with unrelated-file sentinels,
  unsupported/missing install schemas, invalid apps-root types, separate alias
  warnings, and applied install/upgrade/prune JSON (including `--prune-old`).
  `summary-211`, `summary-300` and `summary-mixed` cover repeated/mixed issues,
  exact counts, at most three examples per issue/policy group, default summaries
  versus complete verbose/JSON evidence, English/Chinese guidance and unchanged
  filesystem state on blocking failures. Assertions target stable semantics and
  safe repair-preview/detailed-doctor entry points, not whole legacy sentences.
  `taf-hub/repair.py` is the offline explicit-repair subset
  (`--filter taf-hub/repair-`): option conflicts, verified skips, legacy/corrupt evidence,
  fixed commit/source conflicts, private/unknown/unsafe/custom-entry rejection,
  exact old identities, multiple targets, whole-batch no-write preflight,
  all-selection and unchanged MCP repair exposure. It uses temporary homes and
  local sources, not real installations. This coverage description is not an
  acceptance result or evidence for crash durability; transaction/recovery
  acceptance requires the matching final implementation and its own run logs.
- `taf-system/conformance.sh`: doctor policy and initialization checks plus
  read-only MCP environment behavior, a multi-request MCP stdio session,
  Unicode MCP compilation, stderr isolation, and cross-process history record
  identity/append safety.
  Use `--filter taf-system/mcp-reference` to compare all five embedded English
  specifications with this checkout. Use `--filter taf-system/mcp-flow` for
  step inspection and slot resolution, `--filter taf-system/mcp-interface` for
  installed descriptions and pagination, and `--filter taf-system/mcp-invocation`
  for planning and preview checks. Pass the three binary paths explicitly for
  an unsigned development build.
  `--filter taf-system/mcp-catalog` compares the installed generation with the
  Index recommendation, records mock network requests and checks old cursors
  and plans after the text or its provenance changes. An isolated pending
  review uses a local engine stub that only reports image metadata. This case
  creates no approval and launches no container.
  `taf-system/display.py` adds `display-layout` and `display-progress-streams`:
  conservative Unicode layout, long/complex field fallback, TTY in-place progress,
  redirected/closed stderr, `TERM=dumb`, and JSON/MCP progress isolation. Run with
  `--filter taf-system/display-` against freshly built temporary candidates.
  `taf-system/command-progress.py` checks early download status using a gated
  fake downloader, TTY/pipe/dumb/closed stderr, failures, sparse external locale
  fallback and MCP silence. Its real local Git fixtures cover install, upgrade,
  repair, prune and uninstall counts/stages plus previews and JSON isolation.
  Run with `--filter command-progress`. `taf-project/publish-stage-output`
  additionally checks stage notices against the existing fake remote, including
  dry-run and repeated publication without extra writes. These tests use no
  real network, container, app installation, or publication.
- `i18n/conformance.sh`: built-in/external locale selection, runtime output,
  fallback behavior, UTF-8 stdout/stderr pipes for all three delivered
  binaries, and language invariance of shell, JSON, and MCP protocols.
  The top-level help checks cover section order, terminal display width (including
  Chinese characters), concise line counts, contact links, unchanged version
  output, and the absence of contact footers from subcommand help.
- `installer/conformance.sh`: canonical-template drift, dry-run, official and
  custom verification policy, SHA256 and signed-manifest GPG checks, archive
  safety, complete home layout, SIF permissions, collision/lock handling, transactional rollback,
  receipt integrity, post-install warnings, and idempotent reinstall behavior.
  Real installed binaries also verify built-in English/Chinese help without
  external locale files, provider-independent `auto` selection, saved-language
  preservation on reinstall, and per-command environment overrides.
  `installer/fixture-tests.py` adds 13 offline unit checks for prerequisite
  detection and the harness's explicit skip/failure semantics.
- `cli-boundary/conformance.sh` and `cli-boundary/probe.py`: startup and compiler
  errors, unavailable output streams, SIGINT, and MCP request recovery, with
  controlling-terminal and timeout checks for accidental debugger entry.

The registered conformance scripts define the current delivered-binary case set;
use the selected run's report for totals rather than a fixed development count.
A case can contain multiple subprocess assertions; counts do not imply exhaustive coverage.
The `version-order-kind-tools` and `version-order-kind-flows` cases check that
excluded app kinds cannot block CLI/MCP plans with unrelated ordering errors,
while selected kinds still fail safely and planning does not change installed files.

### Interface catalog and old-version upgrades

`--filter taf-hub/interface-catalog-` checks Index updates through the CLI and MCP.
The CLI fetches only the pinned v2 manifest. MCP fetches it on explicit request.
Both record the Index source even when there is no manifest to fetch. Mocked
GitHub and Gitee requests, local mirrors and a loopback HTTP server cover origin
changes, cache recovery and concurrent refreshes. The tests keep legacy catalog
receipts intact and reject unexpected archive downloads.

`--filter taf-hub/catalog-boundary-` covers scope, path aliases, size limits,
and old launcher paths. `--filter taf-hub/catalog-installed-` checks the exact
requests for cold and cached installs on GitHub and Gitee, retry behavior,
and repair across home aliases. A paused transfer lets a newer Index arrive
before repair can publish its selection.

`--filter taf-hub/install-interface-` checks fresh installs, forced reinstalls,
private projects and repairs against pinned local Git commits. The cases compare
the installed CWL and public review with the exact ZIP members and verify their
provenance against the selected Index. They cover preview without downloads,
bundled fallback on older indexes, legacy receipts, damaged pointers,
mismatched releases and same-revision changes to the document or review.
Fingerprints protect the existing software during description-only repairs.

`--filter taf-hub/upgrade-interfaces-` checks exact and bulk description
updates with two versions of one App installed. The cases compare per-version
JSON results with actual request counts, installed files and launcher identities.
They cover preview, retries after partial failure, private and damaged
installations, scope isolation and offline queries after removing the Index
or cache. A compiler or container invocation fails the test.

The offline Hub cases run against local Git repositories and isolated homes. They exercise catalog refresh, cache recovery, bundled and catalog descriptions, and version selection when old receipts spell the same directory differently. To test an actual upgrade, set `TAFFISH_TEST_V012_BIN` to a directory containing the published 0.12.0 `taf` and `taffish`, and select the candidate binaries as usual. The case `taf-hub/catalog-boundary-upgrade-paths` installs with the old programs and then uses the candidate to upgrade or install alongside it, execute the default command, and uninstall. Without that directory the case constructs an equivalent old-style receipt.

### Hub Scale Tests

`taf-hub/performance.py` adds two offline cases with 300 and 1000 small installed
apps. Each has real launchers, frozen files and matching build-manifest hashes.
The cases time a no-op `install --all --yes`, a full `doctor hub --json` scan,
an `install --all-installed --repair --json` preview and a targeted doctor scan.
They check human progress, complete JSON plans/doctor
evidence and a 300-app MCP plan's stderr isolation, compare filesystem inventories, then corrupt a wrapper to verify
that the next invocation detects it and refuses writes. They never fetch images
or contact a repository. Temporary disk space is required for the fixtures.

```sh
TAFFISH_TEST_PERFORMANCE_MAX_SECONDS=5 ./test/run-tests.sh \
  --taf ./target/taf --taffish ./target/taffish \
  --taffish-mcp ./target/taffish-mcp --filter taf-hub/performance- --keep-tmp
```

The limit applies separately to the no-op command, full doctor scan and repair
preview for 300 apps. It scales proportionally for 1000 apps. The targeted scan
time is reported separately.
The general suite defaults to 30 seconds to tolerate shared CI
hosts; use 5 for the focused local-disk performance acceptance check. Fixture
creation is not timed. Preserved per-case logs include `[perf]` measurements.
These limits are regression budgets, not promises for arbitrary snapshot sizes
or slow network filesystems. Internal tests additionally bound child-process
counts, check UTF-8/special paths, permissions, incomplete probe responses,
cache lifetime and delayed en/zh progress output.
Stage-specific internal tests additionally cover target filtering, alias grouping
across versions/canonical bin paths, localized enumeration/probe failures,
unknown-schema/unsafe-path refusal before deep traversal, summary counts and
whole-batch blocking before any writer. Display unit tests cover supported
Unicode widths and conservative fallback, not universal terminal/grapheme behavior.

### Installer Subset

Follow the [account and license requirements](#taffish-external-tests) above to prepare the signed package and run the installer subset.

```sh
scratch=$(mktemp -d) &&
  bash test/ci-release-payloads.sh "$scratch/release" &&
  ./test/run-tests.sh --target-dir "$scratch/release/target" --filter installer/
```

The dedicated `installer/gpg-verification` case requires `gpg`, `gpgv`, the
three signed release materials in the selected `--target-dir` (default `target/`), and current-platform binaries
matching that manifest. It copies the **complete signed manifest unchanged**,
including other-platform entries; no private key or new signature is needed.
It tests strict `gpg` and automatic verification, checks the recorded `gpg`
verification level, and rejects altered signatures/manifests/binaries, an
untrusted public key, and missing signature/key materials in strict mode.
Rejection must leave both a fresh destination and an existing installation
unchanged. Automatic mode must not bypass present but invalid signatures.

Missing tools/materials or an explicitly selected unsigned local build produce
`[SKIP]` with a reason and a separate `SKIPPED` count, never a PASS. A mismatched
default release binary, duplicate manifest entry, or invalid signature fails.
A filtered run in which every case is skipped also fails. Require actual GPG
coverage before release, as CI does, with:

```sh
./test/run-tests.sh --target-dir "$scratch/release/target" --filter installer/gpg-verification
```

Also verify the final release materials independently as described in
[Release Verification](../install/README.md#release-verification).

For source checkouts, exercise the release packager and both providers without a network connection:

```sh
python3 -I test/package-release.py
python3 -I test/installer/platform-packages.py
```

The first test runs the [unified signing and packaging script](../target/make-sha-asc.sh) against temporary payloads and disposable GPG keys. It covers the default sign-then-package path, separate-stage retries, signature reuse, UTF-8 settings passed to GPG, input locking, existing-output protection, and signing or compression failure recovery. The generated archive signer is tested separately; no maintainer key is used. macOS transport-part tests cover ordered reassembly, size boundaries, existing-output protection and split-only operation without modifying the original archive. Linux archives remain unsplit.
The second test uses a temporary GPG key and two installer copies pinned to its fingerprint.
For each provider and platform, it installs the 0.11.0 fixture and upgrades the same prefix
through 0.12.0 and 0.13.1 to the default version in `taffish.asd`. It checks that user files
survive every upgrade and that the managed Skill is present at each supported version.
The suite covers GitHub Release downloads and raw fallback, Gitee/macOS part reassembly,
both archive formats, dry runs, local package selection and renamed archives.
Missing, damaged, reordered or mismatched parts must be rejected before installation.
Failure at either verification layer must preserve the existing installation.
The tests cover the Linux notice before program execution, installation without a terminal under revision 2, explicit acceptance, refusal or EOF under older terms, `--show-runtime-license`, receipt fields and license rollback.
The personal Skill fixture also exercises the 0.13.0 to 0.13.1 transition.

For 0.13.2 release acceptance, use the actual signed 0.13.1 and 0.13.2 packages on both platforms.
Check a clean install and an in-place upgrade through each installer using `--verify gpg`.
Keep the same scope and prefix. Confirm that all three commands report 0.13.2,
the receipt identifies the new archive, managed Skill files match the new package
and existing configuration and user files survive the upgrade. Run an existing
standard App launcher with the new compiler, including a check of `TAFFISH`
and `PATH`. Test re-exported scripts separately. Reconnect MCP and compare
its offline references with the matching English standards.

In a temporary home, check each command path with an unrelated namesake and a misleading version prefix. Rejection must preserve the original bytes. Remove execute permissions from a managed binary and reinstall. All three commands must report the expected version. Parse receipts, including those for paths containing spaces, non-ASCII text or a literal backslash. Exercise system-directory creation under different masks with and without the Skill. Verify that existing permissions survive, and test access as an ordinary account separately.

To run the full external suite on the files prepared above:

```sh
test/run-tests.sh --target-dir "$scratch/release/target"
```

For 0.12.0 and later, preparation reads `target/packages-<version>/`, verifies both archive digests
against the signed manifest and installs the native package using `--local --verify gpg`. The external suite receives the installed
programs together with their original signed inner manifest. For both platforms,
[the transport check](verify-release-parts.py) verifies the Gitee part names,
order and hashes. Each part must match its byte range in the authenticated
macOS archive. The 0.11.0 branch checks all six raw binaries.

On Linux, the 0.13.x custom prefix check requires revision 2 and verifies
`runtime_license_acceptance = "installation"`. The 0.12.0 check still uses
`--accept-runtime-license`.

For 0.13.x, preparation also installs the package into a second temporary
home using the Gitee installer in local mode with `--accept-runtime-license`.
On Linux this records `flag` in the receipt. The script checks both personal
discovery links, the installed files and executable bits, and the
[Skill helpers and MCP launcher](#bundled-skill).

A non-root run covers user installation and rejects unauthorized system
mutation. Exercise the administrator-only `0755` and sticky-`1777` branches
against the suite's temporary tree with:

```sh
sudo ./test/run-tests.sh \
  --target-dir "$scratch/release/target" \
  --filter installer/system-permissions
```

Run the offline installer subset against each signed platform build in isolation.
It leaves real installation paths, remote repositories and package indexes unchanged.

The default suite does not pull images or run containers. Container tests
compile TAF and inspect generated shell contracts so they stay fast and
portable. Hub and publish tests use local fixtures and command shims; the suite
does not require network access, GitHub authentication, a real `gh` command, or
container engines, and it does not mutate real repositories. Environment
independence here means the suite isolates host state and declares its small
toolchain prerequisites; it does not reimplement the standard POSIX userland.

### Bundled Skill

For this release, compare both archives with [the file and mode list](../install/skill-files.txt).
Check personal discovery in an isolated `HOME` with no prefix or home overrides.
Keep system-link tests confined to fixture directories. Exercise both the source
and installed Skill, passing the directory that contains `SKILL.md` (a discovery
link also works). Run the following from the repository root with `server` set
to the trusted absolute path of the native test server and `skill` set to the
installed directory in the test environment.

```sh
python3 -I test/skill/helpers.py
python3 -I test/skill/mcp.py "$server"
python3 -I test/skill/mcp.py --paired "$server"
python3 -I test/skill/helpers.py --installed "$skill"
python3 -I test/skill/mcp.py --installed "$skill"
```

The standalone server check uses the Skill's two-step Flow in read-only mode.
It introduces a syntax error, uses the diagnostic to repair the draft, supplies
a missing argument and verifies the preview. It checks paging when advertised
by the server. It never runs the generated shell.

The `--paired` check uses two temporary stdio connections to compare matching and mismatched installation roots. It checks identity and blocked runner prerequisites without launching a task. Test real client discovery and independent user approval separately.

The installed MCP check must resolve the bound executable without a server
override or a TAFFISH directory on `PATH`. Use only version, tool-list and
configuration queries. In this release, an unset mode and explicit `classic` expose
management tools. Explicit `readonly` and unrecognized values exclude them.
Execution is disabled in all these cases. Use a stand-in for `execute`
pass-through. Test client discovery separately.

Compare `--dry-run` with the installed copy and links. Check opt-out, manually
removed links and explicit recovery with `--with-skill` when only the complete
Skill directory was removed. Preserve edits, partial copies and unrelated
contents. On a rollback to 0.12.0, check the retained launcher against the
older server. A missing mode field cannot establish read-only access.

Check [individual downloads followed by a platform package](installer/platform-packages.py).
A successful install with `--no-skill` must preserve that choice in the same
home. A dry run or verification failure must leave the preference unchanged.
Check that the client refresh reminder appears only when the installer confirms
at least one discovery link.

### All Installed Version Repair

`--filter taf-hub/repair-installed-` checks the `--all-installed --repair` path:
historical/latest selection, old-only installations without upgrades or dependency
installation, unreadable/unindexed/private/unknown records, type and scope filters,
English/Chinese summaries, unchanged default aliases, actual repair and idempotence.
All fixtures use isolated homes and local Git sources. The ordinary repair subset
also verifies that `--all --repair` still selects installed index.latest only.
