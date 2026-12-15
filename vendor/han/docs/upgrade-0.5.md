# Upgrading from Han 0.4 to 0.5

[简体中文](upgrade-0.5.zh-CN.md) · [User guide](user/README.md) · [Development workflow](developer/workflow.md)

Keep the ASDF dependency `han`. If your program uses the new symbols, declare `(:version "han" "0.5.0")`. Load `han.dev` for Han’s own tests. Reloading the runtime now preserves a caller’s registered tests.

Rebuild the application in a fresh Lisp process when changing versions. The internal layout of argument specifications has changed. Each loading script now selects its own checkout temporarily. If ASDF does not already know the checkout, load `load-han.dev.lisp` explicitly for development.

## From 0.5.0 to 0.5.1

Existing calls stay the same. If your application requires these compatibility fixes, declare `(:version "han" "0.5.1")` in its ASDF dependencies. Replace the full source tree, including the [C source](../host/child-linux.c), and rebuild in a fresh Lisp process. macOS keeps its existing launch mechanism.

On x86-64 Linux, all four Lisps require a C11 compiler named `cc`, system development headers and writable cache and temporary directories. The build uses `getrandom` to name a private directory. Each invocation of `load-han.lisp` or `load-han.dev.lisp` forces a rebuild. A regular `asdf:load-system` can reuse current compiled files. The delivered application needs no separate launcher, companion shared object or runtime compiler.

The Linux target is x86-64 with glibc 2.17 or later. The kernel must also provide `getrandom` and `memfd_create` with sealing (upstream Linux 3.17 or a distribution backport). Controlled launches need accessible `/proc/self/fd` and permission to load the embedded module. Handle [child errors](reference/host/child-process-error.md) or a file error with operation `:entropy` when a capability is unavailable. The glibc version alone cannot predict compatibility.

One LispWorks 8.1.2 executable passed on selected Linux systems with glibc 2.17 through 2.39. In separate VMs with the same UBI 7.9 runtime libraries (glibc 2.17), the CentOS 7.9 kernel `3.10.0-1160.el7.x86_64` and Ubuntu kernel `4.4.0-21-generic` passed. The Ubuntu kernel `3.13.0-24-generic` lacked the required calls. Check the actual distribution kernel and its permissions. Random bytes can block during early boot. Other Lisp runtimes and applications can impose higher requirements. See [run-program](reference/host/run-program.md) for the limits of the legacy text interfaces.

## Choose the new process and file interfaces

- Existing text commands can keep using [`han.os:run-program`](reference/os/run-program.md). For raw bytes, output limits or cancellation, use [`han.process:run-program-supervised`](reference/process/run-program-supervised.md). Supply an absolute program path, separate arguments and a byte budget for captured output. It returns one result object. Check the stop reason, actual exit status and output completeness independently.
- [`start-child`](reference/host/start-child.md) returns its own token. Existing `host-process` handles continue to use `process-wait` and `process-close`. Their launchers retain the original environment conventions. On the new APIs, `:environment-mode :replace` with `:environment nil` gives the child an empty environment. Use `:merge` to add or override entries in the inherited environment.
- On a partially failed supervised run, inspect `result-close-error` as well as the first cleanup error. A close failure can carry a live wait token. During nonlocal exit, the host retains failed waits. Long-running applications can poll them with `han.host:reap-pending-children`.
- [`write-file-octets-exclusive`](reference/host/write-file-octets-exclusive.md) rejects an existing target. [`write-file-octets-atomically`](reference/host/write-file-octets-atomically.md) can replace an existing regular file. The new file defaults to mode 0600. Set `:mode` explicitly when updating an executable. File sync is on by default for atomic writes. Directory sync remains the application’s responsibility.

## A filename crosses the OS boundary

Treat `HOME` and temporary directory variables as literal Unix directories. Empty values are skipped. A name that the implementation treats as a wildcard can signal `file-error`. The JSON, digest and ZIP file functions retain CL pathname syntax. A backslash in a raw string may select another file. Prefer [host byte I/O](user/host.md) followed by a content API, or use a verified physical pathname.

Pass a literal Unix filename directly to file operations that accept it. If you have a concrete physical pathname, use [native-namestring](reference/host/native-namestring.md) for a single OS argument. [->namestring](reference/path/to-namestring.md) still produces a Common Lisp namestring, which can contain escapes. Keep shell quoting separate.

```lisp
(let ((name "events[1].log"))
  (string= name (han.host:native-namestring name)))
;; => T
```

SBCL now uses the same file for literal and pathname forms when appending and locking. Before upgrading a shared writer, stop old writers and inspect any unexpected escaped filenames. Han never merges files or removes an old lock on your behalf.

Use [checked deletion](reference/path/delete-directory-tree-checked.md) for a directory whose parent you control. It refuses a final symlink. The original deletion operation can follow a link. A checked operation cannot prevent a concurrent replacement of a directory component.

## Calls to review

Use `equalp` for built-in argument tables when merging case variants. If merged argument names or default references differ only in case, every spelling must be absent or resolve to the same object (`eq`). Otherwise `bind-args` signals `simple-error` before processing argv.

- [Argument specifications](user/args.md) compare literal defaults case-sensitively and references structurally. A required value that resolves to a declared missing argument now produces `:missing-required`. Explicit empty input remains valid. Multiple missing values are reported in declaration order.
- At the outer executable entry point use [with-cli-error-boundary](reference/host/with-cli-error-boundary.md). The old private macro forwards to it during the 0.5 series. Library functions should signal conditions to their caller.
- [Lock timeouts](reference/host/file-lock-timeout.md) still match `simple-error`. [Replacement failures](reference/host/atomic-replacement-error.md) still match `file-error`. A protected callback can itself take a lock and signal a lock condition. Distinguish failure to enter the callback from failure inside it.
- [parse-json-unique-keys](reference/json/parse-json-unique-keys.md) rejects repeated decoded keys in each object. Existing JSON readers keep the last value. [ZIP conditions](user/zip.md) expose missing members, invalid archive state and individual limits through the existing `zip-error` hierarchy.
