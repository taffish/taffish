# `han.host:standard-output-terminal-p`

[简体中文](standard-output-terminal-p.zh-CN.md)

*Function*

## Syntax

```text
(han.host:standard-output-terminal-p) → boolean
```

## Description

Return `t` if the operating system reports that descriptor 1 is a terminal. Pipes, redirections to ordinary files, closed descriptors and unsuccessful terminal queries yield `nil`. The call does not read or write any data. Rebinding `*standard-output*` leaves this process-level query unchanged. Test input and output separately when deciding whether to prompt.

## Examples

The result is a boolean in a terminal and in a pipeline.

```lisp
(typep (han.host:standard-output-terminal-p) 'boolean)
;; => T
```

Redirect only the Lisp output stream.

```lisp
(let ((before (han.host:standard-output-terminal-p)))
  (let ((*standard-output* (make-broadcast-stream)))
    (eq before (han.host:standard-output-terminal-p))))
;; => T
```

[`han.host:standard-input-terminal-p`](standard-input-terminal-p.md) · [`han.host:standard-error-terminal-p`](standard-error-terminal-p.md) · [Source](../../../host/files-native.lisp) · [Index](../README.md)
