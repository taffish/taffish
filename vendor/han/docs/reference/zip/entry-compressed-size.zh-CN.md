# `han.zip:entry-compressed-size`

[English](entry-compressed-size.md)

*函数*

## 语法

```text
(han.zip:entry-compressed-size entry) → byte-count
```

## 说明

返回压缩数据本身的字节数，不计入文件头和目录记录。STORE 成员的此值等于 `entry-size`，DEFLATE 成员则计入完整的原始压缩流。

## 示例

比较压缩数据和解码结果的长度。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (let ((entry (han.zip:find-entry archive "data/repeat.bin")))
      (list (han.zip:entry-compressed-size entry)
            (han.zip:entry-size entry)))))
;; => (7 30)
```

汇总所有成员的数据长度，排除中央目录和文件头。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (loop for entry in (han.zip:list-entries archive)
          sum (han.zip:entry-compressed-size entry))))
;; => 10
```

[`entry-size`](entry-size.zh-CN.md) · [`entry-method`](entry-method.zh-CN.md) · [`list-entries`](list-entries.zh-CN.md) · [源码](../../../zip/directory.lisp) · [索引](../README.zh-CN.md)
