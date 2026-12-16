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
4. system config 中的 `index-url`。
5. `%default-index-url`。

下载使用 `curl`。实际选中的索引 URL 决定走官方 GitHub 还是 Gitee。
本地索引全程离线，自定义 HTTP(S) 索引不能引导参数库请求。取件位置、镜像和离线规则见[索引规范](../../../standards/zh-CN/hub-index-spec.md)。

CLI 在同一索引写锁内保存来源记录与索引。两者不匹配时暂停采用新资料。批量安装复用已验证的库前也会复查来源。第 7 代检查器核对 `help-v1` 说明是否为空，包括只含 Unicode 空白的情况。第 1 至 6 代收据的摘要历史仍保留。采用对应快照前须完整复核，包括离线查询和回退。只读复核不改写收据。缺少 `nested_bindings_checked` 的收据也须复核。大小与 SHA-256 匹配的 ZIP 仍可复用。

自定义 HTTP(S) 索引沿用用户的 curl 客户端配置，包括镜像要求的 User-Agent。代理可通过 HTTP 203 返回完整索引，正文和大小按 HTTP 200 的相同规则检查。官方 GitHub 和 Gitee 取件使用内置传输配置。

## interface 参数库

`taf update` 显式传入 `:sync-interface-catalog t`。其他调用方默认只更新索引，包括 MCP 工具 `taffish_update_index`。
`:verbose` 只控制是否展示进度和摘要。

| 模块 | 职责 |
| --- | --- |
| `catalog-common` | 提供索引路径、有大小限制的读写、严格 JSON 解码和写锁。 |
| `catalog-manifest` | 校验固定提交的 URL、文件位置、数量与分片表顺序。 |
| `catalog-fetch` | 获取整包或分片，核对长度和 SHA-256。 |
| `catalog-verify` | 逐版对照索引与来源表，核对 ZIP 精确成员集合、审核记录，并复用项目检查器校验 CWL。 |
| `catalog-cache` | 核对收据、复用已校验对象、切换参数库指针。 |

首次同步可能需要下载整套参数库，2026 年 12 月的样本约为 20 MB。
已核对大小和 SHA-256 的相同 ZIP 可以复用。重复同步同一份已批准快照时，重新核对元数据与索引身份，无须逐份重解析 CWL。
更新过程不改动已安装的 App。

仅显式启用同步时，返回值增加 `:interface-catalog`，其中 `:status` 为 `:not-advertised`、`:updated`、`:unchanged`、`:failed` 或 `:superseded`。
索引更新失败时 CLI 退出码为 1。保存索引后参数库更新失败，CLI 向 stderr 发出警告，退出码为 0。
使用新库前应核对实际启用的快照代号。同步失败保留原指针。索引在官方与本地来源之间切换后，新安装与修复须等同类来源的参数库同步成功才能采用其中的描述。已安装的副本仍可使用。

每次激活的快照携带累积摘要表 `history.json`，收据绑定其 SHA-256，`current.json` 指向该收据。表中按官方、本地来源分别保留清单地址及其 SHA-256、每个完整发布身份加描述修订的 CWL 原文 SHA-256。当前 ZIP 缺失仍须核对这些记录，历史摘要受损时停止激活。

升级早于摘要表的开发版缓存时，从当前指针选定的收据和已验证的归档目录建立起始记录。如果旧 ZIP 缺失，可用原快照或经过同一摘要认证的 `catalog.json` 恢复依据。未被指针选定的快照目录不能证明当时完成过激活。

## index 文件位置

在某个 TAFFISH home 下：

```text
index/current.json
index/snapshots/index-<timestamp>.json
```

`current.json` 是 Hub 查询命令的默认读取对象，快照用于保留历史索引。
参数库的独立指针与 ZIP 存储位置见 [home 布局](../../../standards/zh-CN/system-home-spec.md)。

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

## version 排序

`%hub-version-id-newer-p` 调用 `taf-core/version.lisp` 中的 `%compare-version-ids`。优先级相同时，用 ID 字符串为展示和本地别名确定顺序。排序等价的两个安装身份仍然不同。见[版本选择与安全清理](hub-system.md#版本选择与安全清理)。

## hub/search

`latest` 为 `null` 或无法解析到版本记录时，`%hub-search-package` 回退到包条目。搜索命中的包可能没有可用的默认版本。已知版本时，可用 `taf info demo 0.1.0-r1` 这样的完整版本查询。

search 会：

1. 把 query 按空白切成多个 term。
2. 从 package、command、kind、version、repo、container image 等字段收集搜索域。
3. 要求所有 term 都能在某些字段中命中。
4. 按评分排序。
5. 支持 limit 和 JSON 输出。

评分大致偏好：

1. package name。
2. command name。
3. kind。
4. version。
5. repository。
6. container image。

## 修改指南

修改 hub index/query 层时要检查：

1. index schema 是否变化。
2. `hub-install` 是否仍能使用 `hub-info` 的解析结果。
3. package、command、artifact 三种 query 是否都保持可用。
4. GitHub/Gitee index URL 是否由 config 层统一管理。
5. JSON 输出是否适合脚本消费。
