# `han.host:standard-output-terminal-p`

[English](standard-output-terminal-p.md)

*函数*

## 语法

```text
(han.host:standard-output-terminal-p) → boolean
```

## 说明

当系统确认描述符 1 连接到终端时返回 `t`。管道、普通文件重定向、描述符关闭或查询失败时返回 `nil`。此操作不读写任何数据。重新绑定 `*standard-output*` 不改变进程描述符的查询结果。需要提示用户时，请分别检查输入和输出。

## 示例

终端和管道环境都返回布尔值。

```lisp
(typep (han.host:standard-output-terminal-p) 'boolean)
;; => T
```

只重定向 Lisp 输出流。

```lisp
(let ((before (han.host:standard-output-terminal-p)))
  (let ((*standard-output* (make-broadcast-stream)))
    (eq before (han.host:standard-output-terminal-p))))
;; => T
```

[`han.host:standard-input-terminal-p`](standard-input-terminal-p.zh-CN.md) · [`han.host:standard-error-terminal-p`](standard-error-terminal-p.zh-CN.md) · [源码](../../../host/files-native.lisp) · [索引](../README.zh-CN.md)
