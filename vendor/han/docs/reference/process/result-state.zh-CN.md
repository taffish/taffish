# `han.process:result-state`

[English](result-state.md)

*读取函数*

## 语法

```text
(han.process:result-state result) → keyword
```

## 说明

最后观察到的子进程状态。`:exited` 和 `:signaled` 表示已结束。`:running` 或 `:unknown` 表示尚未确认结束。

[进程监管](../../user/process.zh-CN.md)

## 示例

观察无输出程序。

```lisp
(han.process:result-state
 (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64))
;; => :exited
```

观察信号终止。

```lisp
(han.process:result-state
 (han.process:run-program-supervised '("/bin/sh" "-c" "kill -TERM $$") :max-output-bytes 64))
;; => :signaled
```
