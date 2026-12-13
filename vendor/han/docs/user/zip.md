# han.zip · Read selected ZIP members and verify archives

[User guide](README.md) · [简体中文](zip.zh-CN.md) · [Package reference](../reference/README.md#zip)

Open a local file once, inspect its directory and decode only the members you need. For a full integrity check, visit all members without extracting them to disk. The examples use [small files in the Han checkout](../../zip/fixtures/README.md). Load `han` first. In your application, supply the path to your own ZIP instead.

The archive path is a CL pathname designator. A string can contain CL escapes or wildcards. For an OS filename, use a physical pathname that preserves the file identity. If that is impossible, stage a copy under a representable name before opening. Member names are strings inside the archive and do not use pathname syntax.

## Inspect the directory and read one member

`with-open-archive` opens a seekable binary file and closes it on normal or exceptional exit. Han checks the central directory against the local headers, verifies ranges and indexes the member names. No member needs to be decompressed to list its metadata.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (loop for entry in (han.zip:list-entries archive)
          collect (list (han.zip:entry-name entry)
                        (han.zip:entry-method entry)
                        (han.zip:entry-compressed-size entry)
                        (han.zip:entry-size entry)))))
;; => (("note.txt" 0 3 3) ("data/repeat.bin" 8 7 30) ("空.txt" 0 0 0))
```

The columns are name, compression method, compressed bytes and original bytes. Method 0 stores bytes directly. Method 8 uses [raw DEFLATE](deflate.md). To read a particular entry, use its exact name. A missing optional entry gives `nil` from `find-entry`. Calling `read-entry` with a missing name signals [`zip-entry-not-found`](../reference/zip/zip-entry-not-found.md).

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (list (han.zip:find-entry archive "Note.txt")
          (coerce (han.zip:read-entry archive "note.txt") 'list)
          (length (han.zip:read-entry archive "空.txt")))))
;; => (NIL (72 97 110) 0)
```

The two spellings of `note.txt` differ in case. The three bytes belong to the matching member. The last member exists and is empty. `read-entry` returns a fresh octet vector after checking the member’s compressed boundary, decoded length and CRC-32. Text decoding is up to the caller. Entry objects retain their metadata after the archive closes. To read the contents, pass the entry name and an open handle to the reader.

## Compute SHA-256 while Han checks the CRC

For a larger member, let `map-entry-chunks` deliver each decoded range to an incremental [SHA-256 context](digest.md). Han computes the member CRC in the same pass. The callback borrows the buffer for the duration of the call. Read only the half-open interval from `start` to `end`. Copy any data that must outlive the call.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip"))
      (ctx (han.digest:make-sha256-context)))
  (han.zip:with-open-archive (archive path)
    (let ((size (han.zip:map-entry-chunks
                 (lambda (buffer start end)
                   (han.digest:sha256-update ctx buffer :start start :end end))
                 archive "data/repeat.bin")))
      (list size (han.digest:sha256-finalize ctx)))))
;; => (30 "ebae678bcd141cc9b9d532b264f854096b645af41490c787218299e1bbc6510e")
```

Pass a function designator as the callback, either a function or a symbol naming a function. Han resolves it before reading member data, even for an empty member. An empty member delivers zero bytes and never calls the function.

Do not modify the buffer, start another read on the same handle or close the archive from the callback. A final CRC or length check can still fail after data has reached the callback. Keep any output provisional until the function returns normally. Discard partial results on failure. For independent concurrent reads, open separate handles.

## Verify an entire archive

Use `verify-archive` to check every member, including entries you have not requested individually. It returns the number of entries and the total decoded length. It reads all payloads, so there is no need to repeat this step if your application has just read and verified every member itself.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path :max-entries 3 :max-total-size 33)
    (han.zip:verify-archive archive)))
;; => values (3 33)
```

A successful check establishes internal consistency. To check which artifact you received, compare [the SHA-256 of the original file](../reference/digest/sha256-file.md) against a trusted external value. Hashing by path and opening the archive are separate operations. Keep the file and its path stable throughout both checks.

## Choose limits before opening

Both opening interfaces accept the same nonnegative integer limits. Each maximum is inclusive. The reader checks the declarations before delivering content and checks actual output against the declared size while decoding. Reading a member twice does not change the total for the archive. These limits count bytes and entries. Memory use also depends on the directory index, buffers and any results retained by the caller.

| Option | Default | What it limits |
| --- | ---: | --- |
| `:max-archive-size` | 536,870,912 | File bytes, including headers and directory |
| `:max-directory-size` | 16,777,216 | Central directory bytes |
| `:max-entries` | 32,768 | Number of members |
| `:max-entry-size` | 134,217,728 | Decoded bytes in one member |
| `:max-total-size` | 2,147,483,648 | Sum of decoded member sizes |

Use the condition readers to identify the option and compare the observed amount with the configured maximum. The sample has a 30-byte member. A 29-byte limit rejects it during opening.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-entry-size 29)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e)
      (list (han.zip:zip-limit-kind e)
            (han.zip:zip-limit-value e)
            (han.zip:zip-limit-maximum e)))))
;; => (:MAX-ENTRY-SIZE 30 29)
```

## Supported format and failures

Use single-disk classic ZIP files containing regular files with STORE or DEFLATE. The reader rejects ZIP64, split archives, encryption, data descriptors (bit 3), required versions above 2.0 and unsupported extra fields. It also rejects directory, link and special-file entries. There is no operation to write, modify or extract an archive to the filesystem.

Names use ASCII unless the UTF-8 flag (bit 11) is set. UTF-8 decoding is strict. Names are case-sensitive with no Unicode normalization. Use a relative path with forward slashes. Duplicate names, NUL, absolute paths, drive prefixes, backslashes, empty components, `.` and `..` are rejected. The reader also rejects inconsistent headers, invalid offsets and overlapping members.

The local and central headers must agree on the DOS date and time. A mismatch or a required extraction version below 1.0 for STORE or 2.0 for DEFLATE signals `zip-format-error`. The reader rejects directory, volume, device and Windows reparse flags. It also rejects an explicit nonregular Unix file type in the high four bits of the external attributes, regardless of the creator field. It accepts absent type bits or permissions alone.

For a stricter application policy, check the archive comment length in bytes and inspect the raw external attributes of each entry. The following check requires no archive comment and an explicit regular-file type in every Unix mode. Han does not decode comment contents.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (and (zerop (han.zip:archive-comment-length archive))
         (every (lambda (entry)
                  (= 8 (ldb (byte 4 28)
                            (han.zip:entry-external-attributes entry))))
                (han.zip:list-entries archive)))))
;; => T
```

Catch specific conditions before their common parent `zip-error`. Ordinary file access errors may propagate separately. This example distinguishes a damaged payload from an archive that exceeds the application’s budget.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/bad-crc.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-entry-size 1024)
        (han.zip:verify-archive archive))
    (han.zip:zip-integrity-error () :damaged)
    (han.zip:zip-limit-error () :over-budget)
    (han.zip:zip-error () :other-zip-error)))
;; => :DAMAGED
```

## Public interface

| Operation | Contract |
| --- | --- |
| [`with-open-archive`](../reference/zip/with-open-archive.md) · [`open-archive`](../reference/zip/open-archive.md) · [`close-archive`](../reference/zip/close-archive.md) | Manage the handle. The macro preserves all body values. Explicit close is idempotent. |
| [`list-entries`](../reference/zip/list-entries.md) · [`find-entry`](../reference/zip/find-entry.md) | List the directory in order or look up an exact name. |
| [`archive-comment-length`](../reference/zip/archive-comment-length.md) · [`entry-external-attributes`](../reference/zip/entry-external-attributes.md) | Read the archive comment byte count from an open handle and the raw 32-bit attributes from an entry. |
| [`entry-name`](../reference/zip/entry-name.md) · [`entry-method`](../reference/zip/entry-method.md) · [`entry-crc32`](../reference/zip/entry-crc32.md) | Read a copy of the name, the method number or the recorded CRC. |
| [`entry-size`](../reference/zip/entry-size.md) · [`entry-compressed-size`](../reference/zip/entry-compressed-size.md) | Inspect original and compressed sizes in bytes. |
| [`read-entry`](../reference/zip/read-entry.md) · [`map-entry-chunks`](../reference/zip/map-entry-chunks.md) | Read and verify one member into a vector or through a callback. |
| [`verify-archive`](../reference/zip/verify-archive.md) | Check all members and return two totals. |
| [`zip-format-error`](../reference/zip/zip-format-error.md) · [`zip-integrity-error`](../reference/zip/zip-integrity-error.md) | Distinguish damaged structure from invalid member content. |
| [`unsupported-zip-feature`](../reference/zip/unsupported-zip-feature.md) · [`zip-limit-error`](../reference/zip/zip-limit-error.md) | Distinguish unsupported format features from resource limits. |
| [`zip-entry-not-found`](../reference/zip/zip-entry-not-found.md) | Catch a required member missing from an open archive. |
| [`zip-state-error`](../reference/zip/zip-state-error.md) · [`zip-state-error-reason`](../reference/zip/zip-state-error-reason.md) | Identify a closed archive (`:closed`) or a read in progress (`:busy`). |
| [`zip-limit-kind`](../reference/zip/zip-limit-kind.md) · [`zip-limit-value`](../reference/zip/zip-limit-value.md) · [`zip-limit-maximum`](../reference/zip/zip-limit-maximum.md) | Read the limit option, observed count or bytes, and configured maximum. |
| [`zip-error`](../reference/zip/zip-error.md) | Handle ZIP reader errors, including missing members and reads after close. |
| [`help`](../reference/zip/help.md) · [`version`](../reference/zip/version.md) | Return the built-in help or version string. Pass `nil` as the stream to suppress printing. |

[Exports](../../zip/package.lisp) · [Directory checks](../../zip/directory.lisp) · [Reader](../../zip/reader.lisp) · [Regression tests](../../zip/test.lisp)
