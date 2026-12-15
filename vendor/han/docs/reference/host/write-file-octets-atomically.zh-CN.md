# `han.host:write-file-octets-atomically`

[English](write-file-octets-atomically.md)

*函数*

## 语法

```text
(han.host:write-file-octets-atomically path octets &key (mode #o600) (sync t)) → t
```

## 说明

将 `(unsigned-byte 8)` 向量发布到 Unix 字面路径或具体物理 pathname。父目录须已存在，调用者须控制父目录及相关目录项。在同目录独占创建暂存文件，写入全部字节，设置权限，默认同步该文件，成功关闭后才调用 `atomic-replace-file`。`mode` 是新文件的权限，取 `0` 到 `#o777`，不会沿用旧目标的权限。字节向量或权限类型无效时触发 `type-error`。

Han 用 16 字节系统随机数生成暂存文件名。在 x86-64 Linux 上，可能需要等待 `getrandom` 初始化。若随机源不可用，创建暂存文件前会触发操作为 `:entropy` 的 `file-operation-error`。

成功返回 `t`。目标可不存在，也可以是普通文件。替换前后打开目标的读者只能看到完整旧版或新版。重命名前失败会保留原目标，尽力清理身份仍匹配的暂存文件。重命名阶段沿用 `atomic-replacement-error`。可以用 `file-error` 捕获各阶段的文件错误。`:sync t` 请求文件 `fsync`，不包含父目录同步，也不保证断电后的持久性。多个写入者需要协调时另加锁。

## 示例

发布无后缀的只读文件。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "record")))
  (unwind-protect
       (progn
         (let ((bytes (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(0 255))))
           (han.host:write-file-octets-atomically path bytes :mode #o444))
         (= #o444 (getf (han.host:file-info path) :mode)))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

用空文件替换已有结果，本次跳过文件同步。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (let ((bytes (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(0 255))))
           (han.host:write-file-octets-exclusive path bytes))
         (han.host:write-file-octets-atomically
          path (make-array 0 :element-type '(unsigned-byte 8)) :sync nil)
         (length (han.host:read-regular-file-octets path :max-bytes 0)))
    (han.host:delete-directory-tree-checked dir)))
;; => 0
```

[`han.host:atomic-replace-file`](atomic-replace-file.zh-CN.md) · [`han.host:write-file-octets-exclusive`](write-file-octets-exclusive.zh-CN.md) · [`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.zh-CN.md) · [源码](../../../host/files.lisp) · [索引](../README.zh-CN.md)
