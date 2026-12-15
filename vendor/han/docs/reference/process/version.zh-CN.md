# `han.process:version`

[English](version.md)

*函数*

## 语法

```text
(han.process:version &optional (stream *standard-output*)) → string
```

## 说明

返回库版本字符串。STREAM 非 `nil` 时同时输出包名和版本。

[进程监管](../../user/process.zh-CN.md)

## 示例

只读取版本。

```lisp
(han.process:version nil)
;; => "0.5.1"
```

检查打印的包名。

```lisp
(search "han.process" (with-output-to-string (s) (han.process:version s)))
;; => 0
```
