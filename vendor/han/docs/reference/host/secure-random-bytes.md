# `han.host:secure-random-bytes`

[简体中文](secure-random-bytes.zh-CN.md)

*Function*

## Syntax

```text
(han.host:secure-random-bytes count) → octets
```

## Description

Request `count` bytes from the operating system via `getentropy` and return a fresh `(vector (unsigned-byte 8))`. Zero returns an empty vector. A negative or non-integer count signals `type-error`. The count must fit an allocatable vector.

Each system call transfers at most 256 bytes, with all bytes required for success. A source error signals `file-operation-error` with operation `:entropy`. The function never returns a partial result or falls back to a Lisp random state. Encoding and use of the bytes are up to the caller.

## Examples

Check the result type and size across a system call boundary.

```lisp
(let ((data (han.host:secure-random-bytes 257)))
  (list (typep data '(vector (unsigned-byte 8))) (length data)))
;; => (T 257)
```

Request an empty vector.

```lisp
(length (han.host:secure-random-bytes 0))
;; => 0
```

Reject an invalid byte count.

```lisp
(han.host:secure-random-bytes -1)
;; signals type-error
```

[`han.host:make-private-directory`](make-private-directory.md) · [`han.host:file-operation-error`](file-operation-error.md) · [Source](../../../host/files.lisp) · [Index](../README.md)
