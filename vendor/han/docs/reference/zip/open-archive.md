# `han.zip:open-archive`

[简体中文](open-archive.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:open-archive path &key (max-archive-size 536870912)
                           (max-directory-size 16777216) (max-entries 32768)
                           (max-entry-size 134217728) (max-total-size 2147483648)) → archive
```

## Description

Open a seekable ZIP file for reading and retain the validated directory and file handle. The reader checks the directory, local headers, entry names and byte ranges up front. It checks each payload when read. Call `close-archive` on every exit or use `with-open-archive`.

The defaults allow a 512 MiB archive, a 16 MiB central directory, 32,768 entries, 128 MiB per decoded entry and 2 GiB of decoded data in total. Each limit must be a nonnegative integer and is inclusive. An invalid limit argument signals `type-error` before the file is opened. An archive exceeding a valid limit signals `zip-limit-error`. Use [`zip-limit-kind`](zip-limit-kind.md) to identify the limit that was exceeded.

Single-disk classic ZIP files can contain regular files stored directly or compressed with DEFLATE. Encryption, data descriptors, ZIP64 and required extraction versions above 2.0 signal `unsupported-zip-feature`. Names must be safe relative paths encoded in ASCII or marked as UTF-8. See the [example files](../../../zip/fixtures/README.md) for the sample contents.

The reader compares the DOS date and time in both headers. A disagreement or a required extraction version below 1.0 for STORE or 2.0 for DEFLATE signals `zip-format-error`. It rejects directory, volume, device and reparse flags and any explicit nonregular Unix type regardless of the creator field. Missing type bits and permissions alone are accepted.

The archive path is a CL pathname designator. A string can contain CL escapes or wildcards. For an OS filename, use a physical pathname that preserves the file identity. If that is impossible, stage a copy under a representable name before opening. Member names are strings inside the archive and do not use pathname syntax.

## Examples

Keep a handle across lookups and close it even if the lookup fails.

```lisp
(let* ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip"))
       (archive (han.zip:open-archive path)))
  (unwind-protect
       (list (han.zip:entry-size (han.zip:find-entry archive "note.txt"))
             (han.zip:entry-size (han.zip:find-entry archive "data/repeat.bin")))
    (han.zip:close-archive archive)))
;; => (3 30)
```

Reject the three-entry example before reading any member contents.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (let ((archive (han.zip:open-archive path :max-entries 2)))
    (han.zip:close-archive archive)))
;; signals han.zip:zip-limit-error
```

[`with-open-archive`](with-open-archive.md) · [`close-archive`](close-archive.md) · [`list-entries`](list-entries.md) · [`verify-archive`](verify-archive.md) · [`zip-error`](zip-error.md) · [Source](../../../zip/reader.lisp) · [Index](../README.md)
