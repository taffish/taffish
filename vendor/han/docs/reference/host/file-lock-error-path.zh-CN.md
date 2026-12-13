# `han.host:file-lock-error-path`

[English](file-lock-error-path.md)

*读取器*

## 语法

```text
(han.host:file-lock-error-path condition) → path
```

## 说明

读取 [`file-lock-error`](file-lock-error.zh-CN.md)。取得调用时的锁路径，保留字符串或 pathname 类型。

## 示例

检查锁已被持有时的超时条件。

```lisp
(uiop:with-temporary-file (:pathname lock)
  (han.host:call-with-exclusive-file-lock
   lock (lambda ()
          (handler-case
              (han.host:call-with-exclusive-file-lock lock (constantly :entered) :timeout 0)
            (han.host:file-lock-timeout (e) (equal lock (han.host:file-lock-error-path e)))))))
;; => T
```

检查打开目录失败的条件。

```lisp
(uiop:with-temporary-file (:pathname file)
  (let ((dir (uiop:pathname-directory-pathname file)))
    (handler-case (han.host:call-with-exclusive-file-lock dir (constantly :entered))
      (han.host:file-lock-error (e) (equal dir (han.host:file-lock-error-path e))))))
;; => T
```

[`han.host:file-lock-error`](file-lock-error.zh-CN.md) · [`han.host:file-lock-timeout`](file-lock-timeout.zh-CN.md) · [`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
