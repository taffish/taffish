# `han.host:write-file-octets-exclusive`

[English](write-file-octets-exclusive.md)

*函数*

## 语法

```text
(han.host:write-file-octets-exclusive path octets &key (mode #o600) (sync nil)) → t
```

## 说明

在 Unix 字面路径或具体物理 pathname 独占创建普通文件。父目录须已存在并由调用者控制。末端目录项已存在时创建失败，包括断链。`octets` 须为元素类型 `(unsigned-byte 8)` 的向量，`mode` 为 `0` 到 `#o777` 的整数。参数类型无效时触发 `type-error`。

创建时至多允许指定的属主读写权限。Han 按原始字节写入，设置并核对最终权限，根据 `sync` 在同一描述符上执行 `fsync`，成功关闭后返回 `t`。文件操作失败触发 `file-error`。出错时尽力清理身份仍匹配的新文件。其他读者可能看到写入中的部分数据。若读者只能看到完整旧版或新版，请用 `write-file-octets-atomically`。

## 示例

写入二进制数据并在关闭前同步。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (let ((bytes (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(0 255))))
           (han.host:write-file-octets-exclusive path bytes :sync t))
         (getf (han.host:file-info path) :size))
    (han.host:delete-directory-tree-checked dir)))
;; => 2
```

再次创建失败，原文件仍在。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (han.host:write-file-octets-exclusive path
                                               (make-array 0 :element-type '(unsigned-byte 8)))
         (handler-case
             (han.host:write-file-octets-exclusive path (han.host:secure-random-bytes 4))
           (file-error () (getf (han.host:file-info path) :size))))
    (han.host:delete-directory-tree-checked dir)))
;; => 0
```

[`han.host:write-file-octets-atomically`](write-file-octets-atomically.zh-CN.md) · [`han.host:read-regular-file-octets`](read-regular-file-octets.zh-CN.md) · [`han.host:file-operation-error`](file-operation-error.zh-CN.md) · [源码](../../../host/files.lisp) · [索引](../README.zh-CN.md)
