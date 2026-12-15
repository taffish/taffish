# `han.host:make-private-directory`

[English](make-private-directory.md)

*函数*

## 语法

```text
(han.host:make-private-directory parent) → name
```

## 说明

在 `parent` 下新建一个权限为 0700 的目录。父目录须已存在且可信，接受 Unix 字面路径或具体物理 pathname。Han 使用 16 个系统随机字节生成名称并独占创建目录。名称冲突或随机源出错时触发文件错误，不复用已有目录项。

在 x86-64 Linux 上，生成目录名时可能需要等待 `getrandom` 初始化。若随机源不可用，创建目录前会触发操作为 `:entropy` 的 `file-operation-error`。

只返回一个以 `/` 结尾的字面路径字符串。相对父路径产生相对名称。保留返回值并用 `unwind-protect` 安排清理。使用和清理期间应防止中间分量或目录项被并发调换。

## 示例

在清理前核对新目录的权限。

```lisp
(let ((dir (han.host:make-private-directory (han.host:temporary-directory))))
  (unwind-protect
       (= #o700 (getf (han.host:file-info dir) :mode))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

在私有目录内再建一级私有目录。

```lisp
(let ((dir (han.host:make-private-directory (han.host:temporary-directory))))
  (unwind-protect
       (let ((child (han.host:make-private-directory dir)))
         (and (char= #\/ (char child (1- (length child))))
              (eq :directory (getf (han.host:file-info child) :type))))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

[`han.host:temporary-directory`](temporary-directory.zh-CN.md) · [`han.host:create-directory`](create-directory.zh-CN.md) · [`han.host:delete-directory-tree-checked`](delete-directory-tree-checked.zh-CN.md) · [`han.host:secure-random-bytes`](secure-random-bytes.zh-CN.md) · [源码](../../../host/files.lisp) · [索引](../README.zh-CN.md)
