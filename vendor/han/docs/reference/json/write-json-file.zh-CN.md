# `han.json:write-json-file`

[English](write-json-file.md)

*函数*

## 语法

```text
(han.json:write-json-file path value &key (indent 2)) → path
```

## 说明

创建缺少的父目录，并把值以 UTF-8 写入文件，目标已存在时会覆盖。返回调用方传入的 `path`。格式控制与 `write-json` 相同。序列化和文件错误会传出，失败时目标中可能已有部分内容。示例使用 UIOP 管理的临时路径。若对象含有非字符串键，会触发 `json-error`。

文件参数遵循 Common Lisp 的 `open` 规则。字符串按 CL 名称字符串解析，可能包含转义或通配语法。请传入能准确指向目标文件的具体 pathname。 如果只有原生文件名，请先阅读[按字节处理的示例](../../user/host.zh-CN.md#文件名的两种表示)。

## 示例

将数组写入临时目标文件，并重新读取。

```lisp
(uiop:with-temporary-file (:pathname path)
  (let ((result (han.json:write-json-file path (han.json:json-array 2 3) :indent nil)))
    (list (equal path result)
          (coerce (han.json:read-json-file path) 'list))))
;; => (T (2 3))
```

对同一临时路径再次写入时，先前的文档会被替换。

```lisp
(uiop:with-temporary-file (:pathname path)
  (han.json:write-json-file path (han.json:json-array 1 2 3))
  (han.json:write-json-file path :null :indent nil)
  (han.host:with-open-utf8-file (in path)
    (read-line in)))
;; => "null"
```

[`write-json`](write-json.zh-CN.md) · [`read-json-file`](read-json-file.zh-CN.md) · [源码](../../../json/core.lisp#L515) · [索引](../README.zh-CN.md)
