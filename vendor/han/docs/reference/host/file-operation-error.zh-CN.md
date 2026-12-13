# `han.host:file-operation-error`

[English](file-operation-error.md)

*条件类型*

## 语法

```text
han.host:file-operation-error → condition type
```

## 说明

受控文件读写、目录、权限、属性或随机源操作发出的 `file-error` 子类。用 `file-error-pathname` 取得相关名称，随机源失败时为 `nil`。操作和可用的系统错误号可以分别读取。原子更新中条件可能指向暂存文件。重命名步骤仍使用 `atomic-replacement-error`，参数类型错误和回调错误保留各自的类型。

## 示例

检查由应用谓词拒绝的文件。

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
             (list (equal path (file-error-pathname e))
                   (han.host:file-operation-error-operation e)))))
    (han.host:delete-directory-tree-checked dir)))
;; => (T :REJECTED)
```

在通用文件错误处理器中识别输入缺失。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (handler-case (han.host:file-info path)
           (file-error (e) (typep e 'han.host:file-operation-error))))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

[`han.host:file-operation-error-operation`](file-operation-error-operation.zh-CN.md) · [`han.host:file-operation-error-errno`](file-operation-error-errno.zh-CN.md) · [`han.host:atomic-replacement-error`](atomic-replacement-error.zh-CN.md) · [源码](../../../host/files.lisp) · [索引](../README.zh-CN.md)
