# `han.host:file-lock-error-operation`

[English](file-lock-error-operation.md)

*读取器*

## 语法

```text
(han.host:file-lock-error-operation condition) → keyword
```

## 说明

读取 [`file-lock-error`](file-lock-error.zh-CN.md)。打开描述符失败返回 `:open`，不可重试的锁错误返回 `:lock`，超时返回 `:timeout`。

## 示例

检查锁已被持有时的超时条件。

```lisp
(uiop:with-temporary-file (:pathname lock)
  (han.host:call-with-exclusive-file-lock
   lock (lambda ()
          (handler-case
              (han.host:call-with-exclusive-file-lock lock (constantly :entered) :timeout 0)
            (han.host:file-lock-timeout (e) (han.host:file-lock-error-operation e))))))
;; => :TIMEOUT
```

检查打开目录失败的条件。

```lisp
(uiop:with-temporary-file (:pathname file)
  (let ((dir (uiop:pathname-directory-pathname file)))
    (handler-case (han.host:call-with-exclusive-file-lock dir (constantly :entered))
      (han.host:file-lock-error (e) (han.host:file-lock-error-operation e)))))
;; => :OPEN
```

[`han.host:file-lock-error`](file-lock-error.zh-CN.md) · [`han.host:file-lock-timeout`](file-lock-timeout.zh-CN.md) · [`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
