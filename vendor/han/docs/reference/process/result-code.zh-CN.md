# `han.process:result-code`

[English](result-code.md)

*读取函数*

## 语法

```text
(han.process:result-code result) → integer or nil
```

## 说明

正常退出时返回实际退出码，包括非零值。状态不是 `:exited` 时返回 `nil`。

[进程监管](../../user/process.zh-CN.md)

## 示例

令程序以 12 退出。

```lisp
(han.process:result-code
 (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
;; => 12
```

观察信号终止。

```lisp
(han.process:result-code
 (han.process:run-program-supervised '("/bin/sh" "-c" "kill -TERM $$") :max-output-bytes 64))
;; => nil
```
