# `han.process:result-signal`

[English](result-signal.md)

*读取函数*

## 语法

```text
(han.process:result-signal result) → integer or nil
```

## 说明

状态为 `:signaled` 时返回实际信号编号，其余情况返回 `nil`。不从退出码推算信号。

[进程监管](../../user/process.zh-CN.md)

## 示例

观察信号终止。

```lisp
(han.process:result-signal
 (han.process:run-program-supervised '("/bin/sh" "-c" "kill -TERM $$") :max-output-bytes 64))
;; => 15
```

令程序以 12 退出。

```lisp
(han.process:result-signal
 (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
;; => nil
```
