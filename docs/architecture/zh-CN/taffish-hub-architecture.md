# taffish-hub 架构

`taffish-hub` 是维护者准备和审查 App 版本、维护公开仓库和跟踪发布进度的本地工作区。
这里既有独立仓库，也保存本地队列和归档。用户通过 `taf` 使用已发布的索引和源码仓库安装 App，
无需复制维护者工作区。

## 与其他文档的关系

| 文档 | 关注点 |
| --- | --- |
| [GitHub 组织架构](github-organization.md) | `taffish`、`taffish-org`、GHCR 和组织内仓库职责。 |
| [自动化流水线架构](automation-pipelines.md) | app image、index、Web Hub、Gitee mirror、hubctl 的自动化边界。 |
| [app 发布生命周期](app-release-lifecycle.md) | 单个 app 从创建到用户可安装的状态推进。 |

本页关注 `taffish-hub/` 这个本地工作区本身：哪些目录存在、每个目录承担什么角色、哪些东西可以发布、哪些只是维护者内部状态。

## 核心定位

1. 各公开仓库有独立的 Git 历史和发布流程。
2. `repos/apps/` 下的项目可发布为 `taffish/<app>`。
3. 维护者在本地使用 `update/`、`apps-archive/` 和 `hubctl/`，这些目录不参与 App 分发。

## 当前工作区布局

下图列出了本页涉及的主要目录。

```text
taffish-hub/
  taffish-hub.toml
  README.md
  repos/
    README.md
    .github/
    taffish-index/
    interface-catalog/
    taffish.github.io/
    taffish-docs/
    apps/
      README.md
      bio/
        tools/
          augustus/
          autodock-vina/
  apps-archive/
    README.md
  update/
    README.md
    updates.md
    archive/
  hubctl/
    README.md
    src/
    scripts/
    target/
  taffish.com/
    README.md
    public/
    notes/
```

`taffish-hub.toml` 是工作区锚点：

```toml
[hub]
name = "taffish-hub"

[paths]
repos_apps = "repos/apps"
apps_archive = "apps-archive"
update = "update"
```

`hubctl` 会通过它识别 Hub 根目录，并定位 app staging、归档和更新队列。

## 目录职责

| 目录 | 角色 | 是否发布给用户 |
| --- | --- | --- |
| `repos/` | GitHub-facing 仓库源码区 | 子目录会分别发布。 |
| `repos/apps/` | taf-app staging 区 | app 子目录会发布为独立 app 仓库。 |
| `repos/taffish-index/` | 静态 index 仓库源码 | 发布为 `taffish/taffish-index`。 |
| `repos/interface-catalog/` | 参数库 v2 清单和各版本的英文描述压缩包 | 发布为 `taffish/interface-catalog`。 |
| `repos/taffish.github.io/` | Web Hub 源码 | 发布为 `taffish/taffish.github.io`。 |
| `repos/.github/` | GitHub organization profile | 发布为 `taffish/.github`。 |
| `repos/taffish-docs/` | 公开文档仓库源码 | 发布为 `taffish/taffish-docs`。 |
| `taffish.com/` | 官方主页工作区 | `public/` 可部署到 `taffish.com`。 |
| `apps-archive/` | 已发布 app 快照归档 | 不直接发布，维护者记录。 |
| `update/` | upstream 更新队列 | 不直接发布，维护者记录。 |
| `hubctl/` | Hub 控制工具源码和构建产物 | 维护者侧工具。 |

其中最需要注意的是 `repos/apps/`：它不是一个要发布为 `taffish/apps` 的仓库。它是 app 工作树的 staging 区。里面每个 app 才应发布为自己的 GitHub 仓库。

## repos：GitHub-facing 仓库区

`repos/` 下的直接子目录通常对应一个 GitHub 仓库：

```text
repos/taffish-index       -> github.com/taffish/taffish-index
repos/interface-catalog   -> github.com/taffish/interface-catalog
repos/taffish.github.io   -> github.com/taffish/taffish.github.io
repos/.github             -> github.com/taffish/.github
repos/taffish-docs        -> github.com/taffish/taffish-docs
```

代表公开仓库的目录遵循以下约定。

1. 目录名应尽量等于目标 GitHub repository name。
2. 每个子目录应能作为独立 repository root 使用。
3. 每个子目录自己的 `.git`、README、workflow 和发布节奏相互独立。
4. `repos/` 本身是本地集合，不是最终用户消费的仓库。

这种布局让维护者可以在一个工作区里同时管理多个公开仓库，但仍保留每个仓库的独立性。

## repos/apps：app staging 区

`repos/apps/` 用于放置正在新增、迁移、开发或维护的 taf-app 工作树。

当前可按领域和类别分层，例如：

```text
repos/apps/
  bio/
    tools/
      augustus/
      autodock-vina/
```

这个分层是维护者本地组织方式，不是 canonical repository path。发布到 GitHub 后，app 的 canonical 身份仍然应是：

```text
github.com/taffish/<app>
```

而不是：

```text
github.com/taffish/bio/tools/<app>
```

带容器镜像和本地发布草稿的 App 工作树通常包含以下文件。

```text
<app>/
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

`release.md` 是供 `taf publish --release` 使用的本地草稿。请勿将它纳入发布的源码树。

维护者在此完成以下工作。

1. `taf new` 或迁移旧 app。
2. 更新源码、元数据、帮助和发布说明。按完整包装版本核对英文 `help-v1` 描述，确认后标记为 `ready`。
3. `taf check`、`taf run`、`taf build`、必要的科学 smoke test。
4. 运行 `taf publish --release --dry-run`。交接前确认 App 工作树的 `target/` 下只留 `target/.gitkeep`。
5. `taf publish --release --yes`。
6. 核对已发布的版本，将源码快照保存到 `apps-archive/`。

## apps-archive：发布快照归档

`apps-archive/` 保存已发布 app 版本的维护者侧快照。建议结构是：

```text
apps-archive/
  taf-example/
    versions/
      1.2.3/
        r1/
          taffish.toml
          src/
          docker/
          README.md
```

它的作用是：

1. 给维护者保留本地发布记录。
2. 方便以后比较同一个 app 的多个 release。
3. 方便 upstream 更新时查看上一次打包方式。
4. 方便在 hub 工作区内做批量审查。

它不是 canonical source。公开 source 仍然是 GitHub app 仓库和 release tag。不要让 `apps-archive/` 变成第二套发布源。

## update：维护队列

`update/updates.md` 是记录上游检查结果的审查队列。没有阻塞项时，全量检查
`hubctl check --all` 可以追加一批扫描结果。请结合队列视图和对应版本的说明判断
哪些条目仍然阻塞。每批原始统计只反映当次扫描的情况。

审查队列时，应分别判断以下三件事。

1. 队列分别记录可用更新、已延期的目标和检测错误。发生检测错误时，上游版本状态仍然未知。
2. 对未登记的条目，`check --finish` 可记录复查通过。仅凭条目已关闭（`[x]`），无法确认 App 已经发布。
3. 对已登记的候选，按对应版本的流程核对发布。候选就绪、提交已推送、发布已确认是不同状态。遇到网络错误时，本次核对无法确认发布。

## hubctl：维护者控制工具

`hubctl` 通过 `taffish-hub.toml` 识别 Hub 根目录，结合 App 元数据和本地监测规则检查上游来源。
部分版本在全量检查时还会同步已登记候选的发布证据，即使有阻塞项导致无法追加新批次，也可能更新已有记录。
维护者可另用专门命令预览或显式更新 GitHub 仓库的 About 和 Topics。

从 **Hub 工作区根目录** 使用本地构建的程序时，相对路径为 `hubctl/target/hubctl`。
进入 App 目录后，应使用 `PATH` 上的命令或可执行文件的绝对路径。
参见[单个 App 的预览示例](automation-pipelines.md#维护者自动化hubctl)，
以及所在工作区相应版本的 `hubctl/README.md` 和 `update/README.md`。

App 修改、镜像构建、发布、归档和镜像仓库同步仍需分别完成。

## taffish-index：静态索引仓库

`repos/taffish-index/` 是 `taffish-index` 仓库源码。它负责把 GitHub 上的 app 仓库转成用户可消费的静态 JSON。

关键文件：

```text
repos/taffish-index/
  .github/workflows/build-index.yml
  scripts/index-phase.lisp
  src/
  index/
    index.json
    packages/
    commands/
```

[索引工作流](automation-pipelines.md#自动化二index-扫描与生成)支持定时检查和手动触发。
定时任务每 4 小时检查一次，距上次发布报告不足 20 小时则跳过更新。
正式索引采用 GitHub 上的不可变发行标签。可以使用本地 App 工作树进行测试，无需将其加入公开索引。

`plan`、`inspect` 和 `smoke` 阶段收集发行元数据、镜像身份及各后端检查结果。
只有 `aggregate` 能发布 `index/` 下的改动。容器镜像由各 App 仓库自己的工作流构建。

## taffish.github.io：Web Hub

`repos/taffish.github.io/` 保存 Web Hub 源码。构建时先固定 `taffish-index` 提交和它指定的
`interface-catalog` 快照，再逐版核验随包描述或参数库单件。缺少描述的版本仍有版本页，
只有核验通过的 `ready` 英文 `help-v1` 才会生成结构化指南。绑定不明或核验失败会中止构建。

用户可以搜索 App、查看依赖和平台信息、复制安装命令。命令生成器只生成可编辑的草稿。
[Pages 工作流](automation-pipelines.md#自动化三web-hub-展示)定时检查更新，符合条件时部署静态站点。
线上 `/build-receipt.json` 记录构建来源和描述覆盖情况。

CLI 可独立于网页读取索引。如果没有明确指向已收录版本的 `latest`，仍可用完整版本 ID 选择网页上显示的版本。
展示顺序不会决定默认安装版本。

## taffish-docs：公开文档仓库

`repos/taffish-docs/` 是面向公开用户、app 作者和 Hub 维护者的文档仓库。

| 资料 | 面向对象 | 内容 |
| --- | --- | --- |
| `taffish/docs/` | 核心项目维护者和贡献者 | 实现、对应版本的规范及架构说明。 |
| `taffish-hub/repos/taffish-docs/` | 用户和 App 作者 | 教程、开发指南和故障排查。 |
| Hub 本地维护手册 | Hub 维护者 | 工作区操作流程和维护规则。 |

使用教程前，请核对其适用版本是否与本地安装一致。

## .github：组织首页

`repos/.github/` 发布为：

```text
github.com/taffish/.github
```

GitHub 会把：

```text
profile/README.md
```

展示在：

```text
https://github.com/taffish
```

它适合放：

1. TAFFISH 项目一句话定位。
2. 安装入口。
3. Hub 和文档入口。
4. `taffish-index` 和 app 生态入口。
5. 提问和交流可前往主仓库 Discussions，可复现的缺陷请提交到相应仓库的 Issues。

组织首页不应承载过多教程细节。教程应放在 `taffish-docs`，app 浏览应放在 `taffish.github.io`。

## taffish.com：官方主页工作区

`taffish.com/` 是官方项目主页工作区。当前它是静态站点：

```text
taffish.com/
  public/
    index.html
    assets/
  notes/
```

职责区分：

| 站点 | 角色 |
| --- | --- |
| `taffish.com` | 项目主页和稳定公共入口。 |
| `taffish.github.io` | app registry / Web Hub。 |
| `github.com/taffish` | 开发者和源码入口。 |
| `taffish/taffish-docs` | 文档入口。 |

`public/` 可以部署到官网 hosting root；`notes/` 是维护者草稿和部署记录，不应上传到公开站点。

## 维护数据流

从维护者视角看，`taffish-hub` 的核心数据流是：

```mermaid
flowchart TD
    A["repos/apps<br/>app staging"] --> B["taf check / taf build / taf publish --yes"]
    B --> C["taffish/&lt;app&gt;<br/>GitHub app repo"]
    C --> D["GHCR image<br/>app workflow"]
    C --> E["taffish-index<br/>scan organization"]
    E --> F["index JSON<br/>taf update"]
    E -.->|interface_source| K["taffish/interface-catalog<br/>固定提交的 v2 清单"]
    K --> L["taf update<br/>已核验的本地清单"]
    L --> M["install / repair / upgrade --interfaces<br/>按需核验指定单件"]
    F --> M
    E --> N["Web Hub build<br/>hub-pages.yml"]
    K --> N
    N -->|validated update| G["taffish.github.io<br/>GitHub Pages"]
    H["hubctl check --all"] --> I["update/updates.md<br/>review queue"]
    I --> A
    B --> J["apps-archive<br/>published snapshots"]
```

虚线分支在索引声明参数库时启用。其他公开资源包括 App 仓库、适用时的容器镜像、索引和 Web Hub。维护者在工作区使用 `repos/apps`、`update/` 和 `apps-archive/`。

## 当前自动化边界

当前 `taffish-hub` 已经具备这些自动化或半自动化能力：

| 能力 | 当前形式 |
| --- | --- |
| app 项目骨架 | 由 TAFFISH 主项目 `taf new` 生成。 |
| App 发布 | `taf publish` 默认预演，传入 `--yes` 后通过 Git 和 GitHub CLI 执行。 |
| app 镜像构建 | 由每个 app 仓库自己的 GitHub Actions 完成。 |
| index 生成 | 由 `taffish-index` GitHub Actions 完成。 |
| 更新审查 | `hubctl` 检查上游来源并协助维护本地队列。 |
| Web Hub 展示 | `taffish.github.io` 在构建时核验索引和参数描述，按需部署到 GitHub Pages。 |

仍然是人工维护者工作的部分：

1. app 新增、迁移和精修。
2. 科学有效性检查。
3. Dockerfile 修复和镜像调试。
4. 发布前 review。
5. GHCR visibility 检查。
6. archive snapshot。
7. Gitee mirror 同步。
8. upstream 更新是否应该接受。

## 与用户侧 taf 的边界

用户侧 `taf` 不读取 `taffish-hub/` 工作区。用户只关心：

1. `taf update` 刷新索引及可选的 v2 小清单。索引更新成功但清单获取失败时，CLI 发出警告并以 0 退出，已安装代不变。见[索引更新](../../standards/zh-CN/hub-index-spec.md#index-更新)。
2. `taf search` / `taf info` 能查询本地 index。
3. 索引按完整包装版本选择随包文件、库单件或无推荐。`taf install` 核对所选来源和英文 [`help-v1`](../../standards/zh-CN/taffish-project-spec.md#app-参数描述)。只有选中单件且缓存未命中时才需要下载 ZIP。已有版本可[单独更新说明或修复](../../dev/zh-CN/taf-core/hub-maintenance.md#单独更新已安装版本的说明)。
4. 安装时在本地构建命令。另行运行带版本的命令验证实际行为。
5. 容器化 app 的 image 能被本机 runtime 拉取。

因此，`taffish-hub` 里的 staging、archive、update queue 和 hubctl 都不应泄漏成用户必须理解的概念。它们服务维护者，而不是用户。

## 持续维护建议

在 `taffish-hub` 持续新增和维护 app 时，建议保持这些规则：

1. 每新增一个 publishable repo，就放到 `repos/<repo-name>/`，并确保它能独立发布。
2. 每新增或更新一个 app，都先放到 `repos/apps/<domain>/<kind>/<app>/`，但 `taffish.toml` 的 repository URL 仍指向 `https://github.com/taffish/<app>`。
3. app 发布后，把快照复制到 `apps-archive/<app>/versions/<version>/r<release>/`。
4. 先审查上游检测结果，再决定是否修改 App 源码。
5. `taffish-index` 只索引 canonical GitHub 状态，不索引 staging 工作树作为正式来源。
6. `taffish.github.io` 根据固定的索引和参数库构建版本页，App 列表以索引为准。
7. 公开指南保留在 `taffish-docs`，工作区操作流程由 Hub 本地维护手册统一说明。
8. `taffish.com` 保持为官网入口，不承担 app registry 职责。

## 维护检查清单

修改 `taffish-hub` 结构时，应检查：

1. `taffish-hub.toml` 中的路径是否仍正确。
2. `hubctl check --all` 是否仍能找到 `repos/apps`。
3. `apps-archive/` 是否仍只保存发布快照，不成为 source of truth。
4. `update/updates.md` 是否仍是人工 review queue。
5. `repos/<name>` 是否仍能独立作为 GitHub repo root。
6. `taffish-index` 是否仍扫描 GitHub organization，而不是本地 staging 作为正式来源。
7. `taffish.github.io` 的线上收据能否追溯到构建所用的索引提交和参数库快照。
8. `taffish-docs` 是否和公开文档入口一致。
9. `taffish.com/public` 是否只包含可公开部署内容。
