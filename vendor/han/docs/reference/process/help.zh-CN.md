# `han.process:help`

[English](help.md)

*函数*

## 语法

```text
(han.process:help &optional (stream *standard-output*)) → string
```

## 说明

返回简短用法。STREAM 非 `nil` 时同时写入该流。

[进程监管](../../user/process.zh-CN.md)

## 示例

读取帮助。

```lisp
(stringp (han.process:help nil))
;; => t
```

通过流捕获帮助。

```lisp
(equal (han.process:help nil) (with-output-to-string (s) (han.process:help s)))
;; => t
```
