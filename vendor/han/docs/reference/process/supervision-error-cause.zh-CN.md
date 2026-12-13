# `han.process:supervision-error-cause`

[English](supervision-error-cause.md)

*读取函数*

## 语法

```text
(han.process:supervision-error-cause condition) → value
```

## 说明

返回原始错误对象。若收集和清理都失败，另从结果读取清理错误。示例使用模拟错误。

[进程监管](../../user/process.zh-CN.md)

若取得部分结果，还要检查 [`result-close-error`](result-close-error.zh-CN.md)。后续移交失败的条件可能携带唯一可继续等待的句柄。

## 示例

模拟读取失败。

```lisp
(let* ((cause (make-condition 'han.host:child-process-error :operation :read :errno 5))
       (r (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64))
       (condition (make-condition 'han.process:supervision-error :cause cause :result r)))
  (han.host:child-error-operation (han.process:supervision-error-cause condition)))
;; => :read
```

模拟等待事件失败。

```lisp
(let* ((cause (make-condition 'han.host:child-process-error :operation :poll :errno 5))
       (r (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
       (condition (make-condition 'han.process:supervision-error :cause cause :result r)))
  (han.host:child-error-operation (han.process:supervision-error-cause condition)))
;; => :poll
```
