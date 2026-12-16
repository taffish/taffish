# TAFFISH 安装元数据规范

本页定义 `taffish.install/v1`，即 app 安装后写入的 `install.json`。

## 规范状态

| 范围 | 状态 | 说明 |
| --- | --- | --- |
| `install.json` 位置 | Draft v0.2 稳定 | `list`、`which`、`uninstall`、`outdated`、`upgrade`、`prune` 都依赖该布局。 |
| 核心字段 | Draft v0.2 稳定 | 删除或改名需要迁移策略。 |
| command alias 刷新 | Draft v0.2 稳定 | 多版本安装依赖该规则。 |
| source commit 精确复现 | Draft v0.2 半稳定 | index 提供 `source.commit` 时，install 会在构建前校验实际源码 commit。 |
| package maintenance plan | Draft v0.2 半稳定 | `outdated`、`upgrade`、`install --all` 和 `prune` 使用本地 metadata 与本地 index。 |

## 文件位置

安装元数据位于：

```text
<home>/apps/<package-name>/<version-id>/install.json
```

其中：

```text
<home>/apps/<package-name>/<version-id>/source/
```

保存实际 clone 或 copy 的 taf-app 源码。

## schema

当前 schema：

```json
{
  "schema_version": "taffish.install/v1"
}
```

读取安装元数据时，消费端主要依赖字段存在性；未来应更严格检查 schema。

## 字段

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `schema_version` | string | 必须是 `taffish.install/v1`。 |
| `installed_at` | string | UTC 时间，形如 `YYYY-MM-DDTHH:MM:SSZ`。 |
| `scope` | string | `user` 或 `system`。 |
| `name` | string | package name。 |
| `kind` | string/null | app 类型，通常是 `tool` 或 `flow`。新安装应写入该字段；读取方应兼容缺少该字段的旧 metadata。 |
| `version_id` | string | `<version>-r<release>`。 |
| `artifact_name` | string | versioned artifact command 名。 |
| `command_name` | string/null | unversioned command alias 名。 |
| `command_file` | string | build 后真实 command wrapper 路径。 |
| `launcher_file` | string | versioned launcher 路径。 |
| `command_launcher_file` | string/null | unversioned alias launcher 路径。 |
| `bin_dir` | string | launcher 所在目录。 |
| `install_root` | string | 安装根目录。 |
| `source_dir` | string | 源码目录。 |
| `repository_url` | string/null | canonical repository URL。 |
| `source_url` | string/null | index 中记录的 source URL。 |
| `resolved_source_url` | string/null | source rewrite 后的 URL。 |
| `source_ref` | string/null | clone/copy 时使用的 ref。 |
| `source_commit` | string/null | index 中记录的 commit。 |
| `source_commit_actual` | string/null | install 校验时观测到的实际 Git `HEAD` commit。 |
| `source_commit_verified` | boolean | 当 `source_commit` 存在、实际 commit 匹配且源码工作区干净时为 true。 |
| `origin_kind` | string/null | 安装来源类型，例如 `hub-index` 或 `local-project`。 |
| `origin` | string/null | 安装来源值；Hub 安装为 repository URL，本地项目安装为项目根目录。 |
| `origin_display` | string/null | 人类可读的来源展示，例如 `[local-project] /path/to/app`。 |

## source commit 校验

如果 index version record 包含 `source.commit`，`taf install` 必须在调用
`project-build` 之前校验 resolved source：

1. 先对 `source_url` 应用 source rewrite。
2. clone 或 copy 源码进入安装事务。
3. 读取 resolved source 的 Git `HEAD` commit。
4. 要求它与 `source_commit` 一致。
5. 要求被检查的源码工作区是干净的。
6. commit 不一致或工作区不干净时，中止安装。

这条规则允许 mirror 和 source rewrite 改变访问路径，但不改变 canonical index
身份：用户实际拿到的源码 commit 必须与 index 记录一致。如果 `source_commit`
缺失，则 install 回退到旧的 ref/tag 安装行为。

## launcher 契约

安装器写入两个层次的 launcher：

1. versioned launcher：`<artifact_name>`。
2. command alias launcher：`<command_name>`，当 command name 与 artifact name 不同才有意义。

launcher 是 POSIX shell 脚本，设置：

```text
TAF_LAUNCHER_NAME=<launcher-name>
TAF_LAUNCHER_ARTIFACT=<artifact-name>
```

然后执行 build 产生的 `command_file`：

```sh
exec <command_file> "$@"
```

`TAF_LAUNCHER_NAME` 用于 wrapper 知道用户实际调用的命令名。`TAF_LAUNCHER_ARTIFACT` 用于保留精确版本 artifact。

## command alias 刷新

当同一 command 安装多个版本时，unversioned alias 应指向最新 version id。

所选 home（包括默认用户 home）可以是目录软链接。0.12.0 收据可能保留链接路径，新收据可能记录物理路径。两者指向同一 bin 目录时，共同参与默认命令的版本选择和卸载后的回选。PATH 检查也识别这两种写法。已有收据保留原路径。

个人安装的 home/bin 也可链接至同一 home 内独立的命令目录。目标须已存在，且位于 TAFFISH 管理的数据目录之外。新收据记录物理目录，安装、修复和卸载也识别旧收据中的链接路径。TAFFISH 替换或删除该目录内的已有命令前，须核实它与已装 App 的启动器一致。

如果 0.12.0 个人安装的 home/bin 指向 home 外部，升级前可先在 home 内建立专用目录，将旧 install.json 收据列出的版本启动器和默认启动器中属于本次安装的普通文件复制进去，并保留可执行权限。随后将 home/bin 链接指向新目录，通过 home/bin 核对带版本的命令和默认命令。核对完前保留原文件。原本记录 home/bin 的收据可继续使用。

刷新规则：

1. 扫描同一 home 下所有 install metadata。
2. 只考虑 command name 一致、bin dir 一致、且 `command_file` 存在的安装记录。
3. 按 version id 版本顺序选择最新版本。
4. 写入或更新 alias launcher。
5. 如果没有候选版本，删除 alias launcher。

## package maintenance 行为

`taf outdated`、`taf upgrade`、`taf install --all` 和 `taf prune` 消费同一套
install metadata。

规则：

1. 本地 index 定义公开 latest 版本。
2. 本地最新版本按 version-id 顺序选择。
3. `origin_kind = local-project` 表示本地/私有安装，不应从公开 index 自动升级。
4. `kind` 可用于批量过滤；读取旧 `install.json` 时如果缺少该字段，应回退到 index
   或源码 metadata。
5. `taf prune` 只删除旧 TAFFISH install root 和 launcher，不能删除共享的
   Docker/Podman/Apptainer 镜像、cache 或 SIF 文件。

机器可读维护输出使用：

```text
taffish.package-plan/v1
```

JSON package plan 保留完整 item 列表，包括 current 和 skipped items。面向人的
文本输出可以隐藏 skipped items，并在没有本地状态变化计划时报告 `no changes`。

## 可选参数资料

本体收据沿用 `taffish.install/v1`。新装成功后核对冻结的 `docs/interface.cwl`。
仅原件缺失时，才在同一 home 的本地库中离线查询。规范仓库、包名、包含 `-rN` 的完整版本、
命令和已核实的源码提交必须完全一致。私有项目只采用随包文件。资料缺失或被拒用不影响健康的 App。

安装副本须非空且不超过 32 MiB，修复预览与写入使用同一限制。
版本根下的 `interfaces/current.json` 使用 `taffish.installed-interface/v1`。
`generation` 选择 `interfaces/generations/` 下的目录，`provenance_sha256` 绑定其中的
`provenance.json`。这份 `taffish.interface-provenance/v1` 记录包含 App 身份、经核实的来源提交
（如有）、`bundled` 或 `catalog` 来源、profile、描述修订、覆盖情况和本机静态检查结论，
并用字节数及 SHA-256 绑定 `interface.cwl` 原文。库来源另记快照、清单、ZIP、成员和已批准的审核记录摘要。

来源记录与经核验的原文均须标明 `help-v1`。不支持的描述不能用于提供参数或生成计划。本机静态检查为 `ready` 不能证明已获参数库审核批准，也不授予执行权限。

重建 App 时，若原副本完整但协议不受支持，`interfaces/blocked.json` 可用 `unsupported_provenance` 保留原来源记录，原始字节须与 `provenance_sha256` 匹配。此证据用于保护来源和修订，防止同号异文替换，不能据此启用描述。证据缺失或损坏时仍按原恢复规则检查。

写入方准备好整对文件后再原子切换指针。已有版本用 `taf install APP VERSION --repair`。
仅补资料时保留 `install.json`、构建产物和启动器。显式修复可采用同一身份的更高库修订，
禁止以较低修订或同修订的不同原文替换当前副本。

对于索引指向的本地 Git linked worktree，安装收据可含 `linked_worktree_interface_blob`。提交内有普通描述时记录其 Git blob ID，路径不存在时为 JSON null，无法核实的条目记为 `unverified`。离线修复用收据核对原文字节，无须访问原工作树，也不跟随复制后的 Git 指针。旧收据没有这项依据时，App 仍可使用，参数资料可能提示无法核实。

来源记录缺失或损坏时，自动恢复要求候选记录与原指针固定的 SHA-256 完全一致。若本体重建时无法恢复这对文件，`interfaces/blocked.json` 可保留旧来源摘要，旧指针不可读时记录空值。该文件只用于防止意外降级，只有 `current.json` 能启用一代资料。无法核实摘要时请保留备份供人工恢复。

写入新一代资料前，安装器先在 `interfaces/blocked.json` 保存已核实来源记录的摘要。指针丢失时，只有完全一致的来源记录能恢复它。若指针和摘要都已丢失，但留有旧代，则保留备份供人工恢复。首次写入仅留下私有暂存目录时可以正常重试。

## 卸载行为

`taf uninstall` 应根据 `install.json` 定位：

1. install root。
2. versioned launcher。
3. command alias launcher。
4. command file。

卸载时：

1. 删除 versioned launcher。
2. 如果 command alias launcher 由当前安装记录拥有，则删除或刷新。
3. 删除 install root。
4. 保留容器镜像和 image cache。

如果找不到匹配项且未指定 force，应报错。指定 force 时可以视为 skipped。

## 兼容性要求

安装元数据是本地持久化状态。未来新增字段是兼容变化；删除或重命名字段需要迁移策略。

至少以下字段应长期保持可读：

1. `name`
2. `version_id`
3. `artifact_name`
4. `command_name`
5. `command_file`
6. `launcher_file`
7. `command_launcher_file`
8. `bin_dir`
9. `install_root`
10. `source_dir`
11. `origin_kind`
12. `origin`
13. `origin_display`

这些字段直接影响 `taf list`、`taf which`、`taf uninstall` 和 alias 刷新。
