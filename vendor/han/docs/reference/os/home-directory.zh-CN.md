# `han.os:home-directory`

[English](home-directory.md)

*函数*

## 语法

```text
(han.os:home-directory) → directory namestring or nil
```

## 说明

把非空的 `HOME` 当作 Unix 字面目录名。未设置、值为空或找不到该目录时，再尝试 `user-homedir-pathname`。返回首个已有目录的 CL 名称字符串，两次都没找到则返回 `nil`。将这个字符串交给外部程序前，用 `(han.host:native-namestring (pathname home))` 取得原生拼写。

如果选定的目录被解析为通配或逻辑 pathname，Han 会发出 `file-error`。ECL 26.5.5 会把目录名中的 `\`、`*` 和 `?` 视为通配字符。

## 示例

能取得主目录时，用返回的字符串查询磁盘上的目录。

```lisp
(let ((home (han.os:home-directory)))
  (or (null home)
      (and (stringp home) (pathnamep (han.host:directory-exists-p home)))))
;; => T
```

给子进程指定真实临时目录作为 HOME，验证目录选择结果。

```lisp
(nth-value 2
  (han.host:run-program-sync
   (list "/usr/bin/env" (format nil "HOME=~A" (han.host:native-namestring (uiop:temporary-directory))) #+(or ecl ccl) (first (han.host:argv t)) #-(or ecl ccl) (han.host:find-executable "sbcl")
         #+ecl "--norc" #+ccl "--no-init" #-(or ecl ccl) "--no-userinit"
         #+ecl "--nodebug" #+ccl "--batch" #-(or ecl ccl) "--non-interactive"
         "--load" (han.host:native-namestring (asdf:system-relative-pathname "han" "load-han.lisp"))
         "--eval" "(let ((actual (han.host:file-info (pathname (han.os:home-directory))))
                       (expected (han.host:file-info (han.host:getenv \"HOME\") :follow-links t)))
                   (dolist (key '(:device :inode)) (assert (= (getf actual key) (getf expected key)))))" "--eval" "(han.host:quit)")))
;; => 0
```

[`han.os:current-directory`](current-directory.zh-CN.md) · [`han.os:current-user`](current-user.zh-CN.md) · [env.lisp](../../../os/env.lisp) · [索引](../README.zh-CN.md)
