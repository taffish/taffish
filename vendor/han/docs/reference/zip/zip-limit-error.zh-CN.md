# `han.zip:zip-limit-error`

[English](zip-limit-error.md)

*条件类型*

## 语法

```text
han.zip:zip-limit-error  <:  han.zip:zip-error
```

## 说明

文件大小、中央目录字节数、成员数、单个成员解码后的大小或全部成员解码后的总量超出配置上限时发出此条件。打开归档时先核对声明值，再允许读取内容。重复读取同一个成员不增加归档的声明总量。可用 [`zip-limit-kind`](zip-limit-kind.zh-CN.md)、[`zip-limit-value`](zip-limit-value.zh-CN.md) 和 [`zip-limit-maximum`](zip-limit-maximum.zh-CN.md) 取得选项名、检查值和设置的上限。

## 示例

最大的成员解码后有 30 个字节，超过 29 字节的上限。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path :max-entry-size 29)
    (han.zip:list-entries archive)))
;; signals han.zip:zip-limit-error
```

每个成员都符合单项上限，但总量 33 字节超过了总上限。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path :max-entry-size 30 :max-total-size 32)
    (han.zip:verify-archive archive)))
;; signals han.zip:zip-limit-error
```

[`open-archive`](open-archive.zh-CN.md) · [`with-open-archive`](with-open-archive.zh-CN.md) · [`zip-error`](zip-error.zh-CN.md) · [源码](../../../zip/package.lisp) · [索引](../README.zh-CN.md)
