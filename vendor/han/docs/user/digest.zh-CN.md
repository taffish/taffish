# han.digest · 计算摘要与校验数据

[用户手册](README.zh-CN.md) · [English](digest.md) · [本包符号参考](../reference/README.zh-CN.md#digest)

要确认文件或消息是否与可信摘要相符，可以计算 SHA-256。要检查 ZIP 成员在传输或存储中是否损坏，可以对照 CRC-32/ISO-HDLC。CRC-32 适合检测意外损坏。若还需确认拿到的是预期版本，请通过可信渠道取得该版本的摘要。

## 确定哪些字节参与计算

字节向量的类型为 `(vector (unsigned-byte 8))`。要试用少量二进制数据，可以用 `hex-to-octets` 构造向量。字符串则严格按 UTF-8 编码。下面把一个汉字与对应的三个字节进行比较，并查看同一摘要的二进制和文本形式。

```lisp
(let* ((bytes (han.digest:hex-to-octets "e6b189"))
       (hash (han.digest:sha256-octets bytes :format :octets)))
  (list (length hash)
        (string= (han.digest:octets-to-hex hash)
                 (han.digest:sha256-string "汉"))))
;; => (32 T)
```

SHA-256 默认返回 64 个小写十六进制字符。传入 `:format :octets` 可得到新建的 32 字节向量。可用的输出格式为 `:hex` 和 `:octets`。CRC-32 返回 32 位无符号整数。ZIP 字段以小端序保存这个整数。[将校验值拆成四个字节](../reference/digest/crc32-finalize.zh-CN.md)

Han 保留换行形式和已有的字节序标记，不添加标记，也不进行 Unicode 规范化。无法映射到 Unicode 标量的字符会导致错误。若要检查实际收到的字节，请直接对原始数据计算，避免先前的文本解码改变内容。

## 校验整个文件或流中的剩余部分

`sha256-file` 和 `crc32-file` 接受 CL 路径指示符。原生文件名可能含 CL 转义字符时，可[先读取字节](host.zh-CN.md#文件名的两种表示)，再调用 `sha256-octets` 或 `crc32-octets`。

文件接口以二进制方式打开文件，分块读取，退出时自动关闭。空文件按零字节计算。文件不存在或无法打开时会报错。流接口从当前位置开始，读到末尾后保持流打开。下面这条记录的第一个字节是类型标识，跳过它即可只校验负载。

对流调用摘要函数时，Han 按流实际报告的元素类型检查位宽。实现把四位请求扩为八位无符号元素时可以使用。保留为四位的流会在读取前被拒绝。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "ff616263") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (read-byte in)
    (list (string= (han.digest:sha256-stream in)
                   (han.digest:sha256-string "abc"))
          (string= (han.digest:sha256-file path)
                   (han.digest:sha256-string "abc")))))
;; => (T NIL)
```

## 一次遍历同时计算两种校验值

每条消息的每种算法都使用独立上下文。按顺序送入各段数据。`start` 默认为零，包含该位置。`end` 默认为向量有效长度，不包含该位置。允许传入空区间。以下两块合在一起正好是 `abc`。

```lisp
(let ((sha (han.digest:make-sha256-context))
      (crc (han.digest:make-crc32-context)))
  (dolist (hex '("6162" "63"))
    (let ((chunk (han.digest:hex-to-octets hex)))
      (han.digest:sha256-update sha chunk)
      (han.digest:crc32-update crc chunk)))
  (list (han.digest:sha256-finalize sha)
        (han.digest:crc32-finalize crc)))
;; => ("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" #x352441C2)
```

首次成功结束计算后，上下文就会封存。可以再次取得结果，也可以切换 SHA-256 的返回格式。此后再次更新会报错，即使传入空区间也是如此。新建上下文后直接结束计算，会得到空消息的结果。SHA-256 的累计输入长度必须小于 2^61 字节。

## 公开接口

| 操作 | 约定 |
| --- | --- |
| [`sha256-file`](../reference/digest/sha256-file.zh-CN.md) · [`crc32-file`](../reference/digest/crc32-file.zh-CN.md) | 按原始字节读取整个文件。 |
| [`sha256-stream`](../reference/digest/sha256-stream.zh-CN.md) · [`crc32-stream`](../reference/digest/crc32-stream.zh-CN.md) | 从已打开的字节输入流的当前位置读取。 |
| [`sha256-octets`](../reference/digest/sha256-octets.zh-CN.md) · [`crc32-octets`](../reference/digest/crc32-octets.zh-CN.md) | 校验整个字节向量，或用 `:start` 和 `:end` 选取其中一段。 |
| [`sha256-string`](../reference/digest/sha256-string.zh-CN.md) | 对字符串的 UTF-8 字节计算摘要。 |
| [`make-sha256-context`](../reference/digest/make-sha256-context.zh-CN.md) · [`make-crc32-context`](../reference/digest/make-crc32-context.zh-CN.md) | 开始计算一条新消息。 |
| [`sha256-update`](../reference/digest/sha256-update.zh-CN.md) · [`crc32-update`](../reference/digest/crc32-update.zh-CN.md) | 送入一段字节，返回该上下文本身。 |
| [`sha256-finalize`](../reference/digest/sha256-finalize.zh-CN.md) · [`crc32-finalize`](../reference/digest/crc32-finalize.zh-CN.md) | 封存上下文并返回摘要或校验值。 |
| [`octets-to-hex`](../reference/digest/octets-to-hex.zh-CN.md) · [`hex-to-octets`](../reference/digest/hex-to-octets.zh-CN.md) | 将字节转成小写十六进制文本，或解析成对的 ASCII 十六进制数字。输入可混用大小写，不能有前缀、空白或奇数位。 |
| [`help`](../reference/digest/help.zh-CN.md) · [`version`](../reference/digest/version.zh-CN.md) | 返回内置帮助或版本字符串。流参数传 `nil` 时不打印。 |

[导出列表](../../digest/package.lisp) · [CRC 与格式转换](../../digest/core.lisp) · [SHA-256](../../digest/sha256.lisp) · [回归测试](../../digest/test.lisp)
