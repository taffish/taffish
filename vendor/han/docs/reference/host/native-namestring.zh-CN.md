# `han.host:native-namestring`

[English](native-namestring.md)

*函数*

## 语法

```text
(han.host:native-namestring path) → string
```

## 说明

把结果作为一个文件名参数交给宿主操作。对 Unix 文件名字符串逐字符保留，包括反斜线与通配字符。对具体的物理 pathname，按宿主的原生规则取得字符串。相对路径仍是相对路径。此操作不添加 shell 引用，不展开通配符或解析链接。需要 Lisp 表示时使用 [`han.path:->namestring`](../path/to-namestring.zh-CN.md)。

空名、NUL、非 Unicode 标量字符、通配或逻辑 pathname 以及无法表示的 pathname 会触发 `file-error`。其他参数类型触发 `type-error`。如果实现会将字面字符解析成通配符，应保留原始文件名字符串。

`namestring` 或 `home-directory` 返回的字符串已经采用 CL 语法。对非空 CL 名称字符串 `s`，用 `(native-namestring (pathname s))` 转换。直接传入 `s` 时，CL 转义字符会被当成文件名的一部分。

## 示例

原样保留来自操作系统的文件名。

```lisp
(han.host:native-namestring "dir/a[1]\\*.txt")
;; => "dir/a[1]\\*.txt"
```

将相对 pathname 作为外部程序的单独参数。

```lisp
(list "cat" (han.host:native-namestring #p"jobs/input file"))
;; => ("cat" "jobs/input file")
```

打开文件之前拒绝通配 pathname。

```lisp
(han.host:native-namestring (make-pathname :name :wild :type "txt"))
;; signals file-error
```

[`han.host:append-utf8-line`](append-utf8-line.zh-CN.md) · [`han.host:atomic-replace-file`](atomic-replace-file.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
