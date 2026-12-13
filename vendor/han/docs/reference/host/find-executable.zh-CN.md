# `han.host:find-executable`

[English](find-executable.md)

*函数*

## 语法

```text
(han.host:find-executable program) → matching namestring(s) or nil
```

## 说明

接受非空字符串。如果字符串含有斜杠或反斜杠，先按给定路径查找，命中即返回该文件的名称字符串。直接查找失败或名称无分隔符时，按顺序搜索以冒号分隔的 `PATH`，空目录项表示当前目录。然后依次搜索 `/usr/local/bin`、`/usr/bin`、`/bin`、`/usr/sbin`、`/sbin`、`/opt/homebrew/bin` 和 `/opt/local/bin`。不同的文件名称字符串按命中顺序作为多个值返回。输入无效或没有匹配时返回 `nil`。查找只检查文件存在性，能否执行在实际启动时确定。

匹配到的文件以[原生文件名](native-namestring.zh-CN.md)返回，可直接传给操作系统。按 Unix 文件名搜索时请传入原始字符串。

相对文件名、`PATH` 中的相对目录和空目录项都依据 `*default-pathname-defaults*` 解析。重新绑定该变量不会切换操作系统的工作目录。启动时使用查找结果，需要时另行指定子进程工作目录。

## 示例

收集系统 shell 的全部匹配项。列表首项等于普通单值调用取得的路径。

```lisp
(let ((paths (multiple-value-list (han.host:find-executable "sh"))))
  (and (every #'stringp paths)
       (equal paths (remove-duplicates paths :test #'string=))
       (equal (first paths) (han.host:find-executable "sh"))))
;; => T
```

直接查找一个临时普通文件，此调用只返回一个值。

```lisp
(uiop:with-temporary-file (:pathname file)
  (equal (multiple-value-list (han.host:find-executable (han.host:native-namestring file)))
         (list (han.host:native-namestring (truename file)))))
;; => T
```

空程序名不会命中。

```lisp
(han.host:find-executable "")
;; => values (NIL)
```

[`han.os:find-executable`](../os/find-executable.zh-CN.md) · [`han.host:shell-command-argv`](shell-command-argv.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
