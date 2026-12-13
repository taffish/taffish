# `han.digest:sha256-stream`

[English](sha256-stream.md)

*函数*

## 语法

```text
(han.digest:sha256-stream stream &key (format :hex)) → digest
```

## 说明

从 `(unsigned-byte 8)` 输入流的当前位置开始分块读取，直到流末尾。以流实际报告的元素类型为准。字符流和保留较窄位宽的流会在读取前报错。成功后流保持打开，由调用者关闭。默认的 `:format :hex` 返回 64 个小写十六进制字符。使用 `:format :octets` 得到新建的 32 字节向量。如果输出格式无效，会在读取流之前触发 `type-error`。

## 示例

先读掉头部，只对剩余数据计算摘要。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "ff616263") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (read-byte in)
    (han.digest:sha256-stream in)))
;; => "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
```

流到达末尾后再次计算，得到空输入的摘要。调用者仍然持有打开的流。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "00ff") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (han.digest:sha256-stream in :format :octets)
    (list (open-stream-p in) (han.digest:sha256-stream in))))
;; => (T "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
```

[`sha256-file`](sha256-file.zh-CN.md) · [`sha256-update`](sha256-update.zh-CN.md) · [`sha256-finalize`](sha256-finalize.zh-CN.md) · [源码](../../../digest/sha256.lisp) · [索引](../README.zh-CN.md)
