# `han.process:result-cleanup-error`

[English](result-cleanup-error.md)

*读取函数*

## 语法

```text
(han.process:result-cleanup-error result) → condition or nil
```

## 说明

清理阶段的首个错误，若无则为 `nil`。可从 `supervision-error` 关联的部分结果读取。进程非零退出本身不会导致清理错误。

[进程监管](../../user/process.zh-CN.md)

若取得部分结果，还要检查 [`result-close-error`](result-close-error.zh-CN.md)。后续移交失败的条件可能携带唯一可继续等待的句柄。

## 示例

令程序以 12 退出。

```lisp
(han.process:result-cleanup-error
 (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
;; => nil
```

超过合计预算。

```lisp
(han.process:result-cleanup-error
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1))
;; => nil
```
