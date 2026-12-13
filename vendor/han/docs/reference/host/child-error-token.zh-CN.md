# `han.host:child-error-token`

[English](child-error-token.md)

*读取函数*

## 语法

```text
(han.host:child-error-token condition) → child or nil
```

## 说明

转交回收责任失败时，`:reaper` 条件中保留仍由调用方持有的子进程令牌。本地管道已关闭。保存令牌，完成等待并重试 `close-child`，避免重复启动。其他错误通常返回 `nil`。示例用模拟条件代替耗尽系统资源。

[进程监管](../../user/process.zh-CN.md)

`close-child` 内部查询状态失败时也可能附带句柄。使用 `:defer-on-error t` 时，由宿主接管。

## 示例

检查参数错误。

```lisp
(handler-case (han.host:start-child '("relative"))
  (han.host:child-process-error (e) (han.host:child-error-token e)))
;; => nil
```

取出需要等待的令牌。

```lisp
(let ((p (han.host:start-child '("/usr/bin/true") :output :null :error-output :null)))
  (unwind-protect
       (let ((c (make-condition 'han.host:child-process-error :operation :reaper :token p)))
         (han.host:child-status (han.host:child-error-token c) :timeout 5))
    (han.host:close-child p)))
;; => :exited
```
