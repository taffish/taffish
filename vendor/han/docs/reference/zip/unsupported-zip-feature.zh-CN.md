# `han.zip:unsupported-zip-feature`

[English](unsupported-zip-feature.md)

*条件类型*

## 语法

```text
han.zip:unsupported-zip-feature  <:  han.zip:zip-error
```

## 说明

归档使用了当前读取器未支持的特性时发出此条件，例如 ZIP64、多卷、加密、数据描述符、STORE 和 DEFLATE 以外的压缩方法，以及未标注 UTF-8 的非 ASCII 名称。即使调用者只准备读取其他成员，打开归档也会失败。

## 示例

拒绝压缩方法为 99 的目录记录。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/unsupported.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:list-entries archive)))
;; signals han.zip:unsupported-zip-feature
```

报告检查结果时，区分未支持的特性和结构错误。

```lisp
(loop for file in '("zip/fixtures/unsupported.zip" "zip/fixtures/unsafe-name.zip")
      for path = (asdf:system-relative-pathname "han" file)
      collect (handler-case
                  (han.zip:with-open-archive (archive path)
                    (han.zip:verify-archive archive))
                (han.zip:unsupported-zip-feature () :unsupported)
                (han.zip:zip-format-error () :invalid)))
;; => (:UNSUPPORTED :INVALID)
```

[`open-archive`](open-archive.zh-CN.md) · [`zip-format-error`](zip-format-error.zh-CN.md) · [`zip-error`](zip-error.zh-CN.md) · [源码](../../../zip/package.lisp) · [索引](../README.zh-CN.md)
