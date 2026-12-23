# taf-core Hub 系统

`taf-core/hub/` 实现本地 Hub 客户端，负责查找、安装和维护 App。

## 作用

Hub 客户端读取已发布的 Index 和可选参数库，管理本地 App 安装，并向其他模块提供
经核验的安装版本参数描述。TAF 编译由 `taffish-core` 完成。

## 核心文件

| 文件 | 作用 |
| --- | --- |
| `i18n.lisp` | 注册 Hub/package 人类消息，并把稳定 plan/status value 映射为本地化表现。 |
| `update.lisp` | 保存本地索引与来源，可选择同步[参数库清单](hub-index-query.md#interface-参数库)。 |
| `catalog-common.lisp`、`catalog-manifest.lisp`、`catalog-fetch.lisp` | 限制读写大小，核验声明，获取清单或逐版 ZIP。 |
| `catalog-cache.lisp`、`catalog-object.lisp` | 复核索引授权，按摘要缓存清单与单件 ZIP。 |
| `catalog-verify.lisp`、`catalog-history.lisp` | 核验 ZIP、发行身份、CWL 和审核记录，防止同一修订的内容变更。 |
| `info.lisp` | 加载 index，解析 package、command、artifact、version。 |
| `search.lisp` | 搜索 index。 |
| `install.lisp` | 安装 hub package。 |
| `install-interface.lisp` | 准备并核验指定版本选中的随包文件或单件 ZIP。 |
| `install-interface-store.lisp` | 按代读取和发布安装资料，保留来源记录及相应审核原件。 |
| `interface-status.lisp`、`interface-upgrade.lisp` | 比较已启用资料与索引推荐，预演或执行[资料更新](hub-maintenance.md#单独更新已安装版本的说明)。 |
| `installed-view.lisp` | 在选定范围内解析安装版本或已核实的别名，核对安装记录、启动器、快照和生效的参数描述。 |
| `flow-help.lisp` | 按源码步骤或声明的槽位，使用本地 `help-v1` 描述查询一个子 App。 |
| `invocation.lisp` | 为 MCP 隔离计划编译本地文件、项目或冻结的 App 源码。见[接口说明](../api/taf-core-api.md#interface-api)。 |
| `uninstall.lisp` | 卸载 package。 |
| `list.lisp` | 列出本地安装内容。 |
| `which.lisp` | 定位命令或安装路径。 |
| `upgrade.lisp` | 计划和执行 outdated/install-all/upgrade/prune 操作。 |
| `diagnostics.lisp` | 共享只读安装/索引证据分类和安全恢复建议。 |
| `repair.lisp` | 对显式 repair 目标安全分类，不放宽来源、身份或路径检查。 |

## index 契约

当前 `hub/info.lisp` 期望本地 index 使用 schema：

```text
taffish.index/v1
```

index 是 hub 系统最关键的外部契约之一。它连接 GitHub/Gitee 发布物、用户本地安装状态、
`taf` 命令查询行为、容器 digest/platform 元数据和声明式 smoke 元数据。

## 版本选择与安全清理

在线目标选择与本地排序是两件事：

- 未指定版本时，包名使用 `packages[name].latest`。命令名优先使用 `commands[command].version`，
  缺失或为 `null` 时回到包的默认版本。产物名锁定精确版本。
- 指定上游版本时，`taf info APP VERSION` 和普通的 `taf install APP VERSION`
  在原文匹配的全部记录中选择整数包装号最高者，包括预发布。详见[查询解析](../../../standards/zh-CN/hub-index-spec.md#查询解析)。
- `latest: null` 表示该包没有默认版本。请显式指定版本或使用精确产物名。选择软件版本时，
  `taf install --all`、`taf outdated` 和 `taf upgrade` 依照包的默认版本，不从索引中挑选最大版本来补缺。
- 精确目标已安装时，版本状态为 current，单独的验证证据决定警告或阻断写入；
  否则保留较新的本地版本，批量维护不自动降级。
- `taf-core/version.lisp` 提供内部统一比较器，供 Hub 排序、别名、维护和 publish
  的诊断性 tag 排序使用。数字段按整数比较：`a.7.10 > a.7.3`、`rc.10 > rc.2`、
  `r10 > r9`。数字主体的正式版高于对应预发布版，build metadata 不影响优先级。
  数字主体不强制三段，也对 `rc10`、`rc2` 这样的后缀进行自然数字比较。
- 其他格式若非数字结构相同，可自然比较；否则只有确定的展示顺序，不视为可靠的
  升级或删除依据。无法可靠判断升级时报告错误，不猜测。排序等价不代表安装身份相同。
- 无版本命令别名仍按上述排序指向本地已安装的最新版本，不依赖 index 是否存在或其 latest。

`prune` 首先要求同源 index.latest 已在本地安装且有效。只读验证保留目标的 wrapper、
冻结快照和 launcher，不执行它们。缺 index、记录、目标或目标损坏时跳过；包含私有
local-project 的包组也跳过，不改为保留本地最大版本。只删除同一规范仓库来源且可靠地
更旧的版本，保护未知/冲突来源、较新版本、顺序不明或排序等价的其他身份。没有构建
验证 manifest 的旧安装不能充当已验证的保留目标或删除候选。维护分组内任一已识别版本未验证、
无效或未知时，整个包受自动清理保护。先在相同作用域运行 `taf doctor hub APP --verbose`，
备份本地修改并确认来源后，再审阅精确版本的 `install --repair --dry-run` 计划。
repair 是显式 opt-in，不由 doctor 触发。`--all --repair` 仅选择已安装 index.latest；
`--all-installed --repair` 选择本地全部已安装版本（含历史版本）。两者都保留已验证的构建，仍可更新资料。
不新装版本或依赖，不升级软件。任一 blocked 目标阻断整批写入。
详见[修复策略](hub-maintenance.md#显式修复)。

`--prune-old` 仅对本次批量选择范围内成功安装或确认目标有效的包应用相同清理规则；
安装失败不进入清理。dry-run 与 MCP planner 不删除文件。清理不删除容器镜像，也不是
依赖感知的垃圾回收：Flow 可能仍明确引用旧命令。使用 `--yes` 前应审阅计划。

## GitHub 与 Gitee

当前项目设计中，GitHub 组织为 `taffish`，Gitee 组织为 `taffish-org`。这两个名字不是同一个，应避免在代码和文档中混用。

Gitee 镜像主要服务中国用户的访问稳定性。hub 系统和系统配置层需要支持 source rewrite 或 index URL 配置，使用户可以在不同网络环境下获得一致的 `taf` 使用体验。

## 与系统配置的关系

Hub 行为会读取系统配置，例如：

1. index URL。
2. source rewrite 规则。
3. GitHub/Gitee host 和 owner。
4. 用户覆盖的环境变量。

这些默认值主要由 `taf-core/system/config.lisp` 维护。hub 文件不应到处硬编码镜像规则。

## 修改指南

修改 hub 系统时应检查：

1. index schema 是否变化。
2. 本地缓存路径是否变化。
3. 安装、卸载、list、which、outdated、upgrade、prune 是否保持一致。
4. GitHub/Gitee 镜像是否都能正确解析。
5. 错误信息是否能帮助用户判断是网络问题、index 问题还是 package 问题。
6. 本地化文本是否仍与 index/install JSON、plan value、source URL 和原始 git/curl 输出隔离。

修改 App 参数描述相关逻辑时，分别核对[参数库同步](hub-index-query.md#interface-参数库)
和[安装流程](hub-install-uninstall.md)。更新参数库不会改写已有安装。
