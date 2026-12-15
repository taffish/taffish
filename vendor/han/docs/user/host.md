# han.host

[User guide](README.md) · [简体中文](host.zh-CN.md) · [Package symbol index](../reference/README.md#host)

Use `han.host` to control a child process, query the real terminal, or coordinate writers through an OS file lock. It supplies adapters for SBCL, LispWorks, Clozure CL (CCL) 1.14 and Unicode-enabled ECL. For everyday command execution and path assembly, [han.os](os.md) and [han.path](path.md) offer higher-level operations. All unqualified names below refer to `han.host`.

## Run a child process

For a finished result, pass argv as a nonempty list of strings. Capture stdout and stderr separately and inspect the exit code as the third value.

```lisp
(multiple-value-list
 (han.host:run-program-sync
  '("/bin/sh" "-c" "printf result; printf detail >&2; exit 7")))
;; => ("result" "detail" 7)
```

For a live child, supply an existing executable path and an argument list. Read from the handle and wait for completion. This example's child writes one short message to stdout and nothing to stderr.

```lisp
(let ((child (han.host:run-program "/bin/sh"
                                   :arguments '("-c" "printf ready"))))
  (unwind-protect
       (let ((message (read-line (han.host:host-process-output-stream child) nil)))
         (han.host:process-wait child)
         (list message (han.host:process-exit-code child)))
    (han.host:process-close child)))
;; => ("ready" 0)
```

| Operation | Contract |
| --- | --- |
| [`run-program-sync command &key input (output :string) (error-output :string) (ignore-error-status t)`](../reference/host/run-program-sync.md) | Waits for completion. A list supplies program and arguments directly. A string is a shell command. Each captured channel yields a string, followed by the integer exit status for a normal exit. A nonzero integer status signals an error when `ignore-error-status` is `nil`. |
| [`run-program program &key arguments input directory environment`](../reference/host/run-program.md) | Starts a child and returns a [`host-process`](../reference/host/host-process.md). `program` must name an existing file. To find a program by name, use `han.os:find-executable`. Set `directory` to run in an existing directory while the parent keeps its own. Omitting `environment` inherits the parent’s environment. The linked reference describes each backend’s explicit environment format. |
| [`process-status process`](../reference/host/process-status.md), [`process-exit-code process`](../reference/host/process-exit-code.md) | Query without blocking. Status can be `:running`, `:exited`, or `:unknown` depending on backend. The exit code is `nil` while unavailable. |
| [`process-wait process`](../reference/host/process-wait.md), [`process-close process`](../reference/host/process-close.md) | Wait returns the original handle after completion. Close releases process resources and streams and returns `nil`. Closing a handle does not request child termination. |

**Synchronous input and output.** With `input` omitted, the child sees EOF. A character stream supplies its remaining contents, and `t` selects `*standard-input*`. A filename can specify the input file. For each output channel, `:string` captures text. `t` or a character output stream replays the captured text after the command finishes and returns `nil` for that channel. Capture and replay use temporary files, so this mode needs a writable temporary directory.

Omitting `:input` or passing `nil` supplies EOF through an empty temporary file. This requires a writable temporary directory even if both outputs go directly to files.

On LispWorks, ECL and CCL, `"./worker"` is resolved in the supplied child directory. Use an absolute executable path if the same program should run in several directories. Explicit values for `PWD` and `OLDPWD` are passed to the child as environment data. When you supply `:directory` on Linux with LispWorks 8.1.2, the directory must be readable and searchable, and `/proc/self/fd` must be accessible. [Working directory and launch errors](../reference/host/run-program.md)

**Live pipes.** A child can block when either output pipe fills. With `run-program`, drain both pipes concurrently and protect cleanup with `unwind-protect`. Use [han.process](process.md) for bounded concurrent byte capture and a deadline.

| Handle API | Meaning |
| --- | --- |
| `host-process`, [`make-host-process &key backend native-handle pid input-stream output-stream error-stream exit-code signal-code`](../reference/host/make-host-process.md) | The structure type and its constructor. Normally obtain a populated handle from `run-program`. |
| [`host-process-backend process`](../reference/host/host-process-backend.md), [`host-process-native-handle process`](../reference/host/host-process-native-handle.md) | Backend keyword and implementation-specific status/resource handle. |
| [`host-process-pid process`](../reference/host/host-process-pid.md) | Child process identifier when supplied by the backend. |
| [`host-process-input-stream process`](../reference/host/host-process-input-stream.md), [`host-process-output-stream process`](../reference/host/host-process-output-stream.md), [`host-process-error-stream process`](../reference/host/host-process-error-stream.md) | The input slot depends on backend and launch options. The stdout and stderr accessors return the child pipes to read. |

## Drive a child from your own event loop

[`start-child`](../reference/host/start-child.md) returns an owned token and a PID for diagnostics. Pass the token to every subsequent operation. Give the token a single driver. A `host-process`, a caller-constructed structure or a PID cannot substitute for this token.

On x86-64 Linux, `start-child` and both higher-level launchers share one implementation. A directory change affects only the child. A missing executable or working directory signals a startup error with operation `:spawn`. If the system cannot load the embedded launcher the operation is `:launcher`. [Deployment requirements](../upgrade-0.5.md)

Supply an absolute executable path and separate arguments. You can set the child’s working directory. The default environment is inherited. Use `:environment-mode :merge` for additions and overrides, or `:replace` to pass only the listed entries. Both take an association list of string pairs such as `:environment '(("LANG" . "C") ("TAG" . ""))`. With `:replace`, `nil` supplies an empty environment. By default stdin reads from the null device and each output goes to its own pipe.

Set `:input` to `:null` or `:inherit`. Each of `:output` and `:error-output` also accepts `:pipe`. Inheritance uses the corresponding OS descriptor. Other descriptors are closed at launch. This interface has no stdin pipe. For a program that starts another instance of itself, supply a trusted absolute path. The first argument in a process’s original command line may name an interpreter or an alias.

| Operation | Contract |
| --- | --- |
| [`read-child-events`](../reference/host/read-child-events.md) | Check both pipes at once. Each return value, stdout first and stderr second, is a byte block, `:eof`, or `nil` for no event on this call. Track EOF independently and keep draining the other pipe. |
| [`child-status`](../reference/host/child-status.md) | Return the state, exit code or signal number, and wait timeout flag. The default is an immediate check. A timed-out wait does not terminate the child. Avoid waiting indefinitely for exit while a pipe can still fill. |
| [`monotonic-time`](../reference/host/monotonic-time.md) | Subtract two readings for elapsed seconds. Keep deadlines separate from calendar timestamps. |
| [`terminate-child`](../reference/host/terminate-child.md) | Request termination of the running direct child. Use `:force t` for a forced stop. Check status afterwards. Descendants can still be active. |
| [`close-child`](../reference/host/close-child.md) | Release local pipes and transfer any remaining wait. Closing is idempotent and sends no termination request. Collect the status and data you need before closing. |
| [`reap-pending-children`](../reference/host/reap-pending-children.md) | Poll waits retained after exceptional cleanup. Each new launch also polls once. Use `close-child :defer-on-error t` when a nonlocal exit cannot return a token. |

On [`child-process-error`](../reference/host/child-process-error.md), inspect [`child-error-operation`](../reference/host/child-error-operation.md) and [`child-error-errno`](../reference/host/child-error-errno.md) for the failed operation and an available OS error number. A launch failure is distinct from a program that ran and exited with code 127. If [`child-error-token`](../reference/host/child-error-token.md) returns a token, the child started but the handoff for reaping failed. Keep the token and wait or retry closing. Do not relaunch.

## Inspect or configure the running Lisp

| Operation | Contract |
| --- | --- |
| [`argv &optional keep-first`](../reference/host/argv.md) | Returns the host argument list with its first element removed by default. A true argument keeps the program element. ECL decodes each complete OS argument as UTF-8, including empty and long arguments. CCL includes switches left after kernel option processing. For a script launched with `--`, the application arguments follow that separator. |
| [`getenv name`](../reference/host/getenv.md), [`cwd`](../reference/host/cwd.md), [`current-process-id`](../reference/host/current-process-id.md) | Read an environment string or `nil`, the working directory namestring or `nil`, and the current Lisp process's OS PID, respectively. |
| [`working-directory-pathname`](../reference/host/working-directory-pathname.md), [`pathname-directory-list`](../reference/host/pathname-directory-list.md) | Resolve the Lisp working directory, signaling on failure; inspect a pathname’s directory hierarchy without probing the filesystem. |
| [`current-user`](../reference/host/current-user.md), [`home-directory`](../reference/host/home-directory.md) | Return the user name or an existing home directory namestring, respectively; unavailable values are `nil`. |
| [`find-executable`](../reference/host/find-executable.md), [`shell-command-argv`](../reference/host/shell-command-argv.md) | Find distinct candidate paths as multiple values, or build the argv for a command intended for a shell. |
| [`with-open-utf8-file`](../reference/host/with-open-utf8-file.md) | Open a UTF-8 character file with the usual `with-open-file` lifetime and return values. |
| [`unicode-scalar-char`](../reference/host/unicode-scalar-char.md), [`char-unicode-scalar`](../reference/host/char-unicode-scalar.md) | Convert between a Unicode scalar and a Lisp character. A missing mapping returns `nil`. |
| [`standard-input-terminal-p`](../reference/host/standard-input-terminal-p.md), [`standard-output-terminal-p`](../reference/host/standard-output-terminal-p.md), [`standard-error-terminal-p`](../reference/host/standard-error-terminal-p.md) | Check whether file descriptor 0, 1 or 2 is a terminal. Rebinding Lisp streams does not change this query. |
| [`prepare-runtime-io`](../reference/host/prepare-runtime-io.md) (macro), [`configure-runtime-io`](../reference/host/configure-runtime-io.md) | At a delivered CLI entry point, call prepare before configure. On LispWorks the former sets full-character and UTF-8 console policy. The latter also replaces `*standard-output*`, `*error-output*` and `*trace-output*` with streams for live descriptors (trace goes to stderr). On SBCL, ECL and CCL both return `t` and preserve the existing streams. |
| [`with-character-output-to-string (stream) &body body`](../reference/host/with-character-output-to-string.md) | Macro. Evaluates the body with a character output stream and returns the generated full-character string, including non-ASCII characters. |
| [`escape-sh-token value`](../reference/host/escape-sh-token.md) | Returns a token quoted for a POSIX shell. Embedded apostrophes survive as data, and `nil` means an empty token. |
| [`quit &optional (code 0)`](../reference/host/quit.md) | Flushes standard output and standard error, then exits. A stdout flush error changes success (0) to 1 and preserves an explicitly requested nonzero code. The final stderr flush is best effort, including for optional progress messages. |
| [`*supported-implementations*`](../reference/host/var-supported-implementations.md), [`unsupported-host-function`](../reference/host/unsupported-host-function.md) | The variable lists `"SBCL"`, `"LispWorks"`, `"ECL"` and `"CCL"`. All adapters define this error type. The fallback backend signals it for unsupported primitives. |
| [`help &optional stream`](../reference/host/help.md), [`version &optional stream`](../reference/host/version.md) | Return the help text or version string and print to the supplied stream (default `*standard-output*`). Use `nil` to obtain just the string. |

Use [`with-cli-error-boundary`](../reference/host/with-cli-error-boundary.md) at the outermost entry point of an executable. It returns all normal values and reports unhandled errors to stderr before requesting exit status 1. Keep library code independent of this exit policy. The process constructor and native handle are advanced interfaces. A native handle is meaningful to its own backend only.

## Filename conventions

| Operation | How to pass a path |
| --- | --- |
| `file-info`, byte I/O, locks, line append and external command arguments | Keep the literal Unix filename. Convert a physical pathname with `native-namestring`. |
| `with-open-utf8-file`, JSON file I/O, file digests and ZIP opening | Supply a CL pathname designator. A string is parsed as a CL namestring. Escapes can select another file, and wildcard syntax can cause errors. |
| `home-directory` and `temporary-directory` | Environment entries use literal Unix syntax. Empty entries are skipped. The first function returns a CL namestring or `nil`, the second a directory pathname. |

To pass a nonempty CL namestring `s` to the OS, use `(han.host:native-namestring (pathname s))`. A string passed directly to `native-namestring` keeps every escape character. Some operating system names cannot be expressed as concrete pathnames on every implementation. For example, ECL 26.5.5 treats a backslash as a wildcard in directory components. Han signals `file-error` for a wild environment directory.

For the literal name `letter\a.json` a CL parser may select `lettera.json` instead. Keep the raw name for byte I/O, then pass the contents to the digest and JSON parsers. The two digits below are ASCII. For general JSON, decode the bytes as UTF-8 before parsing.

```lisp
(let* ((root (han.host:make-private-directory (han.host:temporary-directory)))
       (name (concatenate 'string root "letter\\a.json"))
       (data (han.digest:hex-to-octets "3131")))
  (unwind-protect
       (progn
         (han.host:write-file-octets-exclusive name data)
         (let ((bytes (han.host:read-regular-file-octets name :max-bytes 2)))
           (list (equal (han.digest:sha256-octets bytes)
                        (han.digest:sha256-octets data))
                 (han.json:parse-json (map 'string #'han.host:unicode-scalar-char bytes)))))
    (han.host:delete-directory-tree-checked root)))
;; => (T 11)
```

## Append a record under a lock

`(append-utf8-line path line)` creates missing parent directories, appends the string as UTF-8 plus one newline, and returns the prepared file pathname. A string path is treated as an OS filename. An existing terminal newline in `line` is preserved, so supply a record without its terminator for one line per call. [Append a UTF-8 line](../reference/host/append-utf8-line.md)

`(call-with-exclusive-file-lock lock-path function :timeout 5)` calls a zero-argument function while holding an exclusive OS lock and returns all the function's values. All cooperating writers must keep using the same lock file, including between calls. For an event log, each writer passes a callback such as `(lambda () (han.host:append-utf8-line log-path record))`. The lock is released on normal return or an error. The nonnegative timeout is in seconds, defaults to five, and zero attempts the lock once. Contention beyond the timeout signals an error. This operation uses `flock` on macOS and Linux with the supported Lisp implementations. [Exclusive file lock](../reference/host/call-with-exclusive-file-lock.md)

A [`file-lock-timeout`](../reference/host/file-lock-timeout.md) is a [`file-lock-error`](../reference/host/file-lock-error.md) and a `simple-error`. To distinguish opening, locking and timeout failures, read the [operation](../reference/host/file-lock-error-operation.md), [original path](../reference/host/file-lock-error-path.md) and [OS error number](../reference/host/file-lock-error-errno.md). The callback's own errors propagate unchanged, including errors raised by an inner lock.

Use [`native-namestring`](../reference/host/native-namestring.md) for an OS filename derived from a physical pathname. Pass literal strings directly. A CL namestring can contain escape characters that would select another file. Before upgrading concurrent writers using names with special characters, stop the old writers and confirm that all versions use the same lock file.

## Reading and publishing binary files

Write a record in a directory you control, then accept only an input with a single hard link. The writers take a `(vector (unsigned-byte 8))`. The reader checks the file type and size, reads the bytes and rechecks the attributes on the same open descriptor. It also checks the path identity.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "journal")))
  (unwind-protect
       (progn
         (han.host:write-file-octets-atomically
          path (make-array 3 :element-type '(unsigned-byte 8)
                             :initial-contents '(0 255 10)))
         (multiple-value-bind (data info)
             (han.host:read-regular-file-octets
              path :max-bytes 1024 :check (lambda (m) (= (getf m :nlink) 1)))
           (list (coerce data 'list) (getf info :size))))
    (han.host:delete-directory-tree-checked dir)))
;; => ((0 255 10) 3)
```

These operations take literal Unix names or concrete physical pathnames. Reading rejects a final symlink. Keep parent directories and intermediate components under your control and prevent entry swaps during publication and permission changes. The reader detects only changes observable at its checks. Writes transfer raw bytes. `:sync t` calls `fsync` on the same file before closing it. This omits directory sync and cannot guarantee durability across power loss.

| Operation | Contract |
| --- | --- |
| [`make-private-directory parent`](../reference/host/make-private-directory.md) | Create a fresh 0700 directory. Returns a literal name ending in `/`. |
| [`create-directory path &key mode`](../reference/host/create-directory.md) | Create one directory exclusively. Its parent must exist. Default mode 0700. |
| [`file-info path &key follow-links`](../reference/host/file-info.md) | Inspect the last link itself by default. The result is a property list. Use `:follow-links t` to inspect its target. |
| [`read-regular-file-octets path &key max-bytes check`](../reference/host/read-regular-file-octets.md) | Supply a nonnegative byte limit. Optionally check attributes before reading. Returns bytes and verified attributes. |
| [`write-file-octets-exclusive path octets &key mode sync`](../reference/host/write-file-octets-exclusive.md) | Create a new file, failing if it exists. Defaults to 0600 with no file sync. |
| [`write-file-octets-atomically path octets &key mode sync`](../reference/host/write-file-octets-atomically.md) | Publish a complete new file via a sibling temporary file. Defaults to 0600 and file sync. |
| [`set-file-permissions path mode`](../reference/host/set-file-permissions.md) | Set permission bits 0000–0777 on a regular file or directory. |
| [`user-id &key effective`](../reference/host/user-id.md) | Read the numeric real user ID or, with `:effective t`, the effective ID. |
| [`secure-random-bytes count`](../reference/host/secure-random-bytes.md) | Read exactly `count` bytes from the OS random source. Failure is explicit. |

Catch [`file-operation-error`](../reference/host/file-operation-error.md) and inspect [`file-operation-error-operation`](../reference/host/file-operation-error-operation.md) and [`file-operation-error-errno`](../reference/host/file-operation-error-errno.md) for the operation and available system error number. The rename step still signals [`atomic-replacement-error`](../reference/host/atomic-replacement-error.md).

## Filesystem operations

For replacement failures, catch [`atomic-replacement-error`](../reference/host/atomic-replacement-error.md) as a `file-error`, or inspect its [reason](../reference/host/atomic-replacement-error-reason.md).

To publish a file, finish writing and close a staged regular file on the target filesystem. Pass its literal filename and the exact target filename as strings to `(han.host:atomic-replace-file source target)`. For example, a file named `staged.tmp` can replace a file named `launcher`. The target keeps the staged file’s permission bits, so set its executable mode before the call. A reader with the old file open can finish reading it. Opening the target after the switch gives the complete new file.

The application chooses which files may be replaced and must keep other writers from changing either directory entry or its parent during the call. Both parent directories must already exist. A cross-filesystem move or a directory target signals `file-error` and leaves both paths intact. The symbol reference includes runnable examples for creating a target, replacing it while a reader is active, and handling an error. [Atomic file replacement](../reference/host/atomic-replace-file.md)

| Operation | Contract |
| --- | --- |
| [`file-exists-p path`](../reference/host/file-exists-p.md), [`directory-exists-p path`](../reference/host/directory-exists-p.md) | Return the matching file or directory pathname, or `nil`. |
| [`directory-files directory`](../reference/host/directory-files.md), [`subdirectories directory`](../reference/host/subdirectories.md) | Return lists of immediate children of the requested kind. |
| [`copy-file source target`](../reference/host/copy-file.md) | Copies bytes, creates parent directories, replaces an existing target and returns the target argument. |
| [`atomic-replace-file source target`](../reference/host/atomic-replace-file.md) | Atomically moves a prepared regular file to the exact target name, creating or replacing a regular file there. Returns `t`. |
| [`delete-directory-tree-checked directory &key (if-does-not-exist :ignore)`](../reference/host/delete-directory-tree-checked.md) | Removes a caller-controlled tree and rejects a final symlink, including one followed by slashes. The caller must control the parent and exclude concurrent path changes. |
| [`delete-directory-tree directory &key (validate t) (if-does-not-exist :ignore)`](../reference/host/delete-directory-tree.md) | Recursively removes the directory with Unix `rm` and returns `t`. Validation rejects the root directory. An absent target returns `nil` with `:ignore` or signals an error with `:error`. |
| [`temporary-directory`](../reference/host/temporary-directory.md) | Returns the directory pathname from the first nonempty value of `TMPDIR`, `TEMP` or `TMP`, or the default `/tmp/`. |

See the [exports](../../host/package.lisp), [shared implementation](../../host/common.lisp), [SBCL adapter](../../host/sbcl.lisp), [LispWorks adapter](../../host/lispworks.lisp), [ECL adapter](../../host/ecl.lisp), [CCL adapter](../../host/ccl.lisp), [owned children](../../host/child.lisp), [file operations](../../host/files.lisp), [host tests](../../host/test.lisp) and [file tests](../../tests/files.lisp).
