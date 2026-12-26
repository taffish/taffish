# project/compile 与 project/run

`project/compile.lisp` 把项目 main TAF 编译为 shell。`project/run.lisp` 在临时目录中写出 shell 并执行。

## project-compile 的作用

`project-compile` 的职责是：

1. 调用 `%read-checked-project` 定位项目根目录，检查项目元数据、帮助文件和主 TAF。
2. 读取项目声明的主 TAF 源码。
3. 构造 `taffish-core` 上下文。
4. 调用 `taffish.core:taffish-to-shell`。

编译只返回 shell 字符串，不执行脚本，也不检查 `docs/interface.cwl`。
[`project-check`](project-check.md) 会检查已有的参数描述。
`taf publish` 要求候选提交包含有效的 `ready` 描述。

## context 构造

`%make-project-core-context` 会收集：

| key | 来源 |
| --- | --- |
| `:user` | 当前系统用户。 |
| `:homedir` | home 目录，必要时 fallback 到 `/root` 或 `/home/<user>`。 |
| `:workdir` | 调用时 start-dir 的绝对目录。 |
| `:loaddir` | main TAF 所在目录。 |
| `:argv` | 用户传入 args。 |
| `:cmd` | `taffish.toml` 的 command name。 |
| `:cpus` | `getconf`、`nproc`、`sysctl` 探测，失败则 1。 |
| `:container` | 可用后端与可选强制后端。 |

可用容器后端通过查找 `apptainer`、`podman`、`docker` 得到。

在项目编译和运行路径中，强制 backend 的生效优先级是：

1. 显式 `:container-backend`，例如 `taf run --backend podman`。
2. `TAFFISH_CONTAINER_BACKEND=apptainer|podman|docker`。
3. 不强制 backend，`<container:...>` 走正常后端选择。

根据[后端选择规则](../../../standards/zh-CN/runtime-container-spec.md#后端选择)，
强制后端对候选含 `container` 的标签生效，包括 `<docker/container:...>`。
只列具体后端的标签如 `<docker/podman:...>` 仍按声明顺序选择。

project compile/run 还会转发本机 backend runtime args：

1. `TAFFISH_DOCKER_RUN_ARGS`
2. `TAFFISH_PODMAN_RUN_ARGS`
3. `TAFFISH_APPTAINER_RUN_ARGS`

这些参数会在生成 shell 中追加到 `.taf` tag run-args 之后。它们用于本机策略，
例如 GPU flag 或站点特定 runtime 选项，而不是 app 层面的科学语义。

从 0.13.2 起，`*WORKDIR*` 和 `*LOADDIR*` 都保留原生路径写法。TAFFISH 会给自动挂载路径和容器工作目录
加引号。两个变量在手写 shell 中仍按文本展开，未加引号的 `sample[1]`
可能匹配同级的 `sample1`。如果要引用 shell 当前所在目录，可用 `"$PWD"`。

## compile 选项

当前支持：

```lisp
:container-backend
```

可取 `apptainer`、`podman`、`docker` 或对应 keyword。它会进入 context 的 `:container :force-backend`。

## project-run 的作用

`project-run` 在运行时：

1. 与 `project-compile` 共用项目编译步骤。
2. 创建临时目录。
3. 以 UTF-8 编码写入 `run.sh`。
4. 将 `run.sh` 的路径传给 `/bin/sh` 执行。
5. 清理临时目录。

在 0.13.2 中，只有 `project-run` 会把显式指定的 `:container-backend`
（`taf run -b NAME` 或 `--backend NAME`）沿 Flow 自动编译的内联调用逐层
传递。即使中间步骤选择了其他后端，下一层收到的仍是原始请求。未指定时，
每次编译仍读取当时的环境。单独调用 `project-compile`、`taf compile` 或使用
MCP 预览均不会预先固定后续子编译的后端。

返回：

```lisp
(:exit-code ... :stdout ... :stderr ...)
```

## 输入输出

`project-run` 支持：

| 参数 | 作用 |
| --- | --- |
| `:input` | 传给运行程序的 stdin。 |
| `:output` | stdout 去向，默认 `t`。 |
| `:error-output` | stderr 去向，默认 `t`。 |

独立命令 `taf run` 将 stdout、stderr 和非终端 stdin 直接交给子进程，保留原始字节。
终端 stdin 仍返回 EOF。调用方已关闭的标准流由子进程单独接到 `/dev/null`。
关闭输入后读取到 EOF，关闭输出后相应内容会被丢弃。
使用 macOS CCL 1.14 开发构建时，请在启动前将不需要的流重定向到 `/dev/null`。
关闭 stdin 可能导致该运行时在进入 TAFFISH 前就无法加载 Lisp 镜像。
Lisp 调用方可继续重定向流或用 `:string` 捕获文本。

## 修改指南

修改 compile/run 时要检查：

1. context 字段是否和 `taffish-core/input.lisp`、`binder.lisp` 一致。
2. 容器后端强制逻辑是否影响 container emitter。
3. 临时目录是否总能清理。
4. stdout/stderr 返回约定是否影响 CLI。
5. 不要在 compile 中执行 shell，也不要在 run 中重新解析项目元数据。
