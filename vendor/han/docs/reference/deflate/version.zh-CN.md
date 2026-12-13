# `han.deflate:version`

[English](version.md)

*函数*

## 语法

```text
(han.deflate:version &optional (stream *standard-output*)) → version-string
```

## 说明

返回包版本字符串。默认在标准输出打印一行包名和版本。传入 `nil` 时只返回版本字符串。

## 示例

检查此包与宿主层报告的版本是否一致。

```lisp
(string= (han.deflate:version nil) (han.host:version nil))
;; => T
```

捕获带有包名的版本行，供诊断报告使用。

```lisp
(let ((banner (with-output-to-string (out)
                (han.deflate:version out))))
  (string= banner (format nil "han.deflate v~A~%" (han.deflate:version nil))))
;; => T
```

[`help`](help.zh-CN.md) · [源码](../../../deflate/package.lisp) · [索引](../README.zh-CN.md)
