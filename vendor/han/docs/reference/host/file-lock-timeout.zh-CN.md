# `han.host:file-lock-timeout`

[English](file-lock-timeout.md)

*条件类型*

## 语法

```text
han.host:file-lock-timeout → condition type
```

## 说明

在截止时间前无法通过独立打开的描述符取得锁时发出此 `file-lock-error` 子类。`:timeout 0` 只尝试一次。操作为 `:timeout`，errno 读取器返回 `nil`。原有的 `simple-error` 处理器仍能捕获此条件。

## 示例

非阻塞尝试失败后读取操作。

```lisp
(uiop:with-temporary-file (:pathname lock)
  (han.host:call-with-exclusive-file-lock
   lock (lambda ()
          (handler-case
              (han.host:call-with-exclusive-file-lock lock (constantly :entered) :timeout 0)
            (han.host:file-lock-timeout (e) (han.host:file-lock-error-operation e))))))
;; => :TIMEOUT
```

在旧处理器中识别更具体的条件。

```lisp
(uiop:with-temporary-file (:pathname lock)
  (han.host:call-with-exclusive-file-lock
   lock (lambda ()
          (handler-case
              (han.host:call-with-exclusive-file-lock lock (constantly :entered) :timeout 0)
            (simple-error (e) (typep e 'han.host:file-lock-timeout))))))
;; => T
```

[`han.host:file-lock-error`](file-lock-error.zh-CN.md) · [`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
