# `han.host:start-child`

[English](start-child.md)

*函数*

## 语法

```text
(han.host:start-child command &key directory (environment-mode :inherit)
                      environment (input :null) (output :pipe)
                      (error-output :pipe) new-session) → child, pid
```

## 说明

COMMAND 是非空列表，首项为可执行文件的绝对路径，其后为原样传递的字符串参数。不隐式调用 shell 或搜索路径。DIRECTORY 指定子进程工作目录。INPUT 可为 `:null` 或 `:inherit`，两路输出还可各选 `:pipe`。仅传递指定的三个标准描述符。NEW-SESSION 请求新会话。

`:merge` 在继承基础上覆盖，`:replace` 精确替换，包括空环境。二者使用字符串点对组成的关联表。`:inherit` 不接收覆盖项。键必须唯一、非空且不能含等号。系统字符串不能含 NUL。启动失败发出 `child-process-error`。令牌由单个调用者管理，运行中排空捕获的输出，最后调用 `close-child`。PID 仅供诊断。

[进程监管](../../user/process.zh-CN.md)

在 x86-64 Linux 上，`:launcher` 表示内嵌启动模块准备失败，目标尚未执行。缺少程序或工作目录时会报告 `:spawn` 和系统错误号。程序成功启动后主动退出 127 属于退出状态。[运行要求](../../upgrade-0.5.zh-CN.md)

## 示例

等待无输出命令。

```lisp
(let ((child (han.host:start-child '("/usr/bin/true"))))
  (unwind-protect
      (han.host:child-status child :timeout 5)
    (han.host:close-child child)))
;; => :exited
```

拒绝隐式路径搜索。

```lisp
(han.host:start-child '("relative-program"))
;; signals han.host:child-process-error
```
