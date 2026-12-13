# `han.host:reap-pending-children`

[English](reap-pending-children.md)

*函数*

## 语法

```text
(han.host:reap-pending-children) → pending-count
```

## 说明

逐一查询宿主暂存的等待记录，不阻塞等待子进程退出。返回仍待处理的数量，包括暂时无法查询状态的记录。只统计 Han 接管的异常收尾，调用方仍持有的句柄和正常后台等待均不计入。LispWorks 使用自己的等待记录，返回零。

`start-child` 在启动新程序前也会执行一次检查。长时间运行的应用若从监管流程非局部退出，且之后不会再启动程序，可定期调用本函数。检查不会发送终止信号。

## 示例

检查待处理数量。

```lisp
(not (null (typep (han.host:reap-pending-children) '(integer 0))))
;; => t
```

正常关闭已退出的程序后，无需再移交等待。

```lisp
(let ((p (han.host:start-child '("/usr/bin/true") :output :null :error-output :null)))
  (unwind-protect (han.host:child-status p :timeout 5)
    (han.host:close-child p :defer-on-error t)))
(zerop (han.host:reap-pending-children))
;; => t
```
