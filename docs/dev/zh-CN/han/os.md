# han.os OS 工具

`han.os` 是建立在 `han.host` 之上的操作系统便利层。它提供文件读取、环境变量、可执行查找和 shell 命令运行。

## 作用

文本命令与环境变量查询使用 `han.os`。限量捕获字节、取消和后台启动使用 [`han.process`](../../../../vendor/han/docs/user/process.zh-CN.md)。原生文件操作和底层子进程句柄由 [`han.host`](host.md) 处理。

## IO

| API | 作用 |
| --- | --- |
| `keep-read` | 持续 read 到 EOF 或 limit。 |
| `keep-read-char` | 持续 read-char。 |
| `keep-read-line` | 持续 read-line。 |
| `load-lines` | 从 stream 或 path 读取行列表。 |
| `load-string` | 读取成字符串，行之间用 newline 连接。 |

`load-string` 由 `han.os` 包提供。

path 输入会显式按 UTF-8 打开，使 index、config、locale pack 等文本在 SBCL 与 LispWorks
上保持一致解码；stream 输入则保留其拥有者已经选择的 external format。

## 环境与路径

| API | 作用 |
| --- | --- |
| `getenv-default` | 环境变量不存在时返回默认值。 |
| `require-env` | 环境变量不存在时报错。 |
| `current-user` | 从 `USER` 或 `LOGNAME` 获取用户。 |
| `current-directory` | 当前目录 namestring。 |
| `home-directory` | home 目录 namestring。 |
| `find-executable` | 从 PATH 和 fallback path 查找程序。 |

Han 0.5 跳过 home 与临时目录环境变量中的空值。`home-directory` 返回 CL namestring 或 `nil`。获取[操作系统字面路径](path.md)前，先把该 namestring 还原为 pathname。直接来自 Unix 环境的字符串保留原样。

`find-executable` 当前只检查文件存在，不检查 executable permission bits。这一点在 doctor 文档中也应该记住。

## shell 与进程

| API | 作用 |
| --- | --- |
| `escape-sh-token` | 委托 `han.host` 做 POSIX shell token quoting。 |
| `run-program` | 同步运行外部命令，返回 stdout、stderr、exit-code。 |
| `run-shell-command` | 用 bash 或 sh 运行 shell command。 |

`run-shell-command` 在 wait 模式下会通过 `han.host:run-program-sync` 收集 stdout/stderr，避免大输出 pipe buffer deadlock。

如果 `lines t`，返回 stdout-lines、stderr-lines、exit-code；如果 `lines nil`，返回字符串。

## 修改指南

修改 `han.os` 时要检查：

1. `taf-core/project/compile.lisp` 的 CPU 和 backend 探测。
2. `taf-core/project/build.lisp` 的 chmod 和 build 命令。
3. `taf-core/hub/update.lisp` 的 curl 下载。
4. `taf-core/system/doctor.lisp` 的 executable 检查。
5. `run-shell-command` 的返回值形状不要轻易改变。
