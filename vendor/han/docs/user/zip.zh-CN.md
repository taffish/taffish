# han.zip · 按需读取和校验 ZIP 归档

[用户手册](README.zh-CN.md) · [English](zip.md) · [本包符号参考](../reference/README.zh-CN.md#zip)

打开一次本地 ZIP 文件即可查看目录并按需解码指定成员。若要检查整包完整性，可以逐一验证成员，无须将它们解压到磁盘。下面使用 [Han 源码中的小型示例文件](../../zip/fixtures/README.zh-CN.md)。先加载 `han` 再运行示例。在自己的程序里传入要读取的 ZIP 路径即可。

归档路径是 CL 路径指示符，字符串中可能含有 CL 转义或通配语法。处理原生文件名时，使用能保留文件身份的物理 pathname。无法准确表示时，先准备一份名称可表示的副本再打开。成员名是归档内的字符串，不按路径语法解析。

## 查看目录并读取一个成员

`with-open-archive` 打开可定位的二进制文件，无论正常返回还是异常退出都会关闭文件。Han 先将中央目录与本地文件头交叉核对，检查数据范围并按名称建立索引。列出元数据时无须解压成员。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (loop for entry in (han.zip:list-entries archive)
          collect (list (han.zip:entry-name entry)
                        (han.zip:entry-method entry)
                        (han.zip:entry-compressed-size entry)
                        (han.zip:entry-size entry)))))
;; => (("note.txt" 0 3 3) ("data/repeat.bin" 8 7 30) ("空.txt" 0 0 0))
```

各列依次为名称、压缩方法、压缩字节数和原始字节数。方法 0 原样保存数据，方法 8 使用 [raw DEFLATE](deflate.zh-CN.md)。按成员的完整名称读取。可选成员不存在时，`find-entry` 返回 `nil`。直接对缺失名称调用 `read-entry` 会触发 [`zip-entry-not-found`](../reference/zip/zip-entry-not-found.zh-CN.md)。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (list (han.zip:find-entry archive "Note.txt")
          (coerce (han.zip:read-entry archive "note.txt") 'list)
          (length (han.zip:read-entry archive "空.txt")))))
;; => (NIL (72 97 110) 0)
```

两个查询名称的首字母大小写不同。匹配成功的成员返回了三个字节。最后一个成员确实存在，只是长度为零。`read-entry` 在核对压缩数据边界、解码后长度和 CRC-32 后返回新建的字节向量。文本解码由调用者负责。归档关闭后，已取得的成员对象仍保留元数据。读取内容时须提供成员名和打开的归档句柄。

## 在校验 CRC 的同时计算 SHA-256

读取较大成员时，让 `map-entry-chunks` 逐块把数据交给[增量 SHA-256 上下文](digest.zh-CN.md)。Han 在同一次解码过程中计算成员 CRC。回调只在调用期间借用缓冲区，请仅读取从 `start` 开始、不含 `end` 的区间。需要长期保留的数据应先复制。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip"))
      (ctx (han.digest:make-sha256-context)))
  (han.zip:with-open-archive (archive path)
    (let ((size (han.zip:map-entry-chunks
                 (lambda (buffer start end)
                   (han.digest:sha256-update ctx buffer :start start :end end))
                 archive "data/repeat.bin")))
      (list size (han.digest:sha256-finalize ctx)))))
;; => (30 "ebae678bcd141cc9b9d532b264f854096b645af41490c787218299e1bbc6510e")
```

回调须为函数指示符，可以传入函数对象或指向函数的符号。Han 在读取成员数据前先将它解析为函数，空成员也会执行这项检查。空成员返回零字节，不调用回调。

回调中请勿修改缓冲区，也不要在同一句柄上再次读取或关闭归档。即使数据已经送达回调，最后的 CRC 或长度检查仍可能失败。请等到函数正常返回后再正式使用结果，失败时丢弃部分结果。并发独立读取时请分别打开句柄。

## 验证整个归档

`verify-archive` 会检查每个成员，包括尚未单独读取的成员。它依次返回成员数和解码后的总字节数。此操作会读取所有成员内容，如果应用刚刚已经逐一读取并校验过，就无须再做一遍。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path :max-entries 3 :max-total-size 33)
    (han.zip:verify-archive archive)))
;; => values (3 33)
```

整包检查通过说明内部数据相互吻合。若要确认拿到的是预期文件，请另将[原始文件的 SHA-256](../reference/digest/sha256-file.zh-CN.md) 与可信来源的外部摘要比较。按路径计算摘要和打开归档是两次独立操作。整个校验期间，应确保文件内容和路径指向都不变。

## 在打开文件前设定限额

两个打开接口接受相同的非负整数限额，允许恰好达到上限。读取器在交付内容前先检查声明值，解码时再按声明大小约束实际输出。重复读取同一成员不会增加归档的总量。限额按字节数和成员数计算，实际内存占用还取决于目录索引、缓冲区和调用方保留的结果。

| 选项 | 默认值 | 限制对象 |
| --- | ---: | --- |
| `:max-archive-size` | 536,870,912 | 整个文件的字节数，包括文件头和目录 |
| `:max-directory-size` | 16,777,216 | 中央目录的字节数 |
| `:max-entries` | 32,768 | 成员个数 |
| `:max-entry-size` | 134,217,728 | 单个成员解码后的字节数 |
| `:max-total-size` | 2,147,483,648 | 所有成员解码后的字节数之和 |

条件读取器会指出超限选项、检查值和设置的上限。示例中有一个成员的解码大小为 30 字节，设置 29 字节上限后，归档在打开时就会被拒绝。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-entry-size 29)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e)
      (list (han.zip:zip-limit-kind e)
            (han.zip:zip-limit-value e)
            (han.zip:zip-limit-maximum e)))))
;; => (:MAX-ENTRY-SIZE 30 29)
```

## 可读格式与错误处理

使用仅含普通文件的经典单盘 ZIP，压缩方法限 STORE 和 DEFLATE。读取器拒绝 ZIP64、分卷、加密、数据描述符（标志位 3）、解压所需版本高于 2.0 的记录和不支持的扩展字段。目录、链接和特殊文件成员也会被拒绝。此包不提供写入、修改或解压到文件系统的操作。

未设 UTF-8 标志（第 11 位）时，名称只允许 ASCII。设置后严格按 UTF-8 解码。名称区分大小写，不做 Unicode 规范化。请使用正斜杠分隔的相对路径。重复名称、NUL、绝对路径、盘符前缀、反斜杠、空分段、`.` 和 `..` 都会被拒绝。文件头不一致、偏移量越界或成员范围重叠也会报错。

本地文件头与中央目录中的 DOS 日期和时间须一致。两处不一致，或声明的最低解压版本低于 STORE 所需的 1.0 或 DEFLATE 所需的 2.0 时，触发 `zip-format-error`。读取器拒绝目录、卷标、设备和 Windows 重解析点标记。无论创建系统字段为何值，外部属性最高四位明确表示非普通 Unix 文件类型时也会被拒绝。允许未指定类型或只有权限的属性。

如果应用有更严格的要求，可以检查整包注释的字节数和每个成员的外部属性原值。下面要求整包无注释，而且每个成员的 Unix 模式都必须明确标为普通文件。Han 不解码注释内容。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (and (zerop (han.zip:archive-comment-length archive))
         (every (lambda (entry)
                  (= 8 (ldb (byte 4 28)
                            (han.zip:entry-external-attributes entry))))
                (han.zip:list-entries archive)))))
;; => T
```

请先捕获具体的条件类型，再处理共同的父类型 `zip-error`。普通文件访问错误仍可能单独向外传递。下面区分内容损坏与超出应用设定的限额。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/bad-crc.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-entry-size 1024)
        (han.zip:verify-archive archive))
    (han.zip:zip-integrity-error () :damaged)
    (han.zip:zip-limit-error () :over-budget)
    (han.zip:zip-error () :other-zip-error)))
;; => :DAMAGED
```

## 公开接口

| 操作 | 约定 |
| --- | --- |
| [`with-open-archive`](../reference/zip/with-open-archive.zh-CN.md) · [`open-archive`](../reference/zip/open-archive.zh-CN.md) · [`close-archive`](../reference/zip/close-archive.zh-CN.md) | 管理归档句柄。宏保留正文的全部返回值。可重复显式关闭。 |
| [`list-entries`](../reference/zip/list-entries.zh-CN.md) · [`find-entry`](../reference/zip/find-entry.zh-CN.md) | 按目录顺序列举成员，或按精确名称查找。 |
| [`archive-comment-length`](../reference/zip/archive-comment-length.zh-CN.md) · [`entry-external-attributes`](../reference/zip/entry-external-attributes.zh-CN.md) | 从打开的句柄取得整包注释字节数，从成员对象取得 32 位外部属性原值。 |
| [`entry-name`](../reference/zip/entry-name.zh-CN.md) · [`entry-method`](../reference/zip/entry-method.zh-CN.md) · [`entry-crc32`](../reference/zip/entry-crc32.zh-CN.md) | 取得名称副本、方法编号或记录的 CRC。 |
| [`entry-size`](../reference/zip/entry-size.zh-CN.md) · [`entry-compressed-size`](../reference/zip/entry-compressed-size.zh-CN.md) | 查看原始和压缩后的字节数。 |
| [`read-entry`](../reference/zip/read-entry.zh-CN.md) · [`map-entry-chunks`](../reference/zip/map-entry-chunks.zh-CN.md) | 以向量或回调方式读取并校验一个成员。 |
| [`verify-archive`](../reference/zip/verify-archive.zh-CN.md) | 校验所有成员并返回成员数和总字节数。 |
| [`zip-format-error`](../reference/zip/zip-format-error.zh-CN.md) · [`zip-integrity-error`](../reference/zip/zip-integrity-error.zh-CN.md) | 区分结构错误与成员内容校验失败。 |
| [`unsupported-zip-feature`](../reference/zip/unsupported-zip-feature.zh-CN.md) · [`zip-limit-error`](../reference/zip/zip-limit-error.zh-CN.md) | 区分不支持的格式特性与超出资源限制。 |
| [`zip-entry-not-found`](../reference/zip/zip-entry-not-found.zh-CN.md) | 处理打开的归档中缺失的必需成员。 |
| [`zip-state-error`](../reference/zip/zip-state-error.zh-CN.md) · [`zip-state-error-reason`](../reference/zip/zip-state-error-reason.zh-CN.md) | 区分已关闭的归档（`:closed`）和正在读取的归档（`:busy`）。 |
| [`zip-limit-kind`](../reference/zip/zip-limit-kind.zh-CN.md) · [`zip-limit-value`](../reference/zip/zip-limit-value.zh-CN.md) · [`zip-limit-maximum`](../reference/zip/zip-limit-maximum.zh-CN.md) | 读取触发限制的选项、检查时的成员数或字节数，以及相应上限。 |
| [`zip-error`](../reference/zip/zip-error.zh-CN.md) | 处理 ZIP 读取错误，包括成员缺失和关闭后再次读取。 |
| [`help`](../reference/zip/help.zh-CN.md) · [`version`](../reference/zip/version.zh-CN.md) | 返回内置帮助或版本字符串。流参数传 `nil` 时不打印。 |

[导出列表](../../zip/package.lisp) · [目录校验](../../zip/directory.lisp) · [读取器](../../zip/reader.lisp) · [回归测试](../../zip/test.lisp)
