# `han.digest:make-crc32-context`

[简体中文](make-crc32-context.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:make-crc32-context) → context
```

## Description

Create a new CRC-32/ISO-HDLC context. Feed it octets with `crc32-update` and read the final checksum with `crc32-finalize`. Each context tracks one independent message.

## Examples

An untouched context gives the empty checksum.

```lisp
(han.digest:crc32-finalize (han.digest:make-crc32-context))
;; => 0
```

Create a fresh context for each record, even when processing them in one loop.

```lisp
(loop for record in '("616263" "00ff")
      for ctx = (han.digest:make-crc32-context)
      do (han.digest:crc32-update ctx (han.digest:hex-to-octets record))
      collect (han.digest:crc32-finalize ctx))
;; => (#x352441C2 #x6CDBFD72)
```

[`crc32-update`](crc32-update.md) · [`crc32-finalize`](crc32-finalize.md) · [Source](../../../digest/core.lisp) · [Index](../README.md)
