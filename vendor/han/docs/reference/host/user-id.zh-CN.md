# `han.host:user-id`

[English](user-id.md)

*函数*

## 语法

```text
(han.host:user-id &key (effective nil)) → uid
```

## 说明

返回进程的真实用户 ID。`effective` 为真时返回有效用户 ID，二者可能不同。调用方根据属主策略选择相应身份。结果是非负整数，不依赖 `USER` 等环境变量。

## 示例

读取真实用户的数字 ID。

```lisp
(typep (han.host:user-id) '(integer 0))
;; => T
```

对照新建本地目录的属主与有效用户。

```lisp
(let ((dir (han.host:make-private-directory (han.host:temporary-directory))))
  (unwind-protect
       (= (han.host:user-id :effective t)
          (getf (han.host:file-info dir) :uid))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

[`han.host:current-user`](current-user.zh-CN.md) · [`han.host:file-info`](file-info.zh-CN.md) · [源码](../../../host/files.lisp) · [索引](../README.zh-CN.md)
