# `han.digest:sha256-finalize`

[简体中文](sha256-finalize.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:sha256-finalize context &key (format :hex)) → digest
```

## Description

Finish a SHA-256 message. The default `:format :hex` returns 64 lowercase hexadecimal digits. Use `:format :octets` for a fresh vector of 32 bytes. An invalid format signals `type-error` before an open context is sealed. Repeated calls can switch formats. Changing a returned value does not alter the stored digest. Further calls to `sha256-update` signal an error.

## Examples

Read the digest after two separate updates.

```lisp
(let ((ctx (han.digest:make-sha256-context)))
  (han.digest:sha256-update ctx (han.digest:hex-to-octets "6162"))
  (han.digest:sha256-update ctx (han.digest:hex-to-octets "63"))
  (han.digest:sha256-finalize ctx))
;; => "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
```

Modify the binary copy, then retrieve the original digest in hexadecimal.

```lisp
(let* ((ctx (han.digest:make-sha256-context))
       (bytes (han.digest:sha256-finalize ctx :format :octets)))
  (setf (aref bytes 0) 0)
  (han.digest:sha256-finalize ctx :format :hex))
;; => "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
```

[`make-sha256-context`](make-sha256-context.md) · [`sha256-update`](sha256-update.md) · [`octets-to-hex`](octets-to-hex.md) · [Source](../../../digest/sha256.lisp) · [Index](../README.md)
