# `han.host:file-lock-error`

[English](file-lock-error.md)

*条件类型*

## 语法

```text
han.host:file-lock-error → condition type
```

## 说明

此 `simple-error` 子类表示打开锁文件失败、获取锁失败或[超时](file-lock-timeout.zh-CN.md)。可以读取原始路径、失败操作和可用的 errno。参数错误、准备父目录时的错误及回调内部发出的错误直接传播。若回调还要获取其他锁，回调也可能发出锁条件。

## 示例

识别尝试以写入方式打开目录的错误。

```lisp
(uiop:with-temporary-file (:pathname file)
  (let ((dir (uiop:pathname-directory-pathname file)))
    (handler-case (han.host:call-with-exclusive-file-lock dir (constantly :entered))
      (han.host:file-lock-error (e) (han.host:file-lock-error-operation e)))))
;; => :OPEN
```

用统一的锁错误处理器识别争用。

```lisp
(uiop:with-temporary-file (:pathname lock)
  (han.host:call-with-exclusive-file-lock
   lock (lambda ()
          (handler-case
              (han.host:call-with-exclusive-file-lock lock (constantly :entered) :timeout 0)
            (han.host:file-lock-error (e) (typep e 'han.host:file-lock-timeout))))))
;; => T
```

[`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.zh-CN.md) · [`han.host:file-lock-error-path`](file-lock-error-path.zh-CN.md) · [`han.host:file-lock-error-operation`](file-lock-error-operation.zh-CN.md) · [`han.host:file-lock-error-errno`](file-lock-error-errno.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
