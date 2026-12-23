# hub/list、which

`hub/list.lisp` 列出本地已安装的 App 或缓存索引中的 App。`hub/which.lisp` 定位某次安装对应的文件。

## hub/list

`hub-list` 支持两种模式。

| 模式 | 含义 |
| --- | --- |
| `:local` / `:installed` | 列出本地已安装的 App。 |
| `:online` / `:index` | 列出缓存索引中的 App。 |

命令行默认使用 `taf list --local --user`。两种模式都支持 `--system`、
`--limit` 和 `--json`。

## local list

`taf list --local` 扫描所选 home 下的 `apps/*/*/install.json`。结果按包名排序，
同一个包的较新版本排在前面。JSON 输出中的每条记录包含以下字段。

| 分组 | 字段 |
| --- | --- |
| 标识 | `name`、`version_id`、`kind`、`artifact_name`、`command_name` |
| 路径 | `launcher_file`、`bin_dir`、`command_file`、`install_root`、`source_dir`、`metadata_file` |
| 来源 | `repository_url`、`source_ref`、`source_commit`、`origin_kind`、`origin`、`origin_display` |
| 安装情况 | `installed_at`、`launcher_exists`、`install_root_exists`、`metadata_exists` |

## online list

`taf list --online --json` 读取所选 home 下的本地索引缓存 `index/current.json`。
如需刷新，在同一范围运行 `taf update`。每个包对应一条记录，按 `name` 排序。

- `versions` 按降序列出版本 ID。`latest_version_id` 来自索引的 `latest` 字段。
  [索引推荐的版本](../../../standards/zh-CN/hub-index-spec.md#package-entry)
  可以与列表首项不同。没有推荐版本时，该字段为 `null`。
- `kind`、`command_name`、`repository_url` 和 `container_image` 优先取自推荐版本的记录。
  找不到推荐记录时，若列表非空，就取首项的记录。命令和仓库 URL 也可以来自包级记录。

上述回退仅用于展示。当 `latest_version_id` 为 `null` 时，按包名使用 `taf info`
和 `taf install` 需要显式指定版本。从 `versions` 选取一个 ID，例如
`taf info my-tool 0.1.0-r1` 和 `taf install --dry-run my-tool 0.1.0-r1`。

## JSON schema

`hub-list` 的 JSON 输出使用以下模式标识。

```text
taffish.list/v1
```

`total` 表示不受 `--limit` 限制的匹配总数，`shown` 表示 `items` 实际返回的记录数。

## hub/which

`hub-which` 查找一条安装记录，读取源码和安装来源信息，并检查启动器、命令文件、
安装根目录、源码目录和元数据文件是否存在。`bin_in_path` 表示 `bin_dir` 是否在
`PATH` 中。可用 `command -v` 确认 shell 选中了哪个启动器。

首次查找未命中时，`taf which` 会用与 App 参数描述查询相同的只读检查复核安装记录。
只有检查完成后，才能确认所选范围内未安装该版本。若提示安装记录异常，请检查安装收据。
若提示 `inspection-failed`，请核对安装范围和读取权限后重试。不能仅凭检查未完成就启动修复。

查询成功时，JSON 输出使用以下模式标识。

```text
taffish.which/v1
```

`interface` 字段按安装版本报告本地证据，查询无需读取索引或下载资料。先看 `status` 和 `reason`。资料可用时，可核对 `source`、`revision`、`profile`、`sha256`、`provenance_sha256` 和 `review`。即使 CWL 原文相同，来源记录仍可能变化。与当前索引推荐的比较见 [`taf outdated --json`](hub-maintenance.md#单独更新已安装版本的说明)。

## which 匹配规则

`taf which` 和 `taf uninstall` 都可以按包名、带版本的产物名或不带版本的命令名匹配。
有多个版本匹配时，可指定版本 ID，例如 `taf which --json my-tool 0.1.0-r1`，
也可以直接使用完整产物名，例如 `taf which --json taf-my-tool-v0.1.0-r1`。

版本作为单独参数传入时，CLI 会将开头的一个小写 `v` 视为标签前缀并去掉。
若版本 ID 本身是 `v0.1.0-r1`，应传入 `vv0.1.0-r1`，以保留版本 ID 的首字母。

## 修改指南

修改 list/which 时应核对以下事项。

1. 安装元数据字段是否变化。
2. JSON schema 是否需要升级。
3. 多版本排序是否和安装时选择别名的逻辑一致。
4. PATH 检查是否和 system/home 中的命令目录规则一致。
