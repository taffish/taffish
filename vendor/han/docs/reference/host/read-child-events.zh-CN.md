# `han.host:read-child-events`

[English](read-child-events.md)

*函数*

## 语法

```text
(han.host:read-child-events child &key (timeout 0)) → stdout-event, stderr-event
```

## 说明

同时检查两个管道。每个值为字节向量、该管道首次结束时的 `:eof` 或本次无事件时的 `nil`。一次每路至多读取 32 KiB。等待时间为非负秒数，零表示立即查询。分别跟踪两路结束事件，并另查进程状态。对已关闭令牌操作会发出 `child-process-error`。

[进程监管](../../user/process.zh-CN.md)

正的有限等待时长向上取整至毫秒，每次调用最多请求 2,147,483,647 毫秒。返回后应重新核对剩余期限。

## 示例

小命令退出后读取其短输出。

```lisp
(let ((child (han.host:start-child '("/usr/bin/printf" "AB"))))
  (unwind-protect
      (progn (han.host:child-status child :timeout 5) (coerce (han.host:read-child-events child :timeout 2) 'list))
    (han.host:close-child child)))
;; => (65 66)
```

检查两路 EOF。

```lisp
(let ((child (han.host:start-child '("/usr/bin/true"))))
  (unwind-protect
      (progn (han.host:child-status child :timeout 5) (multiple-value-list (han.host:read-child-events child :timeout 2)))
    (han.host:close-child child)))
;; => (:eof :eof)
```
