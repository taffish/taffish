# `han.zip:zip-error`

[English](zip-error.md)

*条件类型*

## 语法

```text
han.zip:zip-error  <:  simple-error
```

## 说明

此条件涵盖 ZIP 读取器的错误，包括成员不存在和尝试读取已经关闭的归档。子类型分别表示结构异常、未支持的特性、内容校验失败和资源超限。底层文件访问错误仍可能单独向调用者传递。需要区分错误时，先捕获 [`zip-entry-not-found`](zip-entry-not-found.zh-CN.md) 或 [`zip-state-error`](zip-state-error.zh-CN.md)，再处理共同父类型。

## 示例

读取不存在的成员会报错。查询可选成员时可以使用 `find-entry`。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:read-entry archive "missing.txt")))
;; signals han.zip:zip-error
```

统一处理 ZIP 读取错误，让文件访问错误继续向外传递。

```lisp
(handler-case
    (let ((path (asdf:system-relative-pathname "han" "zip/fixtures/bad-crc.zip")))
      (han.zip:with-open-archive (archive path)
        (han.zip:verify-archive archive)))
  (han.zip:zip-error () :invalid-archive))
;; => :INVALID-ARCHIVE
```

[`zip-format-error`](zip-format-error.zh-CN.md) · [`zip-integrity-error`](zip-integrity-error.zh-CN.md) · [`unsupported-zip-feature`](unsupported-zip-feature.zh-CN.md) · [`zip-limit-error`](zip-limit-error.zh-CN.md) · [源码](../../../zip/package.lisp) · [索引](../README.zh-CN.md)
