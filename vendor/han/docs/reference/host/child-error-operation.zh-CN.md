# `han.host:child-error-operation`

[English](child-error-operation.md)

*读取函数*

## 语法

```text
(han.host:child-error-operation condition) → value
```

## 说明

返回 `child-process-error` 记录的操作关键字。校验错误可在进程创建前发生。

[进程监管](../../user/process.zh-CN.md)

## 示例

检查相对路径。

```lisp
(handler-case (han.host:start-child '("relative"))
  (han.host:child-process-error (c) (han.host:child-error-operation c)))
;; => :invalid-command
```

检查启动失败。

```lisp
(handler-case (han.host:start-child '("/han-missing/example"))
  (han.host:child-process-error (c) (han.host:child-error-operation c)))
;; => :spawn
```
