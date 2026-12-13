# `han.json:parse-json-unique-keys`

[English](parse-json-unique-keys.md)

*函数*

## 语法

```text
(han.json:parse-json-unique-keys string) → value
```

## 说明

解析一个完整的 JSON 值，语法和结果表示沿用 `parse-json`。同一对象中首次出现重复键时触发 `json-error`，即使前一个值是 `false` 或 `null` 也会报错。诊断指出解码后的键名及重复键起始双引号在输入中的字符位置，从 0 计数。比较时解码转义，区分大小写，保留原有 Unicode 序列。不同对象可使用相同的键。

## 示例

两个独立对象可复用同一字段名。

```lisp
(let ((rows (han.json:parse-json-unique-keys "[{\"n\":1},{\"n\":2}]")))
  (loop for row across rows collect (han.json:get-json row "n")))
;; => (1 2)
```

同一对象中两种写法解码成相同的键。

```lisp
(han.json:parse-json-unique-keys "{\"k\":false,\"\\u006b\":2}")
;; signals han.json:json-error
```

嵌套对象中大小写不同的键各自保留。

```lisp
(let ((doc (han.json:parse-json-unique-keys "{\"row\":{\"x\":1,\"X\":2}}")))
  (let ((row (han.json:get-json doc "row")))
    (list (han.json:get-json row "x") (han.json:get-json row "X"))))
;; => (1 2)
```

[`parse-json`](parse-json.zh-CN.md) · [`json-error`](json-error.zh-CN.md) · [`get-json`](get-json.zh-CN.md) · [源码](../../../json/core.lisp#L382) · [索引](../README.zh-CN.md)
