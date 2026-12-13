# `han.zip:open-archive`

[English](open-archive.md)

*函数*

## 语法

```text
(han.zip:open-archive path &key (max-archive-size 536870912)
                           (max-directory-size 16777216) (max-entries 32768)
                           (max-entry-size 134217728) (max-total-size 2147483648)) → archive
```

## 说明

以只读方式打开可定位的 ZIP 文件，保留校验后的目录和文件句柄。打开时检查中央目录、本地文件头、成员名和字节范围。成员内容在读取时校验。所有退出路径都要调用 `close-archive`，也可以使用 `with-open-archive` 自动关闭。

默认上限分别为整个文件 512 MiB、中央目录 16 MiB、成员 32,768 个、单个成员解码后 128 MiB、全部成员解码后合计 2 GiB。各上限必须为非负整数。限额参数无效时，在打开文件前触发 `type-error`。允许归档恰好达到上限，超出时触发 `zip-limit-error`。使用 [`zip-limit-kind`](zip-limit-kind.zh-CN.md) 可判断超出的是哪一项限额。

首版支持经典单盘 ZIP 中的普通文件，压缩方法可为 STORE 或 DEFLATE。加密、数据描述符、ZIP64 或声明的最低解压版本高于 2.0 时，触发 `unsupported-zip-feature`。名称须为安全的相对路径，使用 ASCII 或带标志的 UTF-8 编码。参见[示例文件说明](../../../zip/fixtures/README.zh-CN.md)。

读取器会核对两个文件头中的 DOS 日期与时间。两处不一致，或声明的最低解压版本低于 STORE 所需的 1.0 或 DEFLATE 所需的 2.0 时，触发 `zip-format-error`。无论创建系统字段为何值，读取器都拒绝目录、卷标、设备和重解析点标记，以及明确指向非普通文件的 Unix 类型位。允许未指定类型或只记录权限的属性。

归档路径是 CL 路径指示符，字符串中可能含有 CL 转义或通配语法。处理原生文件名时，使用能保留文件身份的物理 pathname。无法准确表示时，先准备一份名称可表示的副本再打开。成员名是归档内的字符串，不按路径语法解析。

## 示例

复用一个句柄查询多次，即使查询出错也能关闭文件。

```lisp
(let* ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip"))
       (archive (han.zip:open-archive path)))
  (unwind-protect
       (list (han.zip:entry-size (han.zip:find-entry archive "note.txt"))
             (han.zip:entry-size (han.zip:find-entry archive "data/repeat.bin")))
    (han.zip:close-archive archive)))
;; => (3 30)
```

将成员数量上限设为两个，在读取内容之前拒绝含三个成员的样本。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (let ((archive (han.zip:open-archive path :max-entries 2)))
    (han.zip:close-archive archive)))
;; signals han.zip:zip-limit-error
```

[`with-open-archive`](with-open-archive.zh-CN.md) · [`close-archive`](close-archive.zh-CN.md) · [`list-entries`](list-entries.zh-CN.md) · [`verify-archive`](verify-archive.zh-CN.md) · [`zip-error`](zip-error.zh-CN.md) · [源码](../../../zip/reader.lisp) · [索引](../README.zh-CN.md)
