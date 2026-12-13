# `han.host:file-operation-error-errno`

[English](file-operation-error-errno.md)

*读取器*

## 语法

```text
(han.host:file-operation-error-errno condition) → integer-or-nil
```

## 说明

返回失败时保留的正整数系统错误号。没有系统错误号时返回 `nil`。即使所有系统调用都成功，输入被拒绝或属性改变仍可能使检查失败。请同时查看操作名，不同平台的错误号含义可能不同。

## 示例

独占创建冲突时取得系统错误号。

```lisp
(let ((dir (han.host:make-private-directory (han.host:temporary-directory))))
  (unwind-protect
       (handler-case (han.host:create-directory dir)
         (han.host:file-operation-error (e)
           (plusp (han.host:file-operation-error-errno e))))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

应用谓词拒绝输入时没有系统错误号。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (han.host:write-file-octets-exclusive path
                                               (make-array 0 :element-type '(unsigned-byte 8)))
         (handler-case
             (han.host:read-regular-file-octets path :max-bytes 0 :check (constantly nil))
           (han.host:file-operation-error (e)
             (han.host:file-operation-error-errno e))))
    (han.host:delete-directory-tree-checked dir)))
;; => NIL
```

[`han.host:file-operation-error`](file-operation-error.zh-CN.md) · [`han.host:file-operation-error-operation`](file-operation-error-operation.zh-CN.md) · [源码](../../../host/files.lisp) · [索引](../README.zh-CN.md)
