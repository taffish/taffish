# taf-core

`taf-core` 是 `taf` 命令背后的业务核心。它把 `taffish-core` 的编译能力扩展为项目、构建、运行、hub、安装、配置和诊断工作流。

## 作用

`taffish-core` 解决“如何把 TAF 编译成 shell”，而 `taf-core` 解决“如何把 TAF 作为一个可分发、可安装、可运行、可维护的应用生态来使用”。

## 系统位置

```text
taffish-core
  -> taf-core
  -> taf-cli / taffish-mcp
```

`taf-core` 调用 `taffish-core` 完成编译，供 `taf-cli` 和 `taffish-mcp` 使用。
语言核心不依赖本地安装状态。

## 子系统

| 子系统 | 路径 | 作用 |
| --- | --- | --- |
| project | `project/` | 创建、检查、编译、构建、运行和发布 App，校验参数描述并规划调用参数。 |
| hub | `hub/` | 更新 Index 和参数库，查询和管理本地安装，读取经核验的 App 参数描述。 |
| system | `system/` | home 目录、配置、历史、诊断。 |

## 公开 API

慢操作内部共用[命令状态提示](command-progress.md)，不新增公开 API，也不改变机器结果。

按用途划分，`taf-core/package.lisp` 的主要导出如下。

| 类别 | 示例 |
| --- | --- |
| 项目能力 | `project-new`、`project-check`、`project-compile`、`project-build`、`project-run`、`project-publish` |
| hub 能力 | `hub-update`、`hub-info`、`hub-search`、`hub-install`、`hub-install-all`、`hub-outdated`、`hub-upgrade`、`hub-prune`、`hub-uninstall`、`hub-list`、`hub-which` |
| [App 接口与 Flow 帮助](../api/taf-core-api.md#interface-api) | `installed-interface-view`、`evaluate-interface-invocation`、`plan-interface-invocation`、`flow-step-help`、`flow-slot-help` |
| 系统能力 | `system-config`、`system-config-path`、`system-config-init`、`system-doctor`、`system-history`、`system-record-history-event` |

完整导出以 `taf-core/package.lisp` 为准。`decode-utf8-octets` 和 `compile-isolated-invocation`
等内部适配接口供模块间调用。后者为 MCP 计划编译本地源码，不执行程序。

## 设计边界

`taf-core` 是业务层，但仍然应该保持清楚边界：

1. 项目元数据检查放在 `project/check.lisp`。
2. hub index schema 和 package 解析放在 `hub/info.lisp` 等 hub 文件。
3. 配置默认值和来源合并放在 `system/config.lisp`。
4. 文件系统目录约定放在 `system/home.lisp`。
5. CLI help、参数解析和子命令分发属于 `taf-cli`；业务层人类消息应放在拥有其语义的
   `taf-core` renderer 附近，并通过 `taffish.i18n` 渲染。
6. 人类本地化不能改变 JSON、持久化状态、生成 shell、外部进程输出或 MCP 投影。

## 相关专题

- [项目系统](project-system.md)
- [project/common 与 package](project-common.md)
- [project/new](project-new.md)
- [project/check](project-check.md)
- [project/compile 与 project/run](project-compile-run.md)
- [project/build](project-build.md)
- [project/publish](project-publish.md)
- [Hub 系统](hub-system.md)
- [hub/update、info、search](hub-index-query.md)
- [hub/install、uninstall](hub-install-uninstall.md)
- [hub/outdated、install-all、upgrade、prune](hub-maintenance.md)
- [hub/list、which](hub-list-which.md)
- [系统层](system-layer.md)
- [system/home 与 config](system-home-config.md)
- [system/history 与 doctor](system-history-doctor.md)
