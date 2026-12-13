# `han.path:temporary-directory`

[English](temporary-directory.md)

*函数*

## 语法

```text
(han.path:temporary-directory) → directory-pathname
```

## 说明

依次选择 `TMPDIR`、`TEMP`、`TMP` 中第一个非空值作为 Unix 字面目录名，全部缺失或为空时使用 `/tmp/`。输入末尾有无斜杠都返回目录 pathname。此函数不会创建目录、检查可用性或预留唯一名称。

如果选定的目录被解析为通配或逻辑 pathname，Han 会发出 `file-error`。ECL 26.5.5 会把目录名中的 `\`、`*` 和 `?` 视为通配字符。

## 示例

检查临时目录的返回值是否是目录形式的 pathname。

```lisp
(han.path:directory-pathname-p (han.path:temporary-directory))
;; => T
```

使用选定的临时根目录构造绝对暂存文件名，无需创建文件。

```lisp
(let* ((dir (han.path:absolute-pathname (han.path:temporary-directory)))
       (output (han.path:join-path dir "stage" "table.tsv")))
  (han.path:->namestring (han.path:relative-path output dir)))
;; => "stage/table.tsv"
```

在选定目录内预留临时文件，并核对实际磁盘位置。

```lisp
(uiop:with-temporary-file (:directory (han.path:temporary-directory) :pathname file)
  (string= (namestring (truename (han.path:parent-directory-pathname file)))
           (namestring (truename (han.path:temporary-directory)))))
;; => T
```

[`han.path:directory-pathname`](directory-pathname.zh-CN.md) · [`han.path:join-path`](join-path.zh-CN.md) · [`han.host:temporary-directory`](../host/temporary-directory.zh-CN.md) · [源码](../../../path/core.lisp) · [索引](../README.zh-CN.md)
