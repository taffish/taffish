# `han.zip:map-entry-chunks`

[English](map-entry-chunks.md)

*函数*

## 语法

```text
(han.zip:map-entry-chunks function archive name) → byte-count
```

## 说明

按顺序读取指定成员。回调每次收到一个临时字节向量、起点和不包含在范围内的终点。请在回调内处理该区间或复制所需数据，不要修改或保留缓冲区。返回值为解码后的总字节数。

回调须为函数指示符，可以传入函数对象或指向函数的符号。Han 在读取成员数据前先将它解析为函数，空成员也会执行这项检查。空成员返回零字节，不调用回调。

回调执行后，最终的长度或 CRC 校验仍可能失败。请在函数正常返回后再提交结果。在回调中使用同一句柄再次读取或关闭归档会触发 [`zip-state-error`](zip-state-error.zh-CN.md)。找不到成员会触发 [`zip-entry-not-found`](zip-entry-not-found.zh-CN.md)，数据损坏会触发 `zip-integrity-error`。

Han 忽略回调的返回值，回调发出的错误会原样传递。若在归档仍打开时捕获该错误，可以复用同一句柄读取其他成员。

## 示例

逐块计算摘要，等成员通过校验后再结束计算。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (let ((ctx (han.digest:make-sha256-context)))
      (han.zip:map-entry-chunks
       (lambda (buffer start end)
         (han.digest:sha256-update ctx buffer :start start :end end))
       archive "note.txt")
      (string= (han.digest:sha256-finalize ctx) (han.digest:sha256-string "Han")))))
;; => T
```

统计指定字节在各块中出现的总次数。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (let* ((hits 0)
           (size (han.zip:map-entry-chunks
                  (lambda (buffer start end)
                    (incf hits (count 97 buffer :start start :end end)))
                  archive "data/repeat.bin")))
      (list size hits))))
;; => (30 10)
```

读取空成员时没有需要交给回调的数据块。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip"))
      (calls 0))
  (han.zip:with-open-archive (archive path)
    (let ((size (han.zip:map-entry-chunks
                 (lambda (buffer start end)
                   (declare (ignore buffer start end))
                   (incf calls))
                 archive "空.txt")))
      (list size calls))))
;; => (0 0)
```

[`read-entry`](read-entry.zh-CN.md) · [`verify-archive`](verify-archive.zh-CN.md) · [`han.digest:sha256-update`](../digest/sha256-update.zh-CN.md) · [源码](../../../zip/reader.lisp) · [索引](../README.zh-CN.md)
