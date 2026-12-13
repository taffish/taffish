# `han.zip:entry-name`

[English](entry-name.md)

*函数*

## 语法

```text
(han.zip:entry-name entry) → string
```

## 说明

返回归档中成员全名的副本，保留以 `/` 分隔的各段。未标明编码时采用 ASCII，标为 UTF-8 时严格解码。保留大小写和原有的 Unicode 序列。

## 示例

读取中央目录中第二项的完整名称。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:entry-name (second (han.zip:list-entries archive)))))
;; => "data/repeat.bin"
```

用目录给出的名称读取对应的空文件。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (let* ((entry (third (han.zip:list-entries archive)))
           (name (han.zip:entry-name entry)))
      (list name (length (han.zip:read-entry archive name))))))
;; => ("空.txt" 0)
```

[`find-entry`](find-entry.zh-CN.md) · [`list-entries`](list-entries.zh-CN.md) · [`read-entry`](read-entry.zh-CN.md) · [源码](../../../zip/directory.lisp) · [索引](../README.zh-CN.md)
