# `han.json:parse-json-unique-keys`

[简体中文](parse-json-unique-keys.zh-CN.md)

*Function*

## Syntax

```text
(han.json:parse-json-unique-keys string) → value
```

## Description

Parse one complete JSON value with the same representations and syntax as `parse-json`. Inside each object the first repeated key signals `json-error`, even when its earlier value was `false` or `null`. The diagnostic identifies the decoded key and the zero-based character position of its repeated opening quote in the input. String comparison is case-sensitive and uses decoded escapes without Unicode normalization. The same key may occur in separate objects.

## Examples

Read two independent records that reuse a field name.

```lisp
(let ((rows (han.json:parse-json-unique-keys "[{\"n\":1},{\"n\":2}]")))
  (loop for row across rows collect (han.json:get-json row "n")))
;; => (1 2)
```

Reject two spellings of the same decoded key.

```lisp
(han.json:parse-json-unique-keys "{\"k\":false,\"\\u006b\":2}")
;; signals han.json:json-error
```

Keep uppercase and lowercase keys distinct in a nested object.

```lisp
(let ((doc (han.json:parse-json-unique-keys "{\"row\":{\"x\":1,\"X\":2}}")))
  (let ((row (han.json:get-json doc "row")))
    (list (han.json:get-json row "x") (han.json:get-json row "X"))))
;; => (1 2)
```

[`parse-json`](parse-json.md) · [`json-error`](json-error.md) · [`get-json`](get-json.md) · [Source](../../../json/core.lisp#L382) · [Index](../README.md)
