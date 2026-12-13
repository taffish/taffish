# `han.host:read-regular-file-octets`

[English](read-regular-file-octets.md)

*函数*

## 语法

```text
(han.host:read-regular-file-octets path &key max-bytes check) → octets, properties
```

## 说明

必须以 `:max-bytes` 指定非负整数上限。对 Unix 字面文件名或具体物理 pathname 只打开一次，使用非阻塞、不跟随末端链接的打开方式。末端符号链接、目录和特殊文件都会被拒绝。没有写入者的 FIFO 不会阻塞打开。初始大小须在上限内且可分配为 Lisp 向量。可选谓词 `check` 在读取前收到一份初始 `file-info` 属性副本。返回真才继续读取，返回假则拒绝文件。谓词自身发出的错误原样传播。

返回新的字节向量和已核对的属性。全程使用同一文件描述符，在预期末尾再探测一个字节，并复查描述符与路径的属性。检查失败、提前结束、额外数据或可观察到的变化会触发 `file-operation-error`。缺少上限或上限不合法会触发 `type-error`。

调用者须控制中间路径分量。无法保证发现每次同长度改写、检查间隙已恢复的变动或最终检查后的变动。若应用需要核对摘要，应以返回的实际字节为准。

## 示例

先校验硬链接数，再读取两个二进制字节。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (let ((bytes (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(0 255))))
           (han.host:write-file-octets-exclusive path bytes))
         (multiple-value-bind (data m)
             (han.host:read-regular-file-octets
              path :max-bytes 2 :check (lambda (p) (= (getf p :nlink) 1)))
           (list (coerce data 'list) (getf m :size))))
    (han.host:delete-directory-tree-checked dir)))
;; => ((0 255) 2)
```

查看输入超限的原因。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (let ((bytes (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(0 255))))
           (han.host:write-file-octets-exclusive path bytes))
         (handler-case (han.host:read-regular-file-octets path :max-bytes 1)
           (han.host:file-operation-error (e)
             (han.host:file-operation-error-operation e))))
    (han.host:delete-directory-tree-checked dir)))
;; => :SIZE-LIMIT
```

[`han.host:file-info`](file-info.zh-CN.md) · [`han.host:file-operation-error`](file-operation-error.zh-CN.md) · [`han.host:write-file-octets-atomically`](write-file-octets-atomically.zh-CN.md) · [源码](../../../host/files.lisp) · [索引](../README.zh-CN.md)
