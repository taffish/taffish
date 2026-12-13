# `han.process:result`

[English](result.md)

*结构体类型*

## 语法

```text
han.process:result → structure type
```

## 说明

监管命令的执行结果。只读槽分别记录进程状态、停止原因、输出完整性和清理情况。返回的字节向量归调用方所有。

[进程监管](../../user/process.zh-CN.md)

若取得部分结果，还要检查 [`result-close-error`](result-close-error.zh-CN.md)。后续移交失败的条件可能携带唯一可继续等待的句柄。

## 示例

判断结果类型。

```lisp
(typep (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64) 'han.process:result)
;; => t
```

检查提前停止的收集。

```lisp
(han.process:result-reason
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1))
;; => :output-limit
```
