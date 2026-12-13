# `han.host:file-lock-error-errno`

[English](file-lock-error-errno.md)

*读取器*

## 语法

```text
(han.host:file-lock-error-errno condition) → integer or nil
```

## 说明

读取 [`file-lock-error`](file-lock-error.zh-CN.md)。`:open` 和 `:lock` 返回操作系统的 errno，超时返回 `nil`。具体编号因平台而异。

## 示例

检查锁已被持有时的超时条件。

```lisp
(uiop:with-temporary-file (:pathname lock)
  (han.host:call-with-exclusive-file-lock
   lock (lambda ()
          (handler-case
              (han.host:call-with-exclusive-file-lock lock (constantly :entered) :timeout 0)
            (han.host:file-lock-timeout (e) (han.host:file-lock-error-errno e))))))
;; => NIL
```

检查打开目录失败的条件。

```lisp
(uiop:with-temporary-file (:pathname file)
  (let ((dir (uiop:pathname-directory-pathname file)))
    (handler-case (han.host:call-with-exclusive-file-lock dir (constantly :entered))
      (han.host:file-lock-error (e) (plusp (han.host:file-lock-error-errno e))))))
;; => T
```

[`han.host:file-lock-error`](file-lock-error.zh-CN.md) · [`han.host:file-lock-timeout`](file-lock-timeout.zh-CN.md) · [`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
