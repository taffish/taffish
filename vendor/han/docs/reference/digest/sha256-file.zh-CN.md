# `han.digest:sha256-file`

[English](sha256-file.md)

*函数*

## 语法

```text
(han.digest:sha256-file path &key (format :hex)) → digest
```

## 说明

以二进制方式打开 `path`，分块计算整个文件的摘要，退出时关闭文件。BOM 和换行等字节都计入摘要。文件访问错误向调用者传递。默认的 `:format :hex` 返回 64 个小写十六进制字符。使用 `:format :octets` 得到新建的 32 字节向量。其他输出格式会触发 `type-error`。

文件参数遵循 Common Lisp 的 `open` 规则。字符串按 CL 名称字符串解析，可能包含转义或通配语法。请传入能准确指向目标文件的具体 pathname。 对于 Unix 字面文件名，可用 [read-regular-file-octets](../host/read-regular-file-octets.zh-CN.md) 限量读取，再将结果交给 [sha256-octets](sha256-octets.zh-CN.md)。

## 示例

对含有零字节和 FF 字节的文件计算摘要。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "00ff") out)
  :close-stream
  (han.digest:sha256-file path))
;; => "06eb7d6a69ee19e5fbdf749018d3d2abfa04bcbd1365db312eb86dc7169389b8"
```

比较文件的二进制摘要与原文的摘要。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "616263") out)
  :close-stream
  (equalp (han.digest:sha256-file path :format :octets)
          (han.digest:sha256-string "abc" :format :octets)))
;; => T
```

[`sha256-stream`](sha256-stream.zh-CN.md) · [`sha256-octets`](sha256-octets.zh-CN.md) · [`crc32-file`](crc32-file.zh-CN.md) · [源码](../../../digest/sha256.lisp) · [索引](../README.zh-CN.md)
