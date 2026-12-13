# `han.host:create-directory`

[English](create-directory.md)

*函数*

## 语法

```text
(han.host:create-directory path &key (mode #o700)) → t
```

## 说明

在调用者控制的已有父目录中新建一级目录。可传 Unix 字面路径或具体物理 pathname。末端目录项必须尚不存在。创建时至多允许指定的属主权限，再设置并核对最终权限，全程不更改进程 umask。成功返回 `t`。`mode` 不属于 `0` 到 `#o777` 的整数时触发 `type-error`。目录已存在等文件错误触发 `file-error`。失败时仅在新目录身份仍可确认且为空时尝试删除。

## 示例

创建权限为 0755 的子目录，实际访问仍取决于父目录权限。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (han.host:create-directory path :mode #o755)
         (= #o755 (getf (han.host:file-info path) :mode)))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

识别名称冲突。

```lisp
(let ((dir (han.host:make-private-directory (han.host:temporary-directory))))
  (unwind-protect
       (handler-case (han.host:create-directory dir)
         (han.host:file-operation-error (e)
           (han.host:file-operation-error-operation e)))
    (han.host:delete-directory-tree-checked dir)))
;; => :MKDIR
```

[`han.host:make-private-directory`](make-private-directory.zh-CN.md) · [`han.host:set-file-permissions`](set-file-permissions.zh-CN.md) · [`han.host:file-info`](file-info.zh-CN.md) · [源码](../../../host/files.lisp) · [索引](../README.zh-CN.md)
