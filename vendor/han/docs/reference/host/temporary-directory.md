# `han.host:temporary-directory`

[简体中文](temporary-directory.zh-CN.md)

*Function*

## Syntax

```text
(han.host:temporary-directory) → directory pathname
```

## Description

Uses the first nonempty value of `TMPDIR`, `TEMP` or `TMP` as a literal Unix directory, falling back to `/tmp/` if none is set to a nonempty value. Returns a directory pathname with or without a trailing slash in the input. Han does not create the directory, check access or reserve a unique name.

If the selected path produces a wild or logical pathname, Han signals `file-error`. ECL 26.5.5 treats `\`, `*` and `?` in directory names as wild.

## Examples

Check that the temporary directory is represented by a directory pathname.

```lisp
(han.path:directory-pathname-p (han.host:temporary-directory))
;; => T
```

Reserve a scratch file in Han's selected directory and remove it automatically at the end of the operation.

```lisp
(uiop:with-temporary-file (:directory (han.host:temporary-directory) :pathname scratch)
  (let ((parent (han.path:parent-directory-pathname scratch)))
    (string= (namestring (truename parent))
             (namestring (truename (han.host:temporary-directory))))))
;; => T
```

Check the directory Han selects when TMPDIR, TEMP, and TMP are all absent.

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

[`han.host:getenv`](getenv.md) · [`han.host:directory-exists-p`](directory-exists-p.md) · [common.lisp](../../../host/common.lisp) · [Index](../README.md)
