# `han.os:home-directory`

[简体中文](home-directory.zh-CN.md)

*Function*

## Syntax

```text
(han.os:home-directory) → directory namestring or nil
```

## Description

Checks a nonempty `HOME` as a literal Unix directory. If it is unset, empty or the directory cannot be found, tries `user-homedir-pathname`. Returns the CL namestring of the first existing directory, or `nil` if neither lookup succeeds. To use that namestring as an OS argument, convert it with `(han.host:native-namestring (pathname home))`.

If the selected path produces a wild or logical pathname, Han signals `file-error`. ECL 26.5.5 treats `\`, `*` and `?` in directory names as wild.

## Examples

When a home directory is available, use the returned string to look it up on disk.

```lisp
(let ((home (han.os:home-directory)))
  (or (null home)
      (and (stringp home) (pathnamep (han.host:directory-exists-p home)))))
;; => T
```

Point HOME at a real scratch location in a child and verify that it is selected.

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

[`han.os:current-directory`](current-directory.md) · [`han.os:current-user`](current-user.md) · [env.lisp](../../../os/env.lisp) · [Index](../README.md)
