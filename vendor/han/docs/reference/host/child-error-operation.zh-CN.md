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

x86-64 Linux 上，`:launcher` 表示内嵌启动模块准备失败，目标尚未执行。缺少程序或工作目录时，操作为 `:spawn`。[运行要求](../../upgrade-0.5.zh-CN.md)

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
