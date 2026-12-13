# `han.zip:with-open-archive`

[English](with-open-archive.md)

*宏*

## 语法

```text
(han.zip:with-open-archive (archive path &rest options) &body body) → values of the body
```

## 说明

用 `open-archive` 接受的关键字参数打开 `path`，在正文中将句柄绑定到 `archive`。正常返回或非局部退出时都会关闭文件。正常返回会保留最后一个表达式的全部返回值。示例使用 Han 源码中的文件。使用 [`zip-limit-kind`](zip-limit-kind.zh-CN.md) 可判断超出的是哪一项限额。

归档路径是 CL 路径指示符，字符串中可能含有 CL 转义或通配语法。处理原生文件名时，使用能保留文件身份的物理 pathname。无法准确表示时，先准备一份名称可表示的副本再打开。成员名是归档内的字符串，不按路径语法解析。

## 示例

验证全部成员，保留成员数和总字节数两个返回值。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:verify-archive archive)))
;; => values (3 33)
```

打开文件时指定单个成员的上限，恰好达到上限的成员仍可读取。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path :max-entry-size 30)
    (length (han.zip:read-entry archive "data/repeat.bin"))))
;; => 30
```

[`open-archive`](open-archive.zh-CN.md) · [`close-archive`](close-archive.zh-CN.md) · [`verify-archive`](verify-archive.zh-CN.md) · [源码](../../../zip/reader.lisp) · [索引](../README.zh-CN.md)
