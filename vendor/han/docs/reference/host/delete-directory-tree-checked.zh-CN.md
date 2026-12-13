# `han.host:delete-directory-tree-checked`

[English](delete-directory-tree-checked.md)

*函数*

## 语法

```text
(han.host:delete-directory-tree-checked directory &key (if-does-not-exist :ignore)) → t or nil
```

## 说明

按 Unix 字面文件名或具体物理 pathname 递归删除目录。目录不存在时默认返回 `nil`，可用 `:if-does-not-exist :error` 请求 `file-error`。拒绝根目录、空名、末段为 `.` 或 `..` 的路径、普通文件以及末段符号链接，包括断链和带尾斜线的链接。成功返回 `t`。

仅用于调用方控制的可信父目录。由调用方确认允许删除的位置，并排除路径被并发替换的情况。此函数先检查末段再调用 `/bin/rm`。父路径中的符号链接以及检查后到删除前的目录变动仍由调用方负责。

## 示例

只删除刚创建的私有临时目录。

```lisp
(let ((dir (uiop:run-program '("mktemp" "-d") :output :line)))
  (list (han.host:delete-directory-tree-checked dir)
        (han.host:delete-directory-tree-checked dir)))
;; => (T NIL)
```

拒绝删除普通文件，并验证文件仍在。

```lisp
(uiop:with-temporary-file (:pathname file)
  (handler-case (han.host:delete-directory-tree-checked file)
    (file-error () (not (null (probe-file file))))))
;; => T
```

[`han.host:delete-directory-tree`](delete-directory-tree.zh-CN.md) · [`han.host:temporary-directory`](temporary-directory.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
