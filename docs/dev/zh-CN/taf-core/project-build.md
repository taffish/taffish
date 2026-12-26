# project/build

`project/build.lisp` 负责生成可分发命令 wrapper，并可选构建容器镜像。

## 作用

build 是把项目目录变成可安装 artifact 的步骤。它输出：

1. target 下的命令文件。
2. target 下的源码 snapshot。
3. snapshot 内的私有 build manifest。
4. 可选容器镜像。
5. 对 flow 项目的 dependencies 同步。

flow 依赖同步与 `taf check` 和编译器使用同一套源码内联边界。引号内的结束标记和
参数默认值不会产生额外依赖。版本规范化规则见[项目检查](project-check.md)。

## artifact 命名

artifact 名称为：

```text
<command-name>-v<version>-r<release>
```

例如：

```text
taf-example-v0.1.0-r1
```

这也是 hub install 时校验 built artifact 是否匹配 index 的关键。

## source snapshot

`%snapshot-project-source` 会把项目必要内容复制到：

```text
target/.<artifact-name>/
```

包含：

1. `taffish.toml`
2. `src/`
3. `docs/`
4. main TAF 文件
5. `.taf-build.json`，记录 artifact、source 与 wrapper 身份

生成的 wrapper 会引用这个 snapshot，而不是直接引用开发目录。

## 精确且幂等的 command 构建

command-wrapper build 会对 `taffish.toml`、`src/` 与 `docs/` 计算稳定的 SHA-256
身份，其中包括目录结构和二进制文件内容；wrapper 本身也有精确 digest。只有 wrapper、
snapshot、可执行权限和 `.taf-build.json` 全部匹配时，第二次构建才报告 `up-to-date`，
且不重写 wrapper 或 snapshot。构建 Flow 时会在计算摘要前同步项目 `taffish.toml`
中的 `[dependencies]`，即使报告 `up-to-date` 也可能已写入该文件。

manifest 缺失或损坏、source 改变、产物缺失、snapshot 多出文件或目录，都会触发一次
精确重建。`help2.md`、`docs2/`、`src2/` 等异常残留没有特殊语义；重建后的 snapshot
严格匹配项目 source，因此这些残留会消失。

重建使用 target 同目录下的 staging 和 backup 路径。staging 产物在替换前完成完整
校验；替换失败时恢复最后一个有效 wrapper 与 snapshot。清理范围仅限同一 artifact 的
临时路径，不会触碰其他 app 或版本。

即使版本文本不含点号（例如 `492`），最终 wrapper 也会使用精确 pathname；安装后的
wrapper 不会继承 staging 或 backup 后缀。旧中断事务留下的残留只会在同一 artifact
边界内被清理或恢复。

这里的幂等性只适用于 command wrapper 与冻结 snapshot。显式 container image build
仍会正常调用 Docker 或 Podman。

## wrapper 行为

build wrapper 是一个 shell 脚本，支持：

| 参数 | 行为 |
| --- | --- |
| `--` | 之后参数传给 TAF。 |
| `-v` / `--version` | 输出 package、version、kind、repository。 |
| `--compile` | 调用 `taffish` 输出生成 shell。 |
| `-h` / `--help` | 输出 snapshot 中的 `docs/help.md`。 |
| 默认 | 编译 TAF 到临时 shell，再执行。 |

wrapper 会记录运行历史到 JSONL，默认异步写入。可通过环境变量控制：

| 变量 | 作用 |
| --- | --- |
| `TAFFISH` | 指定配套的 `taffish` 可执行程序路径，供编译和运行历史写入使用。 |
| `TAF_HISTORY_MODE` | `async`（默认）、`sync` 或 `off`。设为 `0` 也会关闭记录。 |
| `TAF_HISTORY_FILE` | 指定命令封装写入历史记录的文件。`taf history` 仍读取默认文件。 |
| `TAFFISH_USER_HOME` | 默认 history home。 |

异步分支先重定向后台子 shell 的标准流，再调用记录函数。这样，即使记录器正在等锁，
调用方也能读完工具输出。详见[历史记录规范](../../../standards/zh-CN/history-spec.md)。

## flow dependency 同步

对于 Flow，`%build-sync-flow-dependencies` 将主 TAF 中 `[[taf: ...]]` 引用的命令和版本
与 `taffish.toml` 的 `[dependencies]` 核对。两者一致时保留文件原样，包括注释。
有变化时重新生成该节，过期条目和节内注释可能被移除。构建时以 UTF-8 写入同目录
临时文件，保留权限位，再原子替换原文件。

用旧版 Linux/LispWorks 程序重新构建前，请备份含非 ASCII 文本的配置。
若旧版写回时已截断文件，请从可靠副本恢复。

## 容器镜像构建

如果 `project-build` 传入 `:image-p t`，会使用 Docker 或 Podman 构建 image。

后端选择：

1. 显式 `backend`。
2. 系统中可用的 Docker。
3. 系统中可用的 Podman。

下面以 Docker 为例展示参数顺序，尖括号内为占位符。

```text
docker build -t <image> -f <dockerfile> <root>
```

## 返回数据

公开返回值继续保留 `:project`、`:command` 与 `:image`。command plist 保留原有路径、
名称和依赖字段，并增加 `:status`（`:rebuilt` 或 `:up-to-date`）、
`:source-sha256`、`:wrapper-sha256` 与 `:manifest-file`。

## 修改指南

修改 build 时要检查：

1. wrapper 输出是否仍和 install、which、history 兼容。
2. artifact 命名是否仍和 hub index 一致。
3. snapshot 是否包含运行所需全部文件。
4. flow dependency 同步是否和 `project-check` 规则一致。
5. 容器 image tag 是否仍和 `[package].version/release` 一致。
6. 同步 Flow 依赖后，报告 `up-to-date` 的命令构建是否保持 wrapper 和 snapshot
   不变，替换失败时是否保留最后一对有效产物。

## 操作状态提示

慢操作会在 stderr 提示当前目标与阶段。TTY 更新、日志限频、目标计数的含义、
静默/JSON 行为及限制见[命令状态与进度](command-progress.md)。提示不改变校验、写操作、重试或退出码规则。
