# `han.host:file-info`

[English](file-info.md)

*函数*

## 语法

```text
(han.host:file-info path &key (follow-links nil)) → properties
```

## 说明

查看 Unix 字面文件名或具体物理 pathname 的属性。默认查看末端链接本身，包括断链。`follow-links` 为真时查看链接目标。除根路径外会先去掉末尾斜线。中间路径分量照常解析。无法查看时触发 `file-operation-error`。文件缺失与跟随断链都可能报告 ENOENT。

结果是新的属性列表。`:type` 可以是 `:regular`、`:directory`、`:symlink`、`:fifo`、`:socket`、`:character-device`、`:block-device` 或 `:other`。`:mode` 保留 `#o7777` 范围内的权限和特殊位。`:uid` 是属主，`:nlink` 是硬链接数，`:device` 与 `:inode` 共同标识本地文件，`:size` 是字节大小。`:mtime-ns` 和 `:ctime-ns` 分别表示内容修改和状态变更时间，单位为从 Unix 纪元起算的纳秒，实际精度由文件系统决定。

这份快照不能保证随后打开的对象仍相同。要在实际读取的描述符上核验属性，请用 `read-regular-file-octets`。SBCL 和 LispWorks 后端的原生 stat 布局适用于 Apple Silicon macOS 和 Linux x86-64。

## 示例

通过物理 pathname 查看目录。

```lisp
(getf (han.host:file-info #p"/" :follow-links t) :type)
;; => :DIRECTORY
```

查看新建的空文件。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (han.host:write-file-octets-exclusive path
                                               (make-array 0 :element-type '(unsigned-byte 8)))
         (let ((m (han.host:file-info path)))
           (list (getf m :type) (getf m :size) (getf m :nlink))))
    (han.host:delete-directory-tree-checked dir)))
;; => (:REGULAR 0 1)
```

[`han.host:read-regular-file-octets`](read-regular-file-octets.zh-CN.md) · [`han.host:user-id`](user-id.zh-CN.md) · [`han.host:set-file-permissions`](set-file-permissions.zh-CN.md) · [源码](../../../host/files.lisp) · [索引](../README.zh-CN.md)
