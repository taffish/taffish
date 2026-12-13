# `han.host:set-file-permissions`

[English](set-file-permissions.md)

*函数*

## 语法

```text
(han.host:set-file-permissions path mode) → t
```

## 说明

设置普通文件或目录的权限。`mode` 须为 `0` 到 `#o777` 的整数。设置整个权限字段时也会清除原有特殊位。无效权限触发 `type-error`。拒绝末端符号链接和特殊文件。更改后复查文件身份与权限，成功返回 `t`。

传入 Unix 字面路径或具体物理 pathname，整个操作期间应控制相关目录项。核验失败触发 `file-operation-error`，无法自动撤销已发生的权限变化。指向同一 inode 的所有硬链接共享权限。

## 示例

将新文件设为仅属主可读。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (han.host:write-file-octets-exclusive path
                                               (make-array 0 :element-type '(unsigned-byte 8)))
         (han.host:set-file-permissions path #o400)
         (= #o400 (getf (han.host:file-info path) :mode)))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

拒绝含特殊权限位的模式。

```lisp
(let ((dir (han.host:make-private-directory (han.host:temporary-directory))))
  (unwind-protect
       (handler-case (han.host:set-file-permissions dir #o1000)
         (type-error () :invalid-mode))
    (han.host:delete-directory-tree-checked dir)))
;; => :INVALID-MODE
```

[`han.host:file-info`](file-info.zh-CN.md) · [`han.host:create-directory`](create-directory.zh-CN.md) · [`han.host:write-file-octets-exclusive`](write-file-octets-exclusive.zh-CN.md) · [源码](../../../host/files.lisp) · [索引](../README.zh-CN.md)
