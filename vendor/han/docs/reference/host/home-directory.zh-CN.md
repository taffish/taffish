# `han.host:home-directory`

[English](home-directory.md)

*函数*

## 语法

```text
(han.host:home-directory) → directory namestring or nil
```

## 说明

把非空的 `HOME` 当作 Unix 字面目录名。未设置、值为空或找不到该目录时，再尝试 `user-homedir-pathname`。返回首个已有目录的 CL 名称字符串，两次都没找到则返回 `nil`。将这个字符串交给外部程序前，用 `(han.host:native-namestring (pathname home))` 取得原生拼写。

如果选定的目录被解析为通配或逻辑 pathname，Han 会发出 `file-error`。ECL 26.5.5 会把目录名中的 `\`、`*` 和 `?` 视为通配字符。

## 示例

有主目录时，用返回的字符串取回已有目录的路径名。

```lisp
(let ((home (han.host:home-directory)))
  (or (null home) (pathnamep (han.host:directory-exists-p home))))
;; => T
```

在主目录下构造设置文件路径，主目录不可用时使用临时目录。

```lisp
(let* ((directory (or (han.host:home-directory) (han.host:temporary-directory)))
       (settings (merge-pathnames "settings.json" directory)))
  (list (file-namestring settings)
        (equal (pathname-directory settings) (pathname-directory directory))))
;; => ("settings.json" T)
```

[`han.host:directory-exists-p`](directory-exists-p.zh-CN.md) · [`han.os:home-directory`](../os/home-directory.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
