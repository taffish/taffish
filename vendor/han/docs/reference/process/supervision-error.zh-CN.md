# `han.process:supervision-error`

[English](supervision-error.md)

*条件类型*

## 语法

```text
han.process:supervision-error → condition type
```

## 说明

启动后的宿主操作失败或清理失败时，监管入口可发出此 `error` 子类。可查询原始错误和部分结果。示例使用构造的条件，避免破坏真实资源。

[进程监管](../../user/process.zh-CN.md)

若取得部分结果，还要检查 [`result-close-error`](result-close-error.zh-CN.md)。后续移交失败的条件可能携带唯一可继续等待的句柄。

## 示例

模拟读取失败。

```lisp
(let* ((cause (make-condition 'han.host:child-process-error :operation :read :errno 5))
       (r (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64))
       (condition (make-condition 'han.process:supervision-error :cause cause :result r)))
  (not (null (typep condition 'error))))
;; => t
```

模拟等待事件失败。

```lisp
(let* ((cause (make-condition 'han.host:child-process-error :operation :poll :errno 5))
       (r (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
       (condition (make-condition 'han.process:supervision-error :cause cause :result r)))
  (not (null (typep condition 'error))))
;; => t
```
