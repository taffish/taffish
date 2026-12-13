# `han.zip:zip-format-error`

[English](zip-format-error.md)

*条件类型*

## 语法

```text
han.zip:zip-format-error  <:  han.zip:zip-error
```

## 说明

归档结构或名称非法时发出此条件。缺失或不一致的文件头、不安全的路径、重复名称和相互重叠的成员区域都会在打开归档时被拒绝。

本地文件头与中央目录中的 DOS 日期和时间须一致。声明的最低解压版本不得低于 STORE 所需的 1.0 或 DEFLATE 所需的 2.0。

## 示例

拒绝包含上级目录分段的名称。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/unsafe-name.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:list-entries archive)))
;; signals han.zip:zip-format-error
```

零字节文件缺少目录结束记录。合法的空 ZIP 仍然含有该记录。

```lisp
(uiop:with-temporary-file (:pathname path)
  (handler-case
      (han.zip:with-open-archive (archive path)
        (han.zip:verify-archive archive))
    (han.zip:zip-format-error () :missing-record)))
;; => :MISSING-RECORD
```

[`open-archive`](open-archive.zh-CN.md) · [`zip-error`](zip-error.zh-CN.md) · [`unsupported-zip-feature`](unsupported-zip-feature.zh-CN.md) · [源码](../../../zip/package.lisp) · [索引](../README.zh-CN.md)
