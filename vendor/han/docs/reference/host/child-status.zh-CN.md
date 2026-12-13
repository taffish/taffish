# `han.host:child-status`

[English](child-status.md)

*函数*

## 语法

```text
(han.host:child-status child &key (timeout 0)) → state, value, timed-out-p
```

## 说明

查询 `start-child` 返回的令牌。状态为 `:running`、`:exited`、`:signaled` 或 `:unknown`。第二值按状态给出退出码、信号编号或 `nil`。TIMEOUT 以秒为单位，零表示立即查询，`nil` 表示一直等待。只有正时限到期时第三值才为真。等待期间不读管道、不发信号。关闭前可以重复获取最终状态。

[进程监管](../../user/process.zh-CN.md)

## 示例

核对三个返回值。

```lisp
(let ((child (han.host:start-child '("/bin/sh" "-c" "exit 12"))))
  (unwind-protect
      (multiple-value-list (han.host:child-status child :timeout 5))
    (han.host:close-child child)))
;; => (:exited 12 nil)
```

重复观察已经回收的子进程。

```lisp
(let ((child (han.host:start-child '("/usr/bin/true"))))
  (unwind-protect
      (progn (han.host:child-status child :timeout 5) (nth-value 1 (han.host:child-status child)))
    (han.host:close-child child)))
;; => 0
```
