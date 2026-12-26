# GitHub 组织架构

本页说明 GitHub 上的 TAFFISH 仓库及其 Gitee 镜像之间的关系。各工作流的职责见[自动化流水线架构](automation-pipelines.md)。
[App 发布生命周期](app-release-lifecycle.md)介绍单个 App 从创建到安装的过程。
[Hub 架构](taffish-hub-architecture.md)介绍维护者使用的本地工作区。

## 核心原则

TAFFISH 的 canonical 生态身份在 GitHub：

```text
GitHub organization: taffish
```

中国访问镜像在 Gitee：

```text
Gitee organization: taffish-org
```

这两个名字不能混用。GitHub 的 `taffish` 是 canonical identity；Gitee 的 `taffish-org` 是镜像和访问优化层。

## 顶层拓扑

```mermaid
flowchart TD
    A["taffish/taffish<br/>core CLI distribution"] --> B["taf new / taf publish --yes"]
    B --> C["taffish/&lt;app&gt;<br/>one taf-app per repository"]
    C --> D["Git tag<br/>v&lt;version&gt;-r&lt;release&gt;"]
    C --> E["GHCR image<br/>ghcr.io/taffish/&lt;app&gt;:&lt;version&gt;-r&lt;release&gt;"]
    C --> F["taffish/taffish-index<br/>static index.json"]
    F --> G["taf update/search/info/install<br/>local user commands"]
    F -.->|interface_source| K["taffish/interface-catalog<br/>pinned manifest and ZIPs"]
    K --> G
    F --> H["Web Hub build<br/>hub-pages.yml"]
    K --> H
    H -->|validated update| M["taffish.github.io<br/>GitHub Pages"]
    C --> I["gitee.com/taffish-org/&lt;app&gt;<br/>mirror"]
    F --> J["gitee.com/taffish-org/taffish-index<br/>mirror index"]
    I --> G
    J --> G
    K --> L["gitee.com/taffish-org/interface-catalog<br/>mirror"]
    L --> G
```

## 组织内仓库类型

### 核心仓库

| 仓库 | 角色 | 说明 |
| --- | --- | --- |
| `taffish/taffish` | 核心源码与发布仓库 | 维护 `taf`、`taffish` 和 `taffish-mcp` 的源码、[Reproducible Bioinformatics Skill](../../../skills/reproducible-bioinformatics/SKILL.md)、安装脚本、Shell 补全、Vim 文件、文档和平台包。 |
| `taffish/.github` | 组织首页仓库 | GitHub organization profile 和项目总览。 |

安装三个命令请从[主仓库](../../../README-CN.md#快速安装)开始。0.13.2 的两个平台包包含相同的 Skill 文件。[安装器](../../../install/README-CN.md#agent-skill)管理供本地客户端发现 Skill 的链接，保留客户端原有的 MCP 配置。

### 文档和展示仓库

| 仓库 | 角色 | 说明 |
| --- | --- | --- |
| `taffish/taffish-docs` | 公共文档仓库 | 面向公开用户、开发者和 taf-app 作者的文档站。 |
| `taffish/taffish.github.io` | Web Hub 源码仓库 | 从固定的索引提交和参数库快照构建静态站点。 |

本仓库里的 `docs/` 记录源码树相关的实现、规范和架构知识。它补充官网/用户文档，而不是替代它们。

### 索引仓库

| 仓库 | 角色 | 说明 |
| --- | --- | --- |
| `taffish/taffish-index` | 静态 App 索引 | 发布 `index/index.json`，供 `taf update` 下载。 |
| `taffish/interface-catalog` | 按版本保存的 App 参数描述 | 索引指定参数库 v2 清单时，`taf update` 校验该清单。客户端按需获取所选版本的 ZIP。 |

默认 index URL：

```text
https://raw.githubusercontent.com/taffish/taffish-index/main/index/index.json
```

index 是本地 `taf` 与远端 app 生态之间的目录层。`taf search`、`taf info` 和索引安装读取本地索引缓存。私有安装 `taf install --from .` 直接使用本地项目。

### app 仓库

每个 taf-app 应有独立仓库：

```text
taffish/<app-name>
```

默认 `taf new` 生成的 canonical repository URL：

```text
https://github.com/taffish/<app-name>
```

默认 container image：

```text
ghcr.io/taffish/<app-name>:<version>-r<release>
```

默认 command name：

```text
taf-<app-name>
```

默认 artifact name：

```text
taf-<app-name>-v<version>-r<release>
```

## app 仓库职责

使用 TAFFISH 0.13.0 及以上版本发布 App 时，仓库中应有 `taffish.toml`、清单声明的主文件
（通常为 `src/main.taf`）、`docs/help.md`、README 和 LICENSE。
使用 `taf publish` 预演或正式发布时，都需要在 `docs/interface.cwl` 中提供与该版本匹配、
状态为 `ready` 的 `help-v1` 参数描述。详见[项目发布要求](../../standards/zh-CN/taffish-project-spec.md)。

使用不可变的 Git 标签标识版本，`[repository].url` 应指向 GitHub 上的正式仓库。
索引通过标签发现版本。维护者可以选择是否创建 GitHub Release。

使用 Dockerfile 的 App 应在自己的仓库中维护 `build-image.yml`。
`taf new NAME --tool --docker` 会生成这个工作流。推送版本标签或手动触发后，
工作流读取 `[container]` 配置，构建镜像并推送到
`ghcr.io/taffish/<app>:<version>-r<release>`。索引由独立的工作流更新。

## 发布链路

当前 `taf publish` 的目标是 GitHub。

典型链路：

```text
taf new
  -> 生成 taf-app 项目骨架
taf check
  -> 校验项目和依赖
taf build（发布命令不要求预先构建）
  -> 生成本地启动脚本和冻结快照
taf publish --release --dry-run
  -> 检查项目、ready 参数描述、LICENSE 和 release.md
  -> 核对仓库、tag 和 Release 计划
taf publish --release --yes
  -> 确认发布提交、推送并建立 tag v<version>-r<release>
  -> 确认 GitHub Release 已创建
app image workflow（容器化 App）
  -> 构建并推送 GHCR 镜像
taffish-index workflow
  -> 读取 app metadata
  -> 更新 taffish-index
taf update
  -> 用户下载 index
taf install <app> <selector>
  -> 用户按索引获取指定版本源码并在本地构建命令
<command>-v<version-id>
  -> 运行最小示例并核对结果
```

复用 `taf info` 精简 JSON 中的[选择串](../../standards/zh-CN/hub-index-spec.md#version-id)前，先核对 `version_id`。例如，原始 ID 为 `v1.2.3-r1` 时传 `vv1.2.3-r1`。

`taf publish` 默认预演，只有传入 `--yes` 才执行发布。仅发布源码和 tag 时，两步都省略 `--release`。

其中 `taf publish` 不负责 GitHub 登录，也不负责 Gitee 镜像同步。认证、权限和镜像同步属于环境和平台治理问题。

更细的发布前检查、发布后验证和失败恢复流程见 [app 发布生命周期](app-release-lifecycle.md)。

## index 链路

`taffish-index` 是静态 JSON 索引仓库。它应只描述 canonical app 状态，不把镜像源伪装成 canonical 源。

核心原则：

1. index 中的 repository/source 默认指向 GitHub canonical URL。
2. 在用户配置中用 `[index].url` 指定索引镜像，用 `[[source.rewrite]]` 指定 App 源码镜像。
3. index schema 必须符合 `taffish.index/v1`。
4. index 可以被 GitHub raw、Gitee raw 或本地文件分发，但 schema 不变。
5. 各 App 工作流负责构建镜像。索引工作流核对已发布镜像的摘要和平台，记录各后端的测试结果。

GitHub 默认：

```text
https://raw.githubusercontent.com/taffish/taffish-index/main/index/index.json
```

China profile 默认：

```text
https://gitee.com/taffish-org/taffish-index/raw/main/index/index.json
```

[索引工作流](automation-pipelines.md#自动化二index-扫描与生成)每 4 小时检查一次。
如果上次发布报告距今不足 20 小时，定时任务会跳过更新。手动请求不受该间隔限制。
正式索引采用不可变发行标签。只有聚合任务可以提交并推送校验过的 `index/` 文件。

GitHub 的 Latest 标记和索引中的[默认安装版本](../../standards/zh-CN/hub-index-spec.md)各有用途。
包的 `latest` 为 `null` 时，请用完整版本 ID 选择已收录的版本。

## 自动化分工

TAFFISH 生态至少有四条相互独立的自动化：

| 自动化 | 所在位置 | 主要责任 |
| --- | --- | --- |
| app image build | `taffish/<app>/.github/workflows/build-image.yml` | 构建并推送该 app 的 GHCR 镜像。 |
| index build | `taffish/taffish-index/.github/workflows/build-index.yml` | 扫描 GitHub 组织，生成静态 JSON index。 |
| Web Hub | `taffish/taffish.github.io/.github/workflows/hub-pages.yml` | [定时检查并按需部署](automation-pipelines.md#自动化三web-hub-展示)，线上收据 `/build-receipt.json` 记录构建来源。 |
| Gitee mirror sync | 镜像维护流水线 | 同步 GitHub canonical 仓库到 `taffish-org`。 |

维护者在 [Hub 工作区](taffish-hub-architecture.md)使用 `hubctl` 检查上游来源并管理审查队列。
关闭条目不会发布 App。发布结果需按版本单独核实。

这些自动化必须保持职责隔离。app 构建失败不应破坏全局 index；网页部署失败不应影响 `taf update`；Gitee 镜像不应改写 canonical index；upstream 检测不应自动替维护者升级科学软件。

## Gitee 镜像层

Gitee 组织名是：

```text
taffish-org
```

它用于：

1. 镜像 `taffish/taffish`，方便下载安装脚本和二进制。
2. 镜像 `taffish/taffish-index`，方便 `taf update`。
3. 镜像 App 仓库和发行标签，供 `taf install` 获取源码。
4. 镜像 `taffish/interface-catalog`，确保在索引指定的提交下可获取 `catalog.json` 和所选版本的 `interface.zip`。

官方 Gitee 索引地址同时选定 Gitee 参数库站点。下方改写规则只作用于 App 源码。
[镜像验收](app-release-lifecycle.md#阶段十gitee-和中国镜像验证)还需单独核实已安装的参数描述。

Gitee 不改变 app 的 canonical identity。一个 app 即使从 Gitee clone，其 index record、repository URL 和 package 身份仍应以 GitHub `taffish/<app>` 为准。

source rewrite 示例：

```toml
[[source.rewrite]]
from = "https://github.com/taffish/"
to = "https://gitee.com/taffish-org/"
enabled = true
```

## GHCR 镜像命名

容器镜像默认位于：

```text
ghcr.io/taffish/<app-name>:<version>-r<release>
```

这和项目规范中的 `[container].image`、hub index 中的 `container.image`、运行时 container tag 应保持一致。

如果 app 仓库名和 image 名不同，必须在 `taffish.toml` 和 index 中明确记录，避免用户安装时出现 artifact 与 image 不一致。

## example 与正式 app 的命名

如果未来同时存在“正式专业版 app”和“复现实例 app”，建议用命名空间区分，而不是让 example 占用正式 command。

推荐原则：

| 类型 | repo | command | 说明 |
| --- | --- | --- | --- |
| 正式 app | `taffish/<name>` | `taf-<name>` | 可长期作为工具或流程依赖。 |
| example app | `taffish/example-<topic>` | `taf-example-<topic>` | 集成数据获取、参数和复现流程。 |

example app 可以依赖正式 app。这样论文案例、教学复现和生产使用不会混在同一个 package 身份里。

## 权限与治理建议

GitHub organization 应至少区分几类权限：

| 范围 | 建议权限 |
| --- | --- |
| `taffish/taffish` | 严格限制写权限，release 需要审核。 |
| `taffish-index` | 仅授予聚合任务工作流写权限，人工变更须经审查。 |
| app 仓库 | app maintainer 可写，核心维护者保留 admin。 |
| `.github` 和 docs | 核心维护者维护，避免首页信息漂移。 |
| GHCR packages | 与 app 仓库权限绑定，避免镜像被错误覆盖。 |

当 app 数量增加后，应考虑：

1. 用 GitHub teams 管理 app maintainer。
2. 用 branch protection 保护 `main`。
3. 用 tag protection 或 release workflow 避免覆盖已发布版本。
4. 用 automation 生成 index，避免手工编辑 JSON。
5. 用 bot token 或 GitHub App 管理 index 更新权限。

## 不属于 GitHub 组织架构的内容

以下内容不在本页定义：

1. `taffish.index/v1` 字段细节。
2. `taffish.toml` 字段细节。
3. 本地安装目录结构。
4. 具体 Common Lisp 函数如何实现 publish/install。
5. 每个 app 的科学有效性和参数质量。

这些内容分别由 standards、dev 文档和具体 app 审查承担。

## 维护检查清单

修改 GitHub/Gitee 组织架构时，应检查：

1. `taf new` 的默认 repository URL 是否仍正确。
2. `taf publish` 是否仍只面向 GitHub canonical 仓库。
3. `taf config init --china` 的 index URL 和 source rewrite 是否仍正确。
4. `taffish-index` 中是否仍使用 canonical GitHub source。
5. Gitee 镜像是否覆盖 `taffish`、`taffish-index`、`interface-catalog` 和 App 仓库，并保留索引指定的提交和文件。
6. GHCR image 命名是否与 app repo、version id 和 container tag 一致。
7. README、公开 docs、Hub 页面是否同步更新。
