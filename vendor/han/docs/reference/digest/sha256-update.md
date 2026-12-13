# `han.digest:sha256-update`

[简体中文](sha256-update.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:sha256-update context bytes &key (start 0) end) → context
```

## Description

Append the selected bytes to an open SHA-256 context and return that same context. The input must be a `(vector (unsigned-byte 8))`. The range includes `start` and excludes `end`, which defaults to the active length of the vector. An invalid range signals an error. An empty range leaves the state unchanged. The accumulated message must stay below 2^61 bytes. Updating a finalized context signals an error even for an empty range.

## Examples

Hash two adjacent ranges in order.

```lisp
(let ((ctx (han.digest:make-sha256-context))
      (bytes (han.digest:hex-to-octets "616263")))
  (han.digest:sha256-update ctx bytes :end 1)
  (han.digest:sha256-update ctx bytes :start 1)
  (han.digest:sha256-finalize ctx))
;; => "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
```

Pass the updated context directly to the finalizer after skipping a prefix.

```lisp
(let ((chunk (han.digest:hex-to-octets "ff00ff")))
  (han.digest:sha256-finalize
   (han.digest:sha256-update (han.digest:make-sha256-context) chunk :start 1)))
;; => "06eb7d6a69ee19e5fbdf749018d3d2abfa04bcbd1365db312eb86dc7169389b8"
```

Even an empty update fails once the result is sealed.

```lisp
(let ((ctx (han.digest:make-sha256-context)))
  (han.digest:sha256-finalize ctx)
  (han.digest:sha256-update ctx (han.digest:hex-to-octets "")))
;; signals simple-error
```

[`make-sha256-context`](make-sha256-context.md) · [`sha256-finalize`](sha256-finalize.md) · [`sha256-octets`](sha256-octets.md) · [Source](../../../digest/sha256.lisp) · [Index](../README.md)
