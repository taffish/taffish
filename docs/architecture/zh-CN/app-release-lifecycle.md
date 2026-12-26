# app 发布生命周期

本页记录一个 TAFFISH app 从创建、验证、发布、索引、镜像到后续维护的完整生命周期。它描述的是维护者和自动化如何协作，不替代 `taf publish` 的源码实现，也不替代 app 项目格式、index schema 或容器运行时规范。

核心目标是让每个 app 版本都有清楚的身份：

```text
package version  ->  0.1.0
package release  ->  1
version id       ->  0.1.0-r1
git tag          ->  v0.1.0-r1
container image  ->  ghcr.io/taffish/<app>:0.1.0-r1
command artifact ->  taf-<app>-v0.1.0-r1
```

## 与其他文档的关系

| 文档 | 关注点 |
| --- | --- |
| [GitHub 组织架构](github-organization.md) | 仓库、组织、Gitee 镜像和权限拓扑。 |
| [自动化流水线架构](automation-pipelines.md) | app image、index、Web Hub、Gitee mirror、hubctl 的自动化分工。 |
| [taffish-hub 架构](taffish-hub-architecture.md) | 维护者本地工厂中的 app staging、update queue 和 archive。 |
| [TAFFISH 项目规范](../../standards/zh-CN/taffish-project-spec.md) | `taffish.toml`、目录结构、`docs/help.md` 等格式契约。 |
| [hub index 规范](../../standards/zh-CN/hub-index-spec.md) | app 发布后进入 index 的机器可读记录。 |

本页把这些内容串成“什么时候该做什么”的生命周期。

## 生命周期状态

一个 app 版本可以处于以下状态：

| 状态 | 代表产物 | 说明 |
| --- | --- | --- |
| 草稿 | 本地 app 工作树 | 通过本地检查后，可用 `taf install --from .` 私有安装草稿。此路径不查询索引，也不自动安装依赖。 |
| 已校验 | `taf check` 通过 | 元数据、主 `.taf`、帮助文档、依赖和容器声明满足基本契约。 |
| 已构建 | `target/` 产物 | 本地 command wrapper 已生成；容器化 app 可额外构建本地镜像。 |
| 已发布源码 | GitHub commit、tag、可选的 Release | canonical source ref 已存在，index 可以引用。 |
| 已发布镜像 | GHCR image | 容器化 app 的 OCI image 已推送，并应设为 public。 |
| 已索引 | `taffish-index/index/*.json` | 用户执行 `taf update` 后能发现该版本。 |
| 已镜像 | Gitee 仓库镜像 | China profile 可获取索引、App 源码和索引指定的参数库文件。 |
| 已验证安装 | `taf install` 和 `taf which` | 核对已安装版本、来源和启动器是否与目标版本一致。 |
| 已验证运行 | 输出与退出状态 | 用带版本的命令运行代表性示例，确认结果符合预期。 |
| 维护中 | `hubctl` / 新 release | 后续 upstream 更新、包装修复或文档修订。 |
| 已归档 | `apps-archive/` snapshot | 发布版本在 hub 工作区中保留人工归档快照。 |

这些状态不是都由一个命令推进。TAFFISH 的设计刻意把“本地校验”“GitHub 发布”“GHCR 构建”“index 扫描”“镜像同步”拆开，让失败可以局部处理。

## 总体流程

```mermaid
flowchart TD
    A["local draft<br/>taf new / edit"] --> B["local validation<br/>taf check / taf run"]
    B --> C["optional local build<br/>taf build / taf build --all"]
    B --> P["preview<br/>taf publish --release --dry-run"]
    C --> P
    P --> D["publish source<br/>taf publish --release --yes"]
    D --> E["GitHub tag<br/>v&lt;version&gt;-r&lt;release&gt;"]
    E -->|containerized apps| F["app image workflow<br/>GHCR image"]
    E -->|next eligible scan| G["index workflow<br/>taffish-index"]
    F --> H["post-publish checks"]
    G --> H
    H --> I["install exact version<br/>taf update / taf install / taf which"]
    I --> R["run versioned command<br/>check output and exit status"]
    R --> J["mirror path<br/>Gitee profile validation"]
    J -->|catalog binding| M["verify installed description<br/>site, commit and digest"]
    K["hubctl maintenance checks"] -->|queue updates enabled| L["maintenance queue<br/>update/updates.md"]
    L --> A
```

## 阶段一：创建 app 草稿

app 通常由 `taf new` 创建：

```sh
taf new my-tool --tool --docker
```

或创建 flow：

```sh
taf new my-flow --flow
```

典型 app 结构：

```text
my-tool/
  taffish.toml
  src/main.taf
  docs/help.md
  docs/interface.cwl
  README.md
  LICENSE
  .gitignore
  release.md
  target/.gitkeep
  docker/Dockerfile
  .github/workflows/build-image.yml
```

发布前参照 [`help-v1` 示例](../../../test/taf-project/interface-v1.cwl)用英文填写生成的 `docs/interface.cwl` 模板。`docs/help.md` 继续提供简短的终端帮助。新项目的 Git 仓库保留 `target/.gitkeep`。本地生成的 wrapper 和冻结快照供开发测试，用户运行 `taf install` 时从发布源码构建。

其中 `release.md` 是本地发布草稿，会被 `.gitignore` 忽略。它不是 app 源码的一部分，但 `taf publish --release` 会读取它。

新建后应立即确认：

1. `[package].name` 是最终 package 名，不要后续频繁改名。
2. 发布时将 `[repository].url` 指向规范的 GitHub 仓库。本地开发可以使用其他 Git 托管服务，镜像地址另行配置。
3. `[command].name` 以 `taf-` 开头。
4. 公开 Hub app 应补 `[meta]`，用于发现和分类。
5. tool app 尽量补 `[upstream]`，记录被包装软件来源、版本、上游开源协议/许可证、citation/DOI/PMID 和 source。
6. flow app 明确依赖哪些 taf app，不把外部科学依赖藏在文档里。

## 阶段二：补齐元数据和科学上下文

发布 app 不只是把 `.taf` 放进仓库。维护者应把这些信息整理到项目中：

| 内容 | 位置 | 作用 |
| --- | --- | --- |
| app 身份 | `[package]` | 决定 version id、tag、index 记录和用户安装目标。 |
| canonical 仓库 | `[repository].url` | index 记录的 source identity。 |
| 命令入口 | `[command].name` / `[package].main` | 分别指定安装后的命令名和 TAF 入口文件。 |
| 运行能力声明 | `[runtime]` | 描述项目设计时是否支持管道和命令模式。封装的实际行为由 TAF 源码和调用方式决定。 |
| 发现元数据 | `[meta]` | 记录 domain、category、summary 和搜索关键词。 |
| 容器声明 | `[container]` | 决定 image、Dockerfile 和构建平台。 |
| 平台约束 | `[platform]` | 记录 OS、arch、container requirement、资源需求。 |
| 上游来源 | `[upstream]` | 记录原始生信工具、版本、主页、发布页、上游已有镜像、论文归属和上游开源协议/许可证。 |
| 帮助文档 | `docs/help.md` | 供 `taf check`、Hub 和用户理解 app。 |
| 发布说明 | `release.md` | 供 publish message 和 GitHub Release notes 使用。 |

`[meta]` 是发现元数据，帮助 Hub/index 搜索和展示，但本地命令不应该强制要求。

`[upstream]` 对 tool wrapper 尤其重要。它不只是展示字段，也支撑 `hubctl`
后续做 upstream 版本检测，并让 index 消费端能展示上游 license 和学术归属信息。
`[upstream].license` 不同于 `[package].license`：前者属于被包装的上游项目，
后者属于 TAFFISH wrapper 项目。对于学术型工具，优先写入经过确认的
`citation`、`doi` 和 `pmid` 字段，不要只把论文信息藏在 prose 中。缺少
upstream 元数据的 app 仍然可以发布，但生态维护成本会更高。

## 阶段三：本地校验

发布前必须先让项目通过：

```sh
taf check
```

`taf check` 的意义不是测试科学结果，而是确认 app 符合 TAFFISH 生态契约。它至少应覆盖：

1. `taffish.toml` 必需字段存在且类型正确。
2. `[repository].url` 标明项目仓库，发布时须为规范的 GitHub URL。
3. `[package].version` 和 `[package].release` 能形成合法 version id。
4. `[package].main` 指向存在的 `.taf` 文件。
5. `docs/help.md` 存在。
6. `[command].name` 合法。
7. 容器化 app 的 `[container].image` tag 与 version id 一致。
8. 容器化 app 的主 `.taf` 文件引用同一个 image。
9. 容器化 app 声明了合法 `[smoke]` 元数据。
10. Flow 声明了引用的每个命令及显式指定的依赖版本。若用 `taf build` 同步 `[dependencies]`，应核对 `taffish.toml` 改动并重新运行 `taf check`。
11. 存在参数描述时，内容须与项目相符，profile 只接受 `help-v1`。缺文件或合法模板可通过本地检查。发布时必须有匹配的 `ready` 描述。

维护者还应运行最小本地 smoke test：

```sh
taf run -- --help
```

或使用该 app 真实需要的最小输入数据运行一次。`taf check` 不能替代科学有效性检查。

## 阶段四：本地构建

普通构建：

```sh
taf build
```

这会生成本地 command wrapper，典型产物是：

```text
target/taf-<app>-v<version>-r<release>
target/.taf-<app>-v<version>-r<release>/
```

命令包装脚本使用冻结的源码快照。内部文件 `.taf-build.json` 记录源码和脚本的摘要。
`taf build` 报告 `up-to-date` 时，包装脚本和快照保持不变。源码发生变化，或快照中
有文件缺失、损坏或多出时，会触发事务式重建。

对于 Flow，`taf build` 会在**检查缓存之前**同步 `taffish.toml` 中的 `[dependencies]`。
因此，即使结果为 `up-to-date`，这个区段也可能已被重写，区段内的注释可能丢失。
发布前请核对清单改动并重新运行 `taf check`。详见[命令构建机制](../../dev/zh-CN/taf-core/project-build.md)。

容器化 app 如果需要本地试运行镜像，应显式构建 image：

```sh
taf build --image --backend docker
```

或一次构建 command 与 image：

```sh
taf build --all --backend docker
```

`taf publish` 发布 App 源码，无需预先构建命令，也不要求存在 `target/` 目录。Hub 维护者仍须完成相应发布验收要求的本地构建。
保留模板中的 `target/.gitkeep`，生成的脚本和快照不提交。旧 App 应先[检查 Git 会收录哪些文件](../../dev/zh-CN/taf-core/project-publish.md#作用)。

如果希望在创建发布提交前顺便构建本地命令，可加 `--build`，续跑时也要保留该选项。
发布身份建立后，TAFFISH 会核对该身份并跳过重建。GHCR 镜像由 App 仓库的 GitHub Actions 工作流另行构建和发布。

## 阶段五：发布前 dry-run

`taf publish` 默认预演，传入 `--yes` 才执行发布。下例用 `--release` 请求创建 GitHub Release。省略 `--release` 时仅发布源码和 tag。

准备 GitHub Release 时，先编辑 `release.md`。将首行的 `# TODO: release summary` 占位符替换为发布摘要。整个文件会成为 Release 说明。

先运行：

```sh
taf publish --release --dry-run
```

dry-run 应检查：

1. 目标 repository 是否正确。
2. 目标 tag 是否为 `v<version>-r<release>`。
3. 已存在的本地/远端对象是否与发布意图一致；冲突是否被明确报告。
4. Release 渠道是否正确：默认/`--latest`、`--pre` 或 `--no-latest`；版本大小不是发布门槛。
5. 是否会创建 GitHub Release。
6. 计划执行的 git/gh 命令是否符合预期。

如果需要新建公开的远端仓库，在预演和确认发布两个步骤中都加上 `--create-repo --public`。两个步骤的渠道和 `--build` 等选项也要保持一致。

早期官方 Hub 推荐 public app 仓库。私有 app 可以用于内部测试，但不应进入公开 index。

## 阶段六：发布 canonical source

正式发布：

```sh
taf publish --release --yes
```

发布过程是有序的 inspect/ensure 状态机：

1. 核对项目身份、就绪的 interface、许可证和请求发布的 Release 说明，预检查 Git 会收录的项目身份文件与描述文件。
2. 预检远端仓库。通过后先保存发布意图，再按需在本地构建 wrapper。
3. 复用匹配的本地提交，或暂存源码并创建提交。从该提交读取 `taffish.toml` 和 `docs/interface.cwl`，复核两者身份及描述的就绪状态。
4. 按请求设置仓库与保护策略，推送已验证的提交，核对本地与远端标签，按所选渠道创建可选的 GitHub Release。

从 0.13.2 起，首次仓库预检失败不会新建事务。请先核实访问权限。
若确认仓库不存在且此前没有事务记录，可补上 `--create-repo` 重新预演。

续跑[已有事务](../../dev/zh-CN/taf-core/project-publish.md#publish-journal)时，即使记录来自旧版，
也须沿用原选项。TAFFISH 会重新检查 Git/GitHub，
只继续缺失阶段。已经匹配的完整发布会成为成功 no-op；commit、tag、repository policy
或 Release 身份冲突时会停止，不 force、不覆盖。

`taf publish` 不负责 GitHub 登录。维护者应提前配置 SSH key、git credential helper 或 GitHub CLI auth。

`taf publish` 也不负责 Gitee 镜像同步。Gitee 是读取路径和镜像路径，不是 canonical publish target。

## 阶段七：发布容器镜像

对于采用模板镜像工作流的 App，推送发布 tag 会触发以下工作流。

```text
.github/workflows/build-image.yml
```

这个 workflow 读取 `taffish.toml` 中的 `[container]`：

```toml
[container]
image = "ghcr.io/taffish/my-tool:0.1.0-r1"
dockerfile = "docker/Dockerfile"
build_platforms = "linux/amd64,linux/arm64"
```

镜像发布后必须检查：

1. workflow 是否成功。
2. GHCR package 是否属于 `taffish` 组织。
3. GHCR package visibility 是否为 public。
4. image tag 是否存在。
5. image tag 是否与 `taffish.toml` 和 `.taf` container tag 一致。
6. 用户运行机器是否能访问该 registry。

镜像构建失败时，保留已发布的标签。如果需要修复 Dockerfile 或包装逻辑，则增加 `release` 并发布新的 Git 标签，例如从 `v0.1.0-r1` 到 `v0.1.0-r2`。

## 阶段八：进入 index

[索引工作流](https://github.com/taffish/taffish-index/blob/main/.github/workflows/build-index.yml)
在定时或手动更新 App 索引时扫描 GitHub 的 `taffish` 组织。推送 App 标签不会立即触发扫描。
生产索引只收录不可变的发布标签。逐个版本核对以下条件。

1. 仓库根目录存在 `taffish.toml`。
2. 必需字段合法。
3. `[repository].url` 指向当前 GitHub 仓库。
4. `[package].main` 文件存在。
5. `docs/help.md` 存在。
6. release tag 格式为 `v<version>-r<release>`。
7. 容器字段、依赖字段、平台字段能被 index builder 正确解析。
8. release 源码 commit 可以被记录为 `source.commit`。
9. 对于容器化 App，镜像检查记录了摘要和平台信息，所有必选后端均通过声明的 `[smoke]` 检查。报告单列非必选后端的失败项。

聚合阶段发布的静态索引包括以下文件。

```text
index/index.json
index/packages/<package>.json
index/commands/<command>.json
```

在 `index/index.json` 中核对具体版本、`source.commit` 以及适用的镜像摘要、平台和
smoke 结果。新版本检查失败时，旧版本仍可能保留在索引中。若找不到目标版本，查看
工作流日志和 `index/reports/latest.json`，排查发现或验证阶段的错误。

## 阶段九：用户路径验证

验收时指定含 `-rN` 的完整版本。GitHub Latest、[索引推荐版本](../../standards/zh-CN/hub-index-spec.md)和本地无版本别名可能指向不同版本。索引中的包也可能暂无默认推荐（`"latest": null`）。

使用干净的测试环境，将所选用户 home 的 `bin/` 放在 `PATH` 首位。将下例的 `my-tool` 和 `0.1.0-r1` 换成实际发布的包名和版本 ID。

```sh
taf update
taf search my-tool
taf info my-tool 0.1.0-r1
taf install --dry-run my-tool 0.1.0-r1
taf install my-tool 0.1.0-r1
taf which --json taf-my-tool-v0.1.0-r1
```

核对 `version_id`、`launcher_file` 和 `source_commit` 是否与目标版本一致。索引提供 `source.commit` 时，安装器会在构建前校验 Git `HEAD` 和工作区是否干净。

通过索引安装 Flow 时，还应核对自动安装的依赖版本。

```sh
taf install my-flow 0.1.0-r1
taf list
```

运行需要单独验证。如果工具支持 `--help`，可先检查带版本的启动器。

```sh
taf-my-tool-v0.1.0-r1 -- --help
```

随后用同一条带版本的命令运行有代表性的最小输入，核对退出状态和预期输出。容器化 App 还要检查镜像仓库可达性，记录实际运行示例的后端。`taf run --backend docker -- --help` 等开发命令另行验证本地工作树。

## 阶段十：Gitee 和中国镜像验证

Gitee 组织名是：

```text
taffish-org
```

镜像侧需要同步：

1. `taffish/taffish`。
2. `taffish/taffish-index`。
3. 对应的 App 仓库和发行标签。
4. 若索引包含 `interface_source`，确保 `taffish/interface-catalog` 镜像包含该字段指定的提交，并能按该提交读取 `catalog.json` 和所选版本的 `interface.zip`。

中国 profile 通过配置改变读取路径：

```toml
[index]
url = "https://gitee.com/taffish-org/taffish-index/raw/main/index/index.json"

[[source.rewrite]]
from = "https://github.com/taffish/"
to = "https://gitee.com/taffish-org/"
enabled = true
```

另用空白测试 home，确保 `TAFFISH_CONFIG` 和 `TAFFISH_INDEX_URL` 没有覆盖配置。按 `taf which --json` 返回的 `metadata_file` 路径查看 `install.json`。核对 `resolved_source_url` 是否走镜像，`source_commit` 是否与原发布版本一致。

```sh
taf config init --china
taf update
taf install my-tool 0.1.0-r1
taf which --json taf-my-tool-v0.1.0-r1
```

官方 Gitee 索引地址同时选定 Gitee 参数库站点。`[[source.rewrite]]` 只改写 App 源码地址。
索引格式、包身份和 GitHub 来源记录保持不变。

**单独验证参数描述。** 索引更新成功时，参数库清单仍可能下载失败。App 安装成功也不能证明描述已启用。

1. 选择索引中 `interface.source = "catalog"` 的完整版本。若上例不符合条件，在另一个空白测试 home 中换用符合条件的版本重复上述步骤。检查 `taf update` 是否报告清单错误。
2. 在 `taf which APP SELECTOR --json` 输出中确认 `interface.status` 为 `ready`、`interface.source` 为 `catalog`。将 `interface.sha256` 与索引中该版本的 `interface.members["interface.cwl"].sha256` 比对。复用 `taf info` 精简 JSON 中的[选择串](../../standards/zh-CN/hub-index-spec.md#version-id)前，先核对 `version_id`。例如，原始 ID 为 `v1.2.3-r1` 时传 `vv1.2.3-r1`。
3. 在 `install_root` 下按 `interfaces/current.json` 找到[当前启用的一代](../../standards/zh-CN/install-metadata-spec.md#可选参数资料)。核对其 `provenance.json` 中的 `catalog.site` 为 `gitee`，`catalog.commit` 与索引的 `interface_source.commit` 相同。

容器镜像是另一条链路。中国 mirror profile 不会自动把 GHCR 改写成其他 registry。需要中国用户运行容器化 app 时，仍应确认运行机器能拉取对应 OCI image。

## 阶段十一：归档和维护

在 `taffish-hub` 工作区中，发布后的 app 可以人工复制到：

```text
apps-archive/
```

发布版本仍以 Git 标签为准。维护者可用本地快照进行比较、迁移和批量审查。

在 Hub 工作区根目录，维护者可以预览全量检查，保持队列不变。

```sh
hubctl/target/hubctl check --all --no-write
```

在该工作区的 App 项目目录中，使用已安装到 `PATH` 的 `hubctl` 预览单个 App 的检查。

```sh
hubctl check --no-write
```

未指定 `--no-write` 时，`hubctl check --all` 可能更新 `update/updates.md`。
支持发布跟踪的版本还可以记录已核实的发布结果。`hubctl check --finish` 只适用于
尚未登记为候选的单个 App 队列项。对已登记的候选，按所用版本的 `hubctl` 手册核对发布证据。
仅凭队列中的完成标记无法确认发布。这些检查都不会发布 App。

## 版本推进规则

增加 `release` 的情况：

1. TAFFISH 包装逻辑修复。
2. Dockerfile 修复。
3. `docs/help.md` 修复。
4. `taffish.toml` 元数据修复。
5. 上游软件版本不变，但 app 打包方式变化。
6. GHCR image 需要重新发布，且不应覆盖旧 tag。

增加 `version` 的情况：

1. 上游软件版本变化。
2. flow 的主要科学流程或默认行为变化。
3. app 对用户可见的功能语义发生变化。
4. 需要让用户明确选择新行为，而不是透明替换旧行为。

不要覆盖已经发布的 tag。发布后发现问题，应发布新的 `release`。

## 失败恢复原则

| 失败点 | 处理方式 |
| --- | --- |
| `taf check` 失败 | 修复本地项目后重新检查，不发布。 |
| dry-run 发现仓库或 tag 错误 | 修正 `taffish.toml` 或发布参数，不创建 tag。 |
| `taf publish` 中断 | 恢复网络后重新运行完全相同的命令；匹配阶段会自动跳过。 |
| publish 报告 conflict | 检查错误中的本地/远端身份，不 force、不覆盖已有不可变对象。 |
| tag 已推送但 GitHub Release 缺失 | 重跑同一条 `taf publish --release --yes ...`，只补齐缺失 Release。 |
| GHCR 构建失败 | 修复 Dockerfile 或元数据，增加 `release` 后重新发布。 |
| GHCR package 不是 public | 调整 package visibility，不需要改 app source。 |
| 索引未收录目标版本 | 核对扫描范围和报告。若需修复 App 源码，再发布新的 release。 |
| Gitee mirror 落后 | 同步 mirror，不改 canonical index。 |
| 用户安装失败 | 区分 index 下载、source clone、build、container pull、runtime 五类问题。 |

最重要的规则是：已经公开的 Git tag 和 image tag 视为不可变。如果需要修复，就推进 `release`，不要覆盖历史。

## 发布前检查清单

- [ ] `taffish.toml` 中 `name`、`version`、`release`、`repository.url` 正确。
- [ ] `command.name` 以 `taf-` 开头。
- [ ] `taf check` 可解析 `[package].main` 声明的入口文件，通常为 `src/main.taf`。
- [ ] `docs/help.md` 已更新。
- [ ] 工具和 Flow 的待发布提交均须包含有效的 `docs/interface.cwl`，profile 为 `help-v1`、状态为 `ready`，与项目的包名、命令、仓库及含 `-rN` 的完整版本匹配。允许部分覆盖。[App 参数描述](../../standards/zh-CN/taffish-project-spec.md#app-参数描述)
- [ ] `LICENSE` 不是空文件或模板占位文件。
- [ ] 如果准备进入官方 index，已补 `[meta]` 供公开 Hub 发现和分类。
- [ ] 如果包装第三方生信软件，已补 `[upstream]`，包括已知的上游 license 和 citation/DOI/PMID。
- [ ] 如果是容器化 app，`[container].image` tag 等于 `<version>-r<release>`。
- [ ] 如果是容器化 app，`[smoke]` 声明了最小 executable 和/或 command 检查。
- [ ] 如果是容器化 app，本地 `taf build --image --backend ...` 和 `taf run --backend ...` 使用一致后端。
- [ ] 如果是 flow app，dependencies 与实际引用一致。
- [ ] `taf run` 或真实最小用例通过。
- [ ] 需要本地构建验收时，`taf build` 或 `taf build --all` 通过。
- [ ] 创建 GitHub Release 时，已整理 `release.md` 首行和发布说明。
- [ ] 预演结果符合发布意图。创建 GitHub Release 用 `taf publish --release --dry-run`，仅发布源码和 tag 用 `taf publish --dry-run`。

## 发布后检查清单

- [ ] GitHub repository 存在且位于 `taffish/<app>`。
- [ ] Git tag `v<version>-r<release>` 存在。
- [ ] 若请求创建 GitHub Release，发布说明和渠道正确。
- [ ] 如果是容器化 app，`build-image.yml` 成功。
- [ ] 如果是容器化 app，GHCR package 为 public。
- [ ] 如果是容器化 app，index 自动化记录了 digest/platform 元数据和 smoke 状态。
- [ ] index record 为 release tag 记录了 `source.commit`。
- [ ] `taffish-index` workflow 成功。
- [ ] `index/index.json` 中存在该 package/version。
- [ ] 核对 Pages 部署和 `/build-receipt.json`，确认 `taffish.github.io` 已展示该版本。
- [ ] `taf update` 后，`taf search <app>` 能找到包，`taf info <app> <selector>` 能查到本次发布版本。
- [ ] `taf install --dry-run <app> <selector>` 预览的目标正确。
- [ ] `taf install <app> <selector>` 成功，`taf which --json <app> <selector>` 显示预期的启动器和来源提交。
- [ ] 用带版本的命令运行代表性输入，输出和退出状态符合预期。
- [ ] Gitee mirror 同步完成。
- [ ] China profile 下 `taf update` 和 `taf install` 可用。
- [ ] 用一个 `catalog` 来源的版本验证 Gitee 参数库清单、ZIP 和已启用的描述。
