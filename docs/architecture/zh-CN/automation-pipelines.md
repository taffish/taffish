# 自动化流水线架构

各 App 仓库负责构建所需的容器镜像。`taffish-index` 检查发行版，为 `taf` 和 Web Hub
发布静态索引。Gitee 提供仓库镜像。维护者在本地用 `hubctl` 审查更新。

本页说明各组件如何配合。具体字段和选项见相应工作流、[项目规范](../../standards/zh-CN/taffish-project-spec.md)
和[索引规范](../../standards/zh-CN/hub-index-spec.md)。

## 当前状态

| 任务 | 负责方 | 触发方式和结果 |
| --- | --- | --- |
| App 镜像 | 各 App 仓库 | `taf new NAME --tool --docker` 生成 `.github/workflows/build-image.yml`。推送版本标签或手动触发即可启动构建。 |
| 索引 | `taffish-index` | 定时检查或手动请求可启动更新。只有聚合任务有权发布变更。 |
| Web Hub | `taffish.github.io` | 构建时核验索引和参数描述，符合发布条件后部署到 GitHub Pages。 |
| 更新审查 | Hub 维护者 | `hubctl` 检查上游来源并协助维护队列。全量检查可能改变队列记录。 |

维护者负责审查迁移、许可证、测试结果和科学有效性，决定是否发布并归档源码。

## 总体数据流

```mermaid
flowchart TD
    A["maintainer<br/>taf new / edit / taf check"] --> B["taf publish --yes<br/>commit + tag + push"]
    B --> C["taffish/&lt;app&gt;<br/>canonical app repository"]
    C --> D["app image workflow<br/>build-image.yml"]
    D --> E["GHCR image<br/>ghcr.io/taffish/&lt;app&gt;:&lt;version&gt;-r&lt;release&gt;"]
    C --> F["index workflow<br/>taffish-index build-index.yml"]
    F --> G["taffish-index<br/>index/index.json"]
    G --> H["taf update/search/info/install"]
    G -.->|interface_source| N["taffish/interface-catalog<br/>pinned manifest and ZIPs"]
    N --> H
    G --> O["Web Hub build<br/>hub-pages.yml"]
    N --> O
    O -->|validated update| I["taffish.github.io<br/>GitHub Pages"]
    C --> J["Gitee mirror<br/>taffish-org/&lt;app&gt;"]
    G --> K["Gitee mirror<br/>taffish-org/taffish-index"]
    N --> P["Gitee mirror<br/>taffish-org/interface-catalog"]
    L["hubctl<br/>update review"] --> M["update/updates.md<br/>maintainer queue"]
```

箭头表示数据依赖。推送 App 标签不会直接触发索引更新。

## 自动化一：app 镜像发布

app 镜像发布属于每个 taf-app 仓库自己的职责，不属于 `taffish-index`，也不属于 `taffish.github.io`。

典型位置：

```text
taffish/<app>/
  taffish.toml
  docker/Dockerfile
  .github/workflows/build-image.yml
```

将 `NAME` 换成 App 名称，运行 `taf new NAME --tool --docker`。生成的工作流按以下步骤构建镜像。

1. 在 push tag `v*` 或手动 `workflow_dispatch` 时运行。
2. checkout 触发 workflow 的 ref；手动恢复时也可以显式传入 `source_ref`。
3. 用 Python `tomllib` 读取并校验 package version/release，以及
   `[container].image`、`[container].dockerfile` 和
   `[container].build_platforms`。
4. 要求源码 tag、镜像 tag 和声明的 `<version>-r<release>` 身份一致。
5. 在 GitHub-hosted 原生 runner 上独立构建声明平台：`linux/amd64` 使用
   `ubuntu-24.04`，`linux/arm64` 使用 `ubuntu-24.04-arm`。
6. 每个架构使用独立 Buildx cache scope，以及绑定源码 commit 的临时镜像。
7. 只有同一源码 commit 的全部声明平台镜像都可用时，才发布最终 manifest。
8. 发布后校验最终 manifest 精确包含声明平台；BuildKit attestation 产生的
   `unknown/unknown` entry 不计为运行平台。

`build_platforms` 是发布契约，不是 best-effort 偏好。任一声明架构失败都会使 workflow
失败；模板不会回退到 QEMU，也不会发布不完整 manifest。手动 `workflow_dispatch`
支持 `source_ref` 和 `platforms` 子集，因此可以只重建失败架构，而不重复构建已成功架构。
manifest 阶段仍要求同一源码 commit 的所有声明架构镜像存在，因此恢复过程不会静默复用
陈旧产物。

默认生成模板只支持原生 `linux/amd64` 和 `linux/arm64`。声明 arm64 并不证明上游软件
或其依赖天然支持 arm64；app 维护者仍需单独验证。GitHub-hosted runner 的可用性和计费
也可能按 GitHub 当前政策在 public/private 仓库间不同。

app image workflow 可以运行仓库内的 smoke 检查，但公开 package index 的最终接纳/拒绝应属于
index builder，因为它能检查最终已发布镜像的 digest/platform 集合。

所需权限：

```yaml
permissions:
  contents: read
  packages: write
```

镜像 tag 应与 TAFFISH version id 一致：

```text
ghcr.io/taffish/<app>:<version>-r<release>
```

app workflow 不应做这些事：

1. 不手工编辑 `taffish-index`。
2. 不生成全局 index。
3. 不同步 Gitee。
4. 不覆盖已发布 tag。
5. 不把 `latest` 当成正式 app 引用。

TAFFISH 升级不会自动改写已经提交到现有 app 仓库的 workflow。已有 app 迁移到新版生成
workflow，必须作为独立、经过审查的维护变更处理。

## 自动化二：index 扫描与生成

[索引工作流](https://github.com/taffish/taffish-index/blob/main/.github/workflows/build-index.yml)
每 **4 小时**检查一次。计时从 `main` 上最近一次修改 `index/reports/latest.json`
的提交开始。如果距该次发布不足 **20 小时**，定时任务会跳过 App 处理和参数库校验。
因此，工作流成功也可能没有更新索引。

手动运行不受时间间隔限制。保留默认值即可进行常规更新，也可选择下列互斥选项中的一项。

| 输入 | 作用 |
| --- | --- |
| `catalog_only=true` | 仅校验参数库，跳过 App 扫描和索引发布。校验本身不会更新参数库指针。 |
| `backfill_limit` | 填写 1–50，限制本批次为补齐检查证据而额外选取的历史版本数。 |
| `retry_failed=true` | 仅重试与当前输入精确匹配的失败或未检查记录。 |

生产工作流通过 `scripts/index-phase.lisp` 分四个阶段构建索引。

1. `plan` 扫描 `taffish` 组织中的不可变发行标签。默认分支快照不进入正式索引。
2. `inspect` 按计划核对已发布容器镜像的摘要和平台。
3. `smoke` 分别记录 Docker、Podman 和 Apptainer 的检查结果。镜像由 App 仓库提供。
4. `aggregate` 汇总并校验结果。只有该任务获得 `contents: write` 权限，可将 `index/` 下的改动提交并推送到 `main`。

计划没有容器任务时，规划任务会生成空结果，工作流仍会校验聚合产物。
完整流程见[索引仓库说明](https://github.com/taffish/taffish-index/blob/main/README.cn.md)。

索引记录每个发行标签对应的源码提交。存在 `source.commit` 时，`taf install` 会在构建命令前
核对实际取得的源码提交。从镜像仓库获取源码时也会做这项检查。

## 自动化三：Web Hub 展示

Web Hub 在构建时固定 `taffish-index` 提交和索引指定的 `interface-catalog` 快照，逐版核验参数描述。
浏览器使用已部署的静态页面和数据。新收录的版本要等网站重新构建并部署后才会显示。

`.github/workflows/hub-pages.yml` 在推送到 `main` 和向该分支提交 PR 时运行检查，手动运行默认只校验。
正式仓库启用 `HUB_PAGES_ENABLED=true` 后，定时任务每小时第 43 分钟（UTC）比对索引和线上
`/build-receipt.json`。仅生成时间变化时可沿用原构建。只有 `main` 上通过校验且需要更新的站点才能部署。

网页与 CLI 显示不一致时，先核对最近一次成功的 Pages 部署和线上收据中的 `index_commit`、
`interface_source.commit`，再对照 CLI 的索引地址、本地缓存和完整版本 ID。`taf update` 独立刷新本地索引。

## 自动化四：Gitee 镜像同步

Gitee 组织名是：

```text
taffish-org
```

它是中国用户的读取和安装优化层，不是 canonical 发布源。镜像同步可以是人工脚本、Gitee 仓库镜像功能，也可以是单独的 GitHub Actions。无论采用哪种方式，都应保持这些原则：

1. GitHub `taffish` 仍是 canonical identity。
2. Gitee `taffish-org` 同步仓库、标签、索引，以及索引指定的 `interface-catalog` 提交、`catalog.json` 和各版本所需的 `interface.zip`。
3. index 中的 source record 不应被改写成 Gitee。
4. 官方 Gitee 索引地址同时选定 Gitee 参数库站点。`[[source.rewrite]]` 只改写 App 源码地址。
5. `taf publish` 仍只面向 GitHub，不直接发布到 Gitee。

中国 profile 的典型配置是：

```toml
[index]
url = "https://gitee.com/taffish-org/taffish-index/raw/main/index/index.json"

[[source.rewrite]]
from = "https://github.com/taffish/"
to = "https://gitee.com/taffish-org/"
enabled = true
```

GitHub Actions workflow 文件即使被镜像到 Gitee，也不意味着 Gitee 会按 GitHub Actions 语义执行它们。镜像层应被当成分发路径，而不是第二套 canonical CI/CD。

容器 registry 也应单独考虑。`source.rewrite` 只重写 app 仓库 clone URL，不会自动把 `ghcr.io/taffish/<app>` 改写到其他 registry。如果某些用户无法访问 GHCR，需要 app 自己发布可访问的镜像来源，或未来扩展容器镜像 rewrite 机制。

## 维护者自动化：hubctl

Hub 维护者用 `hubctl` 检查上游来源，管理 `update/updates.md`。
全量检查 `hubctl check --all` 可以写入队列。支持发布核对的版本还可记录已登记候选的核对结果。
仅凭条目已关闭，无法确认 App 已经发布。

在 **Hub 工作区根目录** 使用本地构建的程序预览单个 App 时，将示例路径换成目标项目目录。

```sh
hubctl/target/hubctl check --app-root repos/apps/bio/tools/augustus --no-write
```

进入该 App 目录后，如果 `hubctl` 已加入 `PATH`，可直接运行 `hubctl check --no-write`。
详见 [Hub 工作区和队列](taffish-hub-architecture.md)及所用版本附带的 `hubctl/README.md`。
App 变更仍需维护者审查并另行发布。

## 推荐触发矩阵

| 自动化 | 所在仓库 | 触发方式 | 写入对象 | 失败影响 |
| --- | --- | --- | --- | --- |
| app image build | `taffish/<app>` | tag push `v*` / 手动 | GHCR package | 影响该 app 的容器运行。 |
| index build | `taffish/taffish-index` | 定时检查更新间隔或手动触发 | `index/` JSON 文件 | 影响 app 发现、搜索和安装元数据更新。 |
| Web Hub | `taffish.github.io` | 每小时检查、推送到 `main`、PR 或手动运行 | 通过发布检查后更新 GitHub Pages | 只影响网页展示。 |
| Gitee mirror sync | 镜像维护流水线 | 定时或手动 | `gitee.com/taffish-org/*` | 只影响中国镜像访问路径。 |
| 更新审查 | 本地 `taffish-hub` | 维护者发起 | `update/updates.md` | 只影响维护者更新队列。 |

## 为什么要拆成多条自动化

拆分不是为了复杂，而是为了隔离责任：

1. app 镜像构建可能很慢、很贵、很容易受上游编译问题影响，不应阻塞全局 index。
2. index 生成应该轻量、可重复、可人工重跑，不应拥有所有 app 的构建权限。
3. Web Hub 是展示层，失败时不应影响 CLI 使用。
4. Gitee 镜像是访问优化层，不能改变 canonical 元数据。
5. upstream 检测是维护者提醒，不应自动替维护者改科学软件版本。

这个设计也让早期单人维护可以逐步扩展成多人维护：每个 app 可以有自己的 maintainer，而 `taffish-index` 和组织级治理仍由核心维护者控制。

## 发布顺序建议

正式发布一个容器化 app 时，建议顺序是：

1. 本地完成 `taf check` 和必要的科学有效性检查。用 `taf build --all` 构建本地命令和镜像，再分别测试。发布命令本身无需预先生成构建产物。
2. 使用 `taf publish --release --dry-run` 查看发布计划。即使只做预演，`docs/interface.cwl` 也必须包含有效的 [`help-v1` 参数描述](../../standards/zh-CN/taffish-project-spec.md#app-参数描述)，与 App 的完整版本匹配，且 `taffish:status` 为 `ready`。
3. 使用 `taf publish --release --yes` 推送提交和标签，并创建 GitHub Release。
4. 等待 app 仓库的 `build-image.yml` 完成，并确认 GHCR package 是 public。
5. 手动触发或等待 `taffish-index` 的 `build-index.yml` 执行常规更新。按完整版本核对收录结果和 `[smoke]` 检查记录。
6. 运行 `taf update` 和 `taf install <app> <selector>` 并核对来源提交。再用带版本的命令运行最小示例，检查输出和退出状态。复用 `taf info` 精简 JSON 中的[选择串](../../standards/zh-CN/hub-index-spec.md#version-id)前，先核对 `version_id`。例如，原始 ID 为 `v1.2.3-r1` 时传 `vv1.2.3-r1`。
7. 同步 Gitee 镜像，另用测试 home 和 China profile 验证同一版本的安装。再按[镜像验证步骤](app-release-lifecycle.md#阶段十gitee-和中国镜像验证)核对一个使用参数库的版本。

完整的 App 发布状态、人工检查点和失败恢复步骤见 [App 发布生命周期](app-release-lifecycle.md)。

## 维护检查清单

修改自动化体系时，应检查：

1. `taf new NAME --tool --docker` 生成的 workflow 是否仍读取 `[container]` 字段。
2. app image tag 是否仍等于 `<version>-r<release>`。
3. `taf publish --yes` 是否仍确保存在对应的 `v<version>-r<release>` tag。
4. `taffish-index` 是否仍扫描 GitHub `taffish` 组织。
5. `taffish-index` 是否仍只写静态 JSON，不构建镜像。
6. Gitee 是否保留 GitHub 身份，并能按索引指定的提交提供参数库清单和所选 ZIP。
7. `hubctl` 的检查是否保留 App 源码和已发布版本的原状。
