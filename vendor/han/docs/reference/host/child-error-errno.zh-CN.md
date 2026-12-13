# `han.host:child-error-errno`

[English](child-error-errno.md)

*读取函数*

## 语法

```text
(han.host:child-error-errno condition) → value
```

## 说明

返回可用的系统整数错误号。参数校验失败没有系统错误号。

[进程监管](../../user/process.zh-CN.md)

## 示例

检查相对路径。

```lisp
(handler-case (han.host:start-child '("relative"))
  (han.host:child-process-error (c) (han.host:child-error-errno c)))
;; => nil
```

检查启动失败。

```lisp
(handler-case (han.host:start-child '("/han-missing/example"))
  (han.host:child-process-error (c) (integerp (han.host:child-error-errno c))))
;; => t
```
