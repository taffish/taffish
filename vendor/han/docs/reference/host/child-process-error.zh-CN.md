# `han.host:child-process-error`

[English](child-process-error.md)

*条件类型*

## 语法

```text
han.host:child-process-error → condition type
```

## 说明

启动数据无效、令牌状态不允许或系统调用失败时发出的 `error` 子类。可查询操作和可用的错误号。诊断不输出参数和环境内容。

[进程监管](../../user/process.zh-CN.md)

## 示例

检查相对路径。

```lisp
(handler-case (han.host:start-child '("relative"))
  (han.host:child-process-error (c) (typep c 'han.host:child-process-error)))
;; => t
```

检查启动失败。

```lisp
(handler-case (han.host:start-child '("/han-missing/example"))
  (han.host:child-process-error (c) (typep c 'han.host:child-process-error)))
;; => t
```
