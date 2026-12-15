# Han Lisp

[简体中文](README.zh-CN.md) · [Documentation](docs/README.md) · [Quick start](#load-han) · [Design philosophy](#design-philosophy) · [Packages](#packages) · [Tests](#run-the-tests)

Han is a Common Lisp library for command-line tools. It parses arguments, reads and writes files, supervises child processes, handles JSON, computes digests and reads individual ZIP entries. The ASDF system `han` loads all eleven packages.

## Documentation

- **[User guide](docs/user/README.md)** — Load Han into your own project and learn to use the packages together, for example to read JSON from a command’s output.
- **[Symbol reference](docs/reference/README.md)** — Browse the public API by package, or use the [A–Z index](docs/reference/symbols.md) if you know the name. Each entry explains the symbol’s use with examples you can run in the REPL. Function entries also describe arguments and return values. A language link opens the same entry in Chinese.
- **[Developer guide](docs/developer/README.md)** — See how the packages fit together, trace an argument conflict through the source and decide where a change belongs. The [development workflow](docs/developer/workflow.md) covers writing and testing that change.

## Load Han

Han targets Apple Silicon macOS and x86-64 Linux with SBCL, LispWorks, Unicode-enabled ECL 26.5.5 and 64-bit Clozure CL (CCL) 1.14. If you start subprocesses with CCL on Apple Silicon, see the [intermittent exit failure](docs/developer/README.md#ccl-process-exit-on-apple-silicon).

On x86-64 Linux, building Han 0.5.1 from source on any of the four Lisps requires a C11 compiler (`cc`), system development headers, writable build and temporary directories, and access to `getrandom`. The build embeds the launcher in the image. A delivered program needs no compiler or separate launcher file. [Older glibc and kernel requirements](docs/upgrade-0.5.md)

Version 0.5 adds [process supervision](docs/user/process.md) and [checked file I/O](docs/user/host.md). If you share files or locks across versions, review the [upgrade notes](docs/upgrade-0.5.md) before switching.

Use literal Unix filenames for host byte I/O. The JSON, digest and ZIP file APIs accept Common Lisp pathname designators. See the [file guide](docs/user/host.md) before passing a filename between them.

Download the source archive for your chosen version from [GitHub Releases](https://github.com/HermitHan/han-lisp/releases), or use an existing checkout. From the directory containing `han.asd`, start a REPL with Han loaded. The command below uses SBCL. The user guide gives the startup commands for each supported Lisp. [Loading instructions](docs/user/README.md#load-the-library-in-your-program)

```sh
sbcl --load load-han.lisp
```

At the REPL, read a configuration that turns retries off and leaves the timeout unspecified. Use `multiple-value-list` to see both values returned by each lookup.

```lisp
(let ((settings (han.json:parse-json "{\"retry\":false}")))
  (list (multiple-value-list (han.json:get-json settings "retry"))
        (multiple-value-list (han.json:get-json settings "timeout"))))
;; => ((NIL T) (NIL NIL))
```

`get-json` returns the field’s value and a flag indicating whether the key exists. Both lookups return `NIL` as the first value. The second value distinguishes the explicit setting from the missing field.

To use Han from your own ASDF system, add `"han"` to its `:depends-on` list once ASDF can find the checkout. [Loading Han in your program](docs/user/README.md#load-the-library-in-your-program)

## Supervise a command

Use [`han.os:run-program`](docs/reference/os/run-program.md) for text. For a deadline and bounded byte capture, use [`han.process`](docs/user/process.md). This call allows five seconds and a combined 1,024 bytes across stdout and stderr.

```lisp
(let ((r (han.process:run-program-supervised
          '("/usr/bin/printf" "%s" "OK")
          :timeout 5 :max-output-bytes 1024)))
  (list (han.process:result-reason r)
        (han.process:result-code r)
        (han.process:result-stdout-status r)
        (coerce (han.process:result-stdout r) 'list)))
;; => (:COMPLETED 0 :COMPLETE (79 75))
```

`:completed` means the child ended and both pipes reached EOF. Here it exited with code 0 and stdout contains the two bytes for `OK`. Check the reason, exit status and completeness of each channel you need before using its contents.

## Read one file from a ZIP

The [sample ZIP](zip/fixtures/README.md) in the checkout stores ten repetitions of `abc` in the DEFLATE member `data/repeat.bin`. Read just that member and compute SHA-256 over the 30 decoded bytes without extracting files to disk.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.digest:sha256-octets (han.zip:read-entry archive "data/repeat.bin"))))
;; => "ebae678bcd141cc9b9d532b264f854096b645af41490c787218299e1bbc6510e"
```

`read-entry` checks that member’s length and CRC before returning. For larger files, [hash the entry in chunks](docs/user/zip.md#compute-sha-256-while-han-checks-the-crc).

## Design philosophy

The ten runtime packages outside `han.host` use one ANSI Common Lisp codebase. Implementation calls, operating-system conventions and reader conditionals such as `#+` and `#-` belong in `han.host`. ASDF selects the SBCL, LispWorks, ECL or CCL adapter. For example, `han.json` parses four hex digits and combines surrogate pairs. The host maps the resulting Unicode scalar to a Lisp character and opens files in UTF-8.

Han defines what a caller can rely on. For example, `han.path:->namestring` returns a filename string or signals a file error for a pathname the host cannot spell. A CLI that requests success exits with status 1 if flushing its result to standard output fails. Executable lookup still follows each machine’s search order, and a child’s final status is available after it exits. [Portability contracts and limits](docs/developer/README.md#portability-boundary)

Each new host adapter is tested alongside the existing ones. A change to an existing backend starts with a reproducible defect. Before delivery, we also run TAFFISH against the candidate Han sources in its `vendor/han` directory. [Developer workflow](docs/developer/workflow.md#check-taffish-as-a-consumer)

[Digests](docs/user/digest.md), [raw DEFLATE decoding](docs/user/deflate.md) and [ZIP reading](docs/user/zip.md) use the Common Lisp sources in this checkout. They require no online package installation, external archive tools or native cryptography libraries.

## Packages

| Package guide | What it does | Example entry |
| --- | --- | --- |
| [`han.args`](docs/user/args.md) | Declare options and positional arguments, bind input and inspect diagnostics. | [`get-arg`](docs/reference/args/get-arg.md) |
| [`han.path`](docs/user/path.md) | Construct paths, list directories and copy files. | [`join-path`](docs/reference/path/join-path.md) |
| [`han.os`](docs/user/os.md) | Read text, look up environment variables and capture command output. | [`run-program`](docs/reference/os/run-program.md) |
| [`han.process`](docs/user/process.md) | Capture stdout and stderr as bytes with size limits and a deadline, or start a background program. | [`run-program-supervised`](docs/reference/process/run-program-supervised.md) |
| [`han.host`](docs/user/host.md) | Inspect terminals, control children, read regular files with size checks and publish files atomically. | [`atomic-replace-file`](docs/reference/host/atomic-replace-file.md) |
| [`han.json`](docs/user/json.md) | Parse or write JSON and look up fields in an object. | [`get-json`](docs/reference/json/get-json.md) |
| [`han.digest`](docs/user/digest.md) | Compute SHA-256 and CRC-32 over bytes, binary streams or files. | [`sha256-file`](docs/reference/digest/sha256-file.md) |
| [`han.deflate`](docs/user/deflate.md) | Decode a bounded raw DEFLATE stream. | [`inflate-octets`](docs/reference/deflate/inflate-octets.md) |
| [`han.zip`](docs/user/zip.md) | Look up ZIP entries by name and verify their lengths and CRCs. | [`read-entry`](docs/reference/zip/read-entry.md) |
| [`han.source`](docs/user/source.md) | Build a text parser with a character cursor, saved positions and source spans. | [`source-reset`](docs/reference/source/source-reset.md) |
| [`han.test`](docs/user/test.md) | Define tests, make assertions and run registered cases. | [`deftest`](docs/reference/test/deftest.md) |

## Run the tests

[Han tests](.github/workflows/ci.yml) runs on pushes to `main`, pull requests and manual dispatch. GitHub Actions tests SBCL, Unicode ECL and CCL on both macOS and Linux. Release testing also covers LispWorks on both platforms.

Run these checks from the checkout root with SBCL. The guide, fixture, delivery and differential checks use the standard library of Python 3.10 or later. Han itself runs without Python.

| Check | Command |
| --- | --- |
| [Library tests](docs/developer/workflow.md#run-the-suite-from-the-checkout) | `sbcl --script scripts/check-suite.lisp` |
| [Supervision in a delivered program](docs/developer/workflow.md#test-process-supervision) | `python3 scripts/check-supervision.py sbcl` |
| [Bilingual symbol reference and examples](docs/developer/workflow.md#verify-the-symbol-reference) | `sbcl --script scripts/check-reference.lisp` |
| [Documentation links, README and guide examples](docs/developer/workflow.md#check-documentation-links-and-guide-examples) | `python3 scripts/check-docs.py` |
| [ZIP fixtures](zip/fixtures/README.md) | `python3 zip/fixtures/build-fixtures.py` |
| [Digest, DEFLATE and ZIP differential tests](docs/developer/workflow.md#check-digests-and-compressed-data) | `python3 scripts/check-data.py` |

## Origin and license

Han began as the `vendor/han` library in TAFFISH. The standalone project started with the [TAFFISH v0.11.0 sources](https://github.com/taffish/taffish/tree/4697321b9b8570e5b9862423c62620191bd21522/vendor/han) and is distributed under the [MIT License](LICENSE).
