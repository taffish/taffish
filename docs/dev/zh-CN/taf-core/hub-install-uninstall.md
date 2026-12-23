# hub/install、uninstall

`hub/install.lisp` 和 `hub/uninstall.lisp` 管理 TAFFISH app 的本地安装状态。

## install 的作用

`hub-install` 把 hub index 中的一个 package/version 安装到 TAFFISH home：

1. 解析 query 和 version。
2. 解析 source URL，并应用 source rewrite。
3. 解析依赖，在获取安装写锁前为直接目标与缺失依赖准备索引选中的资料。
4. clone 或复制源码。
5. 如果 index 提供 `source.commit`，校验 Git `HEAD` 和干净工作区。
6. 调用 `project-build` 构建 command wrapper。
7. 写 launcher。
8. 写 install metadata。
9. 刷新 command alias。
10. App 安装成功后，调用 `%hub-post-install` 检查参数资料。

`hub-install-from-project` 安装本地或私有 TAFFISH 项目时不读取 index。它用
`%read-checked-project` 检查项目，根据 `taffish.toml` 构造内存中的安装记录，再由
同一套安装流程记录来源 `[local-project] <PROJECT-DIR>`。该入口不自动安装依赖，
只采用随包提供的参数资料。

## 批量目标预检

`hub-install-many` 在安装任何 App 或依赖前，用同一份索引快照解析全部直接目标。未知、歧义或重复目标会阻止整批写入，即使指定了 `--force`。预演和安装使用相同的[选版规则](../../../standards/zh-CN/hub-index-spec.md#查询解析)。后续下载、安装依赖或构建失败时，前面成功安装的版本可能仍然保留。

在不区分大小写的卷上，仅大小写不同的版本可能指向同一个路径。即使指定 `--force`，也不能借此覆盖另一版本。在区分大小写的卷上，两版可以共存。

如果前面的 App 已在本批中安装了后面某个目标作为依赖，只有包名和完整 ID 都相同才复用该次安装。若依赖锁定 r1 而直接目标选中 r2，则两版分别安装。执行本批命令前已有的安装仍受重复安装检查保护。

## 安装目录

某个 package/version 的安装根：

```text
apps/<package-name>/<version-id>/
```

内部主要包含：

```text
source/
install.json
interfaces/                 # 可选，仅属于该安装版本
  current.json
  blocked.json              # 恢复时核对的摘要
  generations/<id>/
    interface.cwl
    provenance.json
    review.json             # 仅 v2 库资料
```

用户安装的启动器位于用户 home 下，系统安装则使用配置的系统命令目录。用户安装的相对路径如下。

```text
bin/<artifact-name>
bin/<command-name>
```

带版本的启动器指向指定版本。无版本别名指向同一作用域和命令目录内该命令已安装的最高版本，不受索引推荐版本影响。安装成功表示已构建命令，实际运行需另用带版本的启动器验证。

## 安装后的参数资料检查

本地索引按 App 的完整版本指定资料。采用明确推荐前须核对安装项目、作用域、收据、仓库、命令、版本与已验证的源码提交。只接受状态为 `ready` 的正式英文 [`help-v1` 描述](../../../standards/zh-CN/taffish-project-spec.md#app-参数描述)。

| 索引中的 `interface` | 安装时的处理 |
| --- | --- |
| `source: bundled` | 核验 `docs/interface.cwl` 的修订号、长度和 SHA-256。安装源码与冻结副本须一致。固定 Git 提交时，原文还须与该提交中的普通文件逐字节相同，检出过滤器也不能改变原文。 |
| `source: catalog` | 即使 App 自带文件，也按索引选择[指定 ZIP](hub-index-query.md#interface-参数库)。核对压缩包及仅有的两个成员 `interface.cwl` 和 `review.json` 的长度与摘要，并核验审核记录和发行身份。 |
| `null`、`status: unknown` 或 `status: conflict` | 分别表示无推荐、尚未确认或存在冲突，均不能据此采用新资料。 |
| 旧记录缺少此字段 | 只检查随包文件。私有 `--from` 安装也只使用自身随包资料。 |

实际安装时缓存未命中可按版本获取单件 ZIP。复用缓存时重新核验原文，启用前复核索引。核验失败不改选其他来源。资料缺失或被拒绝，不回滚已经成功的 App 安装。对已有版本重复普通安装不会刷新资料，更新请用 [`taf upgrade --interfaces`](hub-maintenance.md#单独更新已安装版本的说明)。

`hub/install-interface-store.lisp` 将原文与来源记录保存到同一代目录，新版库资料还保存审核原件。先在 `blocked.json` 固定来源记录摘要，再原子切换 `interfaces/current.json`。即使索引或共享缓存不可用，有效安装副本仍可读取。卸载时随对应版本根目录一起移除，共享缓存保留。

## install metadata

`install.json` schema 为：

```text
taffish.install/v1
```

它记录：

1. scope。
2. package name。
3. version id。
4. artifact name。
5. command name。
6. command file。
7. launcher file。
8. bin dir。
9. install root。
10. source dir。
11. repository/source/ref/commit。
12. 运行 commit 校验时的 actual/verified source commit。
13. origin kind/value/display。

`list`、`which`、`uninstall` 都依赖这个 metadata。

## source URL 与 rewrite

source URL 来源优先级：

1. record 的 `source.local_path`。
2. record 的 `source.clone_url`。
3. record 的 `source.repository_url`。
4. record 的 `repository_url`。

安装前会调用 system config 的 source rewrite。china profile 会把 GitHub source 改写到 Gitee 镜像。

如果 record 包含 `source.commit`，install 会在 build 前校验 resolved source：

1. `git rev-parse HEAD` 必须等于 `source.commit`。
2. `git status --porcelain --untracked-files=all` 必须为空。
3. commit 不匹配或源码工作区不干净都会中止安装，并触发清理。

这样 mirror/source-rewrite 安装可以保持可审计，而不需要改写 app 源码。

## 依赖安装

`dependencies` 缺失或为 `null` 表示无依赖。其他情况下应为从查询目标到版本选择值的映射。每个目标可指定精确版本 ID，也可用 `"latest"`、`"*"`、`""` 或 `null` 请求默认版本。非空数组中的每个元素依次解析。这四种默认写法都遵循[查询解析规则](hub-index-query.md#hubinfo-目标解析)。没有默认版本的目标须指定精确版本。

install 会递归安装依赖，并用 `*hub-install-stack*` 检测循环依赖。

## force 与 dry-run

`force-p` 允许重装同一 App 的同一版本，不能覆盖无关的目录或命令。`dry-run-p` 只返回计划结果，不克隆、不构建、不写文件。

安装预演的每项结果增加 `:path-effects`、`:install-dependencies-p` 和 `:dependency-preview`。预演会检查目标与递归安装的依赖之间有无路径冲突，根据本地记录列出直接依赖，不刷新别名。对应的 JSON 字段和判断范围见[安装与卸载预演](../../../standards/zh-CN/mcp-interface-spec.md#安装与卸载预演)。

强制重装仅在同一已验证的 Hub 发行身份下保留已有资料代和恢复摘要，作用域、仓库、包名、命令、版本与提交都须一致。重建失败时如能安全恢复，系统会尝试放回原安装根目录。启动器可能已被移除，需另行检查。

强制重装或完整修复前，若已核实本地资料有效且将保留同一修订或更高修订，TAFFISH 会跳过 ZIP 下载。资料损坏时仍可重新获取。完整修复期间如遇 Index 变更，TAFFISH 会复核并保留仍然有效的旧资料。刷新 Index 后可重试资料更新。

## uninstall 的作用

`hub-uninstall` 根据 query 和可选 version-id 找到已安装 entry，然后删除：

1. install root。
2. artifact launcher。
3. command alias，如果 alias 确实指向该 command file。

卸载后会刷新 command alias，使它指向剩余版本中最新的一个。如果没有剩余版本，则删除 alias。

## query 匹配

uninstall 可以匹配：

1. package name。
2. artifact name。
3. command base。

卸载只读取所选作用域的本地安装记录。匹配到多版时须指定完整 ID 或精确产物名。只给上游版本无法选定要卸载的包装。

`hub-uninstall-many` 在首次删除前检查全部直接目标。若两个名称都能独立定位，CLI 仍接受 `taf uninstall gget kraken2`。如果 `0.30.8` 无法单独定位到另一项安装，`taf uninstall gget 0.30.8` 会报错并保留全部安装，即使加了 `--force`。明确指定完整 ID 后，重复执行 `taf uninstall --force gget 0.30.8-r2` 时，目标已不存在仍返回成功。

## 修改指南

修改 install/uninstall 时要检查：

1. `install.json` schema 是否仍和 list/which/uninstall 兼容。
2. alias 刷新是否正确处理多版本。
3. source rewrite 是否只在 config 层定义。
4. 失败清理是否完整。
5. 递归依赖是否能避免循环。
6. dry-run 是否不产生副作用。
7. source commit 校验是否仍发生在 `project-build` 之前。
