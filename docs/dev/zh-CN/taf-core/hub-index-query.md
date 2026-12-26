# hub/update、info、search

这组文件负责 hub index 的获取、加载、目标解析、信息展示和搜索。

## 作用

Hub index 是 TAFFISH 生态的目录。`hub/update` 把远程或本地 index 放到 TAFFISH home，`hub/info` 根据 query 定位 package/version record，`hub/search` 在 index 中搜索 package。

## hub/update

`hub-update` 选定 home，从本地路径、`file://` 或 HTTP(S) 读取索引。
先检查原始字节的 UTF-8 编码、JSON 重复键和顶层 schema，再保存快照并原子替换 `index/current.json`。
字节数按原始 UTF-8 输入计算。写入前在同一把锁内复核旧索引摘要和来源记录。即使索引字节相同，较早的请求也不能覆盖已完成的本地与官方来源切换。

index URL 来源优先级：

1. 显式 `index-url`。
2. 环境变量 `TAFFISH_INDEX_URL`。
3. 运行时变量 `*taffish-index-default-url*`。
4. [有效配置](../../../standards/zh-CN/system-config-spec.md#配置合并顺序)中的 `[index].url`。
5. `%default-index-url` 提供的内置 GitHub 地址。

第 4 步先读系统配置，仅在用户范围内继续读个人配置。两个范围最后都会应用
`TAFFISH_CONFIG` 指定的文件。后读的文件只有设置了 `[index].url` 才会覆盖前面的地址。

下载使用 `curl`。实际选中的索引 URL 决定走官方 GitHub 还是 Gitee。
本地索引全程离线，自定义 HTTP(S) 索引不能引导参数库请求。取件位置、镜像和离线规则见[索引规范](../../../standards/zh-CN/hub-index-spec.md)。

即使关闭清单同步，`hub-update` 也在同一索引写锁内保存 `index/catalog-source.json`，记录索引摘要、作用域、站点与信任类别。本地镜像还记录索引绝对路径，从索引同级的 `interface-catalog/<commit>/` 取件。自定义 HTTP(S) 来源记为 `unsupported`。来源记录与索引不符时，不能采用新的库资料。

自定义 HTTP(S) 索引沿用用户的 curl 客户端配置，包括镜像要求的 User-Agent。代理可通过 HTTP 203 返回完整索引，正文和大小按 HTTP 200 的相同规则检查。官方 GitHub 和 Gitee 取件使用内置传输配置。

## interface 参数库

`taf update` 向 `hub-update` 传入 `:sync-interface-catalog t`。Core API 和 `taffish_update_index` 默认只更新索引。MCP 的同步选项为 `syncInterfaceCatalog`。

索引声明 `interface_source` 时，同步会核验固定提交的 `catalog.json`，并逐项比对索引选中的库资料与清单。匹配的清单可以复用。此步骤不下载逐版 ZIP，也不改动已安装的资料。只有旧字段 `interface_catalog` 时视为未声明。新旧声明不能混用。

仅显式启用同步时，返回值增加 `:interface-catalog`，其中 `:status` 为 `:updated`、`:unchanged`、`:not-advertised`、`:failed` 或 `:superseded`。索引更新失败时 CLI 退出码为 1。保存索引后清单同步失败，CLI 发出警告，退出码为 0。

[安装采用的资料](hub-install-uninstall.md#安装后的参数资料检查)由该版本的 `interface` 字段决定。清单暂时无法取得时，完整的索引声明仍可用于核验指定 ZIP。清单摘要不符、缓存清单损坏或对应条目冲突时，相关选择会被拒绝。解决问题后重新运行 `taf update`，系统不会从旧库中另选修订。

## index 文件位置

在某个 TAFFISH home 下：

```text
index/current.json
index/snapshots/index-<timestamp>.json
index/catalog-source.json
interface-catalog/manifests/<sha256>.json
interface-catalog/objects/<sha256>.zip
interface-history/<sha256>.json
```

`current.json` 是 Hub 查询命令的默认读取对象，快照用于保留历史索引。
清单与逐版 ZIP 按内容摘要缓存。独立的修订历史在清除 ZIP 缓存后仍生效。发行身份与资料修订号相同时，CWL、审核记录或 ZIP 任一发生变化都会被拒绝。GitHub 和 Gitee 共用官方历史，本地镜像另记。旧快照收据只读，仅提供历史摘要证据。详见 [home 布局](../../../standards/zh-CN/system-home-spec.md)。

## index schema

`hub/update` 和 `hub/info` 要求相同的索引 schema。

```text
schema_version = "taffish.index/v1"
```

索引应为 JSON 对象，且包含对象类型的 `packages` 和 `commands`。

## hub/info 目标解析

`%hub-resolve-info-target` 支持三类 query：

| query 类型 | 解析方式 |
| --- | --- |
| package name | 在 `packages` 中直接匹配。 |
| command name | 在 `commands` 中匹配，再回到 package。 |
| artifact name | 扫描 package versions，匹配 artifact 名。 |

解析器先去掉显式版本 ID 的前导 `v`。精确命令名已经固定版本，另传冲突版本会报错。按包名或命令名查询时，显式版本 ID 优先。未指定时，命令名查询先看 `commands[query].version`，再回退到所属包的 `packages[name].latest`。包名查询直接使用后者。未指定版本又无可用默认值时报 `package-no-latest`，选定版本不在 `versions` 中时报 `package-version-missing`。

CLI 传入两个位置参数时，`%hub-index-targets` 会检查第二个参数是上游版本还是独立目标。按 `version` 原文匹配时保留前导 `v`，选择整数 `release` 最大的包装，包括预发布。两种解释都成立时需用户消歧。传入完整 ID 时，[版本选择规则](../../../standards/zh-CN/hub-index-spec.md#version-id)会去掉一个前导小写 `v`。要选中 `v0.1.0-r1`，请传 `vv0.1.0-r1`。详见[查询解析](../../../standards/zh-CN/hub-index-spec.md#查询解析)。

`taf info --json` 对一个解析后的目标返回记录对象，对批量目标返回数组。若记录省略 `version_id`，输出会用选定的索引键补上此字段，索引本身保持不变。字段值与索引键冲突时报错。加上 `--compact` 可获取 `selector`。用 `version_id` 核对身份，用 `selector` 作为 CLI 版本参数。例如，ID 为 `-2.4-r12` 时要传 `v-2.4-r12`，以免 CLI 将它当成选项。缺少指定版本或默认版本时，错误提示也会列出可用 ID。若版本参数与 ID 不同，括号内给出应输入的值。

## version 排序

`%hub-version-id-newer-p` 调用 `taf-core/version.lisp` 中的 `%compare-version-ids`。优先级相同时，用 ID 字符串为展示和本地别名确定顺序。排序等价的两个安装身份仍然不同。见[版本选择与安全清理](hub-system.md#版本选择与安全清理)。

## hub/search

即使按命令名搜索，`%hub-search-package` 仍按包的推荐版本检索。命令可以有自己的默认版本，用 `taf info taf-demo` 核对。当 `latest` 为 `null`、记录缺失或记录身份与索引键冲突时，搜索只使用包级字段，返回 `version_id: null`，不借用其他版本的元数据。

搜索按空白分词，不区分大小写地匹配子串。每个词都须命中，可以分属不同字段。只有含 `/`、`:` 或 `.` 的词才匹配仓库和源码网址。例如 `tree` 不会仅凭网址命中，`/tree/` 则可以。仓库短名仍可搜索。对于 `file-format` 或 `file_format` 这类复合词，发现元数据还允许词间使用空格、连字符或下划线，按较低权重计分。名称、网址、路径和版本选择不使用这条规则。

每个词只计最强匹配。精确包名和命令名优先于部分名称和[发现元数据](../../../standards/zh-CN/hub-index-spec.md#meta)。推荐版本的产物名只接受整词匹配。查询指定旧版可用 `taf info taf-gget-v0.30.8-r1`。元数据中重复列出的关键词不会增加分数。同分时优先展示命中 `meta.category` 或 `meta.categories` 的包，再按包名排序。

默认文本结果列出命中的元数据字段，搜索默认最多返回 20 条。两种查询都支持[精简输出](../../../standards/zh-CN/hub-index-spec.md#精简查询结果)，选版、排序和默认 JSON 字段保持不变。

## 修改指南

修改 hub index/query 层时要检查：

1. index schema 是否变化。
2. `hub-install` 是否仍能使用 `hub-info` 的解析结果。
3. package、command、artifact 三种 query 是否都保持可用。
4. GitHub/Gitee index URL 是否由 config 层统一管理。
5. JSON 输出是否适合脚本消费。
