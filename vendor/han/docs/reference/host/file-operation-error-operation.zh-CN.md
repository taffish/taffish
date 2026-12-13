# `han.host:file-operation-error-operation`

[English](file-operation-error-operation.md)

*读取器*

## 语法

```text
(han.host:file-operation-error-operation condition) → keyword
```

## 说明

返回失败操作或检查项的关键字符号。系统操作包括 `:open`、`:lstat`、`:stat`、`:fstat`、`:read`、`:write`、`:sync`、`:close`、`:mkdir`、`:chmod` 和 `:entropy`。检查项包括 `:invalid-name`、`:not-regular`、`:wrong-type`、`:size-limit`、`:rejected`、`:changed`、`:permissions` 和 `:name-collision`。路径变化可能表现为系统调用失败或身份核对失败。

## 示例

查看默认不跟随链接的查询失败。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (handler-case (han.host:file-info path)
           (han.host:file-operation-error (e)
             (han.host:file-operation-error-operation e))))
    (han.host:delete-directory-tree-checked dir)))
;; => :LSTAT
```

识别超出字节预算的输入。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (let ((bytes (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(0 255))))
           (han.host:write-file-octets-exclusive path bytes))
         (handler-case (han.host:read-regular-file-octets path :max-bytes 0)
           (han.host:file-operation-error (e)
             (han.host:file-operation-error-operation e))))
    (han.host:delete-directory-tree-checked dir)))
;; => :SIZE-LIMIT
```

[`han.host:file-operation-error`](file-operation-error.zh-CN.md) · [`han.host:file-operation-error-errno`](file-operation-error-errno.zh-CN.md) · [源码](../../../host/files.lisp) · [索引](../README.zh-CN.md)
