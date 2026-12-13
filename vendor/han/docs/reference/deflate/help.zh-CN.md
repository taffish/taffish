# `han.deflate:help`

[English](help.md)

*函数*

## 语法

```text
(han.deflate:help &optional (stream *standard-output*)) → text
```

## 说明

返回raw DEFLATE 解码的内置帮助文本。默认同时写到标准输出。传入 `nil` 可只取字符串，也可以指定字符输出流。

## 示例

在帮助文本中查找指定操作，不向终端打印。

```lisp
(let ((text (han.deflate:help nil)))
  (not (null (search "inflate-octets" text :test #'char-equal))))
;; => T
```

捕获输出，检查它与返回的文本是否相同。

```lisp
(let* ((out (make-string-output-stream))
       (text (han.deflate:help out)))
  (string= text (get-output-stream-string out)))
;; => T
```

[`version`](version.zh-CN.md) · [`inflate-octets`](inflate-octets.zh-CN.md) · [源码](../../../deflate/package.lisp) · [索引](../README.zh-CN.md)
