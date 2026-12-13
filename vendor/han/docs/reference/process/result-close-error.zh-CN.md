# `han.process:result-close-error`

[English](result-close-error.md)

*读取函数*

## 语法

```text
(han.process:result-close-error result) → condition or nil
```

## 说明

返回 `close-child` 发出的错误，关闭成功时返回 `nil`。部分结果中的关闭错误可能与首个清理错误不同。若为 `han.host:child-process-error`，检查 `han.host:child-error-token`。若有句柄，保存它，完成等待后再次关闭。不要通过重启命令来恢复状态。

## 示例

检查非零退出后的正常关闭。

```lisp
(han.process:result-close-error
 (han.process:run-program-supervised '("/bin/sh" "-c" "exit 9") :max-output-bytes 0))
;; => nil
```

输出超限时仍可正常关闭。

```lisp
(let ((r (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1)))
  (list (han.process:result-reason r) (han.process:result-close-error r)))
;; => (:output-limit nil)
```
