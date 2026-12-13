# `han.host:terminate-child`

[English](terminate-child.md)

*函数*

## 语法

```text
(han.host:terminate-child child &key force) → requested-p
```

## 说明

向仍在运行的直接子进程请求 TERM，FORCE 为真时请求 KILL。已确认结束时返回假。请求可能与自然退出同时发生，需要再查 `child-status`。不接受 PID 整数或旧 `host-process`，不处理后代进程。

[进程监管](../../user/process.zh-CN.md)

## 示例

请求停止并回收子进程。

```lisp
(let ((child (han.host:start-child '("/bin/sleep" "10"))))
  (unwind-protect
      (progn (han.host:terminate-child child) (han.host:child-status child :timeout 5))
    (han.host:close-child child)))
;; => :signaled
```

退出后不再发信号。

```lisp
(let ((child (han.host:start-child '("/usr/bin/true"))))
  (unwind-protect
      (progn (han.host:child-status child :timeout 5) (han.host:terminate-child child :force t))
    (han.host:close-child child)))
;; => nil
```
