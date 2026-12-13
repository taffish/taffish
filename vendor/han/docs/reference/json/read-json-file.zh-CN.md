# `han.json:read-json-file`

[English](read-json-file.md)

*函数*

## 语法

```text
(han.json:read-json-file path) → value
```

## 说明

读取并解析 UTF-8 JSON 文档，行为与返回值同 `parse-json-file`。顶层可以是任何 JSON 值，包括数组和标量。对象中解码后重复的键按 [`parse-json`](parse-json.zh-CN.md) 的规则取最后一个值。非法 UTF-8 字节由宿主流的解码器处理。成功解码后的 JSON 语法错误触发 `json-error`，打开不存在的文件会发出文件错误。如需拒绝重复键，请将解码后的原文交给 [`parse-json-unique-keys`](parse-json-unique-keys.zh-CN.md)。

文件参数遵循 Common Lisp 的 `open` 规则。字符串按 CL 名称字符串解析，可能包含转义或通配语法。请传入能准确指向目标文件的具体 pathname。 如果只有原生文件名，请先阅读[按字节处理的示例](../../user/host.zh-CN.md#文件名的两种表示)。

## 示例

从文件读取显式空值，并保留字段存在标志。

```lisp
(uiop:with-temporary-file (:stream out :pathname path :external-format :utf-8)
  (write-string "{\"timeout\":null}" out)
  :close-stream
  (multiple-value-list (han.json:get-json (han.json:read-json-file path) "timeout")))
;; => (:NULL T)
```

整个文件可以只包含一个 Unicode 字符串。

```lisp
(uiop:with-temporary-file (:stream out :pathname path :external-format :utf-8)
  (write-string "\"样本\"" out)
  :close-stream
  (han.json:read-json-file path))
;; => "样本"
```

[`parse-json-file`](parse-json-file.zh-CN.md) · [`get-json`](get-json.zh-CN.md) · [源码](../../../json/core.lisp#L397) · [索引](../README.zh-CN.md)
