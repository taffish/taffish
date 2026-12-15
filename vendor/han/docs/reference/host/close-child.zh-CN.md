# `han.host:close-child`

[English](close-child.md)

*函数*

## 语法

```text
(han.host:close-child child &key (defer-on-error nil)) → nil
```

## 说明

关闭本地管道，剩余等待交给宿主处理。不发终止信号，但写入方仍可能发现读端已关闭。建议放在 `unwind-protect` 中。重复关闭无副作用。对已关闭令牌执行其他操作会发出 `child-process-error`。

若转交回收责任失败，从 `:reaper` 条件中用 `han.host:child-error-token` 取回令牌，完成等待后重试关闭。此时程序已启动。

[进程监管](../../user/process.zh-CN.md)

默认由调用方保留移交失败的句柄。非局部退出时可传 `:defer-on-error t`。若状态查询或移交失败，宿主接管等待，句柄随即关闭。后续不再启动程序时，可定期调用 [`reap-pending-children`](reap-pending-children.zh-CN.md)。

在 ECL 上，首次移交尚未完成的等待时会启动一个共用的 Lisp 线程。它会保留到 Lisp 退出，空闲时休眠。

## 示例

释放无输出的子进程。

```lisp
(let ((child (han.host:start-child '("/usr/bin/true"))))
  (unwind-protect
      (progn (han.host:child-status child :timeout 5) (han.host:close-child child))
    (han.host:close-child child)))
;; => nil
```

拒绝关闭后的访问。

```lisp
(let ((p (han.host:start-child '("/usr/bin/true"))))
  (han.host:child-status p :timeout 5)
  (han.host:close-child p)
  (han.host:child-status p))
;; signals han.host:child-process-error
```
