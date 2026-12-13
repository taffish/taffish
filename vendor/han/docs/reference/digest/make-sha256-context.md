# `han.digest:make-sha256-context`

[简体中文](make-sha256-context.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:make-sha256-context) → context
```

## Description

Create independent SHA-256 state for one message. Submit chunks in order with `sha256-update` and obtain the digest with `sha256-finalize`. Use a fresh context for each new message.

## Examples

Finalize immediately to hash an empty message.

```lisp
(han.digest:sha256-finalize (han.digest:make-sha256-context))
;; => "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
```

Keep two messages in progress without mixing their bytes.

```lisp
(let ((a (han.digest:make-sha256-context))
      (b (han.digest:make-sha256-context)))
  (han.digest:sha256-update a (han.digest:hex-to-octets "616263"))
  (list (string= (han.digest:sha256-finalize a) (han.digest:sha256-string "abc"))
        (string= (han.digest:sha256-finalize b) (han.digest:sha256-string ""))))
;; => (T T)
```

[`sha256-update`](sha256-update.md) · [`sha256-finalize`](sha256-finalize.md) · [Source](../../../digest/sha256.lisp) · [Index](../README.md)
