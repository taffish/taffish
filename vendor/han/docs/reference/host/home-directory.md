# `han.host:home-directory`

[简体中文](home-directory.zh-CN.md)

*Function*

## Syntax

```text
(han.host:home-directory) → directory namestring or nil
```

## Description

Checks a nonempty `HOME` as a literal Unix directory. If it is unset, empty or the directory cannot be found, tries `user-homedir-pathname`. Returns the CL namestring of the first existing directory, or `nil` if neither lookup succeeds. To use that namestring as an OS argument, convert it with `(han.host:native-namestring (pathname home))`.

If the selected path produces a wild or logical pathname, Han signals `file-error`. ECL 26.5.5 treats `\`, `*` and `?` in directory names as wild.

## Examples

When a home directory is available, turn the returned string back into an existing directory pathname.

```lisp
(let ((home (han.host:home-directory)))
  (or (null home) (pathnamep (han.host:directory-exists-p home))))
;; => T
```

Build a settings pathname under the home directory, using the temporary directory when the home directory is unavailable.

```lisp
(let* ((directory (or (han.host:home-directory) (han.host:temporary-directory)))
       (settings (merge-pathnames "settings.json" directory)))
  (list (file-namestring settings)
        (equal (pathname-directory settings) (pathname-directory directory))))
;; => ("settings.json" T)
```

[`han.host:directory-exists-p`](directory-exists-p.md) · [`han.os:home-directory`](../os/home-directory.md) · [common.lisp](../../../host/common.lisp) · [Index](../README.md)
