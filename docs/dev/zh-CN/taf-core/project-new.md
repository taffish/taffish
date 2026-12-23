# project/new

`project/new.lisp` 实现 `project-new`，用于生成一个新的 taf-app 项目骨架。

## 作用

`taf new` 创建可在本地检查和构建的项目。工具和 Flow 都会生成英文 `help-v1` 模板，写明项目身份，以封装命令为首个命令词、`#main` 为初始入口。先按实际情况补齐并核对[输入、用法、结果和依据](../../../standards/zh-CN/taffish-project-spec.md#app-参数描述)，再将状态设为 `ready`。单独的 `docs/help.md` 提供终端帮助。

```text
<project>/
  taffish.toml
  src/main.taf
  docs/help.md
  docs/interface.cwl
  README.md
  LICENSE
  .gitignore
  release.md
  target/.gitkeep
  docker/Dockerfile              可选
  .github/workflows/build-image.yml  可选
```

生成的 `.gitignore` 用 `/target/*` 忽略构建产物，并用 `!/target/.gitkeep` 保留占位文件。本地 wrapper 和快照可继续测试。旧项目采用这些规则时，须另行从 Git 索引中移除已跟踪的生成物。

## 输入参数

`project-new` 使用 `han.args` 解析参数：

| 参数 | 默认 | 作用 |
| --- | --- | --- |
| `--tool` / `-t` | false | 创建 tool。 |
| `--flow` / `-f` | false | 创建 flow。 |
| `--version` / `-v` | `0.1.0` | 初始版本。 |
| `--release` / `-r` | `1` | 初始 release，必须为正整数。 |
| `--license` / `-l` | `Apache-2.0` | 许可证模板。 |
| `--repo` / `-g` | 默认 GitHub URL | repository URL。 |
| `--image` / `-i` | nil | 显式容器镜像。 |
| `--docker` / `-d` | false | 生成 Dockerfile，在 `taffish.toml` 中写入镜像地址。 |
| `--no-actions` | false | 不生成 GitHub Actions。 |

如果没有指定 tool 或 flow，默认创建 flow。

## taffish.toml 生成

`%make-taffish-toml-string` 生成核心元数据：

1. `[package]`
2. `[repository]`
3. `[command]`
4. `[runtime]`
5. `[container]` 可选
6. `[container]` 声明 `image` 或 `dockerfile` 时自动生成必填的 `[smoke]`

它刻意不生成 `[meta]`、`[upstream]` 这类可选生态元数据 section。默认骨架应保持
小而可本地使用。Hub 维护者在准备公开发现、分类和上游溯源时，可以手动补充这些
section。

tool 默认：

```toml
[runtime]
pipe = true
command_mode = true
```

flow 默认：

```toml
[runtime]
pipe = false
command_mode = false
```

## main.taf 生成

flow 默认生成：

```taf
<taffish>
echo '<flow>[name: version] Hello, World!'
```

tool 默认生成：

```taf
<taf-app:shell>
echo '<tool>[name: version] Hello, World!'
```

如果设置 image，则 tool 入口会变成 `taf-app:container:<image>`。

## Docker 与 Actions

`taf new My_Tool --tool --docker` 会生成 `docker/Dockerfile`，除非指定
`--no-actions`，还会生成 `.github/workflows/build-image.yml`。这一步不会构建镜像。

默认仓库名和镜像名会转为小写，并把下划线换成连字符。项目名仍为 `My_Tool`，
默认镜像地址为 `ghcr.io/taffish/my-tool:0.1.0-r1`。用 `--image` 可指定其他镜像地址。
单独设置 `--repo` 只改变源码仓库地址。

Actions 工作流会读取并校验 `taffish.toml`，然后在 GitHub-hosted 原生 runner 上构建每个
声明平台。生成模板把 `linux/amd64` 映射到 `ubuntu-24.04`，把 `linux/arm64`
映射到 `ubuntu-24.04-arm`；未知平台会直接失败，而不是回退到 QEMU。

`[container].build_platforms` 是完整的发布契约。只有绑定同一源码 commit 的全部声明平台
镜像都可用时，workflow 才创建最终 manifest，并在发布后校验平台集合。手动
`workflow_dispatch` 支持 `source_ref` 和 `platforms` 子集，可以只重试失败架构而不重复
构建成功架构。生成器升级不会自动改写现有 app 仓库。

容器化项目还会生成默认 smoke 模板：

```toml
[smoke]
backend = "docker"
timeout = 60
exist = ["TODO"]
test = ["TODO --help"]
```

运行 `taf check` 前，清除所有 `TODO` 占位符，在 `exist` 或 `test` 中至少保留一项
针对该工具的真实检查。`taf check` 只校验声明，不会启动容器。

## 许可证

当前只支持 Apache-2.0 模板。其它 license 会报错。

## 修改指南

修改 `project/new` 时应同步检查：

1. `project/check` 是否仍接受新骨架，但默认 smoke TODO 这类有意占位除外。
2. `project/build` 是否能构建新骨架。
3. `project/publish` 是否能发布新骨架。
4. hub index 生成逻辑是否需要适配新增字段。
5. 默认 Actions 是否和当前 GitHub/GHCR 策略一致。
