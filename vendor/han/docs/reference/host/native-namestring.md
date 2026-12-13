# `han.host:native-namestring`

[简体中文](native-namestring.zh-CN.md)

*Function*

## Syntax

```text
(han.host:native-namestring path) → string
```

## Description

Use the result as one filename argument to an OS operation. A string is already a literal Unix filename. Han preserves every character, including backslashes and pattern characters. For a concrete physical pathname, Han asks the host for the native spelling. Relative paths remain relative. This operation does not quote shell text, expand patterns or resolve links. Use [`han.path:->namestring`](../path/to-namestring.md) for the Lisp representation.

An empty name, NUL, a character outside the Unicode scalar range, a wild or logical pathname, or a pathname with no native spelling signals `file-error`. Other argument types signal `type-error`. If the Lisp treats literal characters as wildcards when parsing, keep the original filename string.

A string from `namestring` or `home-directory` is already in CL syntax. For a nonempty CL namestring `s` use `(native-namestring (pathname s))`. Passing `s` directly preserves any CL escapes as filename characters.

## Examples

Keep an OS filename intact.

```lisp
(han.host:native-namestring "dir/a[1]\\*.txt")
;; => "dir/a[1]\\*.txt"
```

Pass a relative pathname to an external command.

```lisp
(list "cat" (han.host:native-namestring #p"jobs/input file"))
;; => ("cat" "jobs/input file")
```

Reject a pattern before opening a file.

```lisp
(han.host:native-namestring (make-pathname :name :wild :type "txt"))
;; signals file-error
```

[`han.host:append-utf8-line`](append-utf8-line.md) · [`han.host:atomic-replace-file`](atomic-replace-file.md) · [common.lisp](../../../host/common.lisp) · [Index](../README.md)
