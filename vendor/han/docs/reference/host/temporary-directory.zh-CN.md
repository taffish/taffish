# `han.host:temporary-directory`

[English](temporary-directory.md)

*函数*

## 语法

```text
(han.host:temporary-directory) → directory pathname
```

## 说明

依次选择 `TMPDIR`、`TEMP`、`TMP` 中第一个非空值作为 Unix 字面目录名，全部缺失或为空时使用 `/tmp/`。输入末尾有无斜杠都返回目录 pathname。此函数不会创建目录、检查可用性或预留唯一名称。

如果选定的目录被解析为通配或逻辑 pathname，Han 会发出 `file-error`。ECL 26.5.5 会把目录名中的 `\`、`*` 和 `?` 视为通配字符。

## 示例

确认临时目录以目录 pathname 表示。

```lisp
(han.path:directory-pathname-p (han.host:temporary-directory))
;; => T
```

在 Han 选定的临时目录下预留临时文件，操作完成后自动清理。

```lisp
(uiop:with-temporary-file (:directory (han.host:temporary-directory) :pathname scratch)
  (let ((parent (han.path:parent-directory-pathname scratch)))
    (string= (namestring (truename parent))
             (namestring (truename (han.host:temporary-directory))))))
;; => T
```

在子进程中移除三个临时目录变量，核对 Han 使用的回退路径。

```lisp
(nth-value 2
  (han.host:run-program-sync
   (list "/usr/bin/env" "-u" "TMPDIR" "-u" "TEMP" "-u" "TMP" #+(or ecl ccl) (first (han.host:argv t)) #-(or ecl ccl) (han.host:find-executable "sbcl")
         #+ecl "--norc" #+ccl "--no-init" #-(or ecl ccl) "--no-userinit"
         #+ecl "--nodebug" #+ccl "--batch" #-(or ecl ccl) "--non-interactive"
         "--load" (han.host:native-namestring (asdf:system-relative-pathname "han" "load-han.lisp"))
         "--eval" "(assert (string= \"/tmp/\" (namestring (han.host:temporary-directory))))" "--eval" "(han.host:quit)")))
;; => 0
```

[`han.host:getenv`](getenv.zh-CN.md) · [`han.host:directory-exists-p`](directory-exists-p.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
