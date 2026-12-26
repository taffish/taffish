# TAFFISH 文档

[English](README.en.md) · [项目首页](../README-CN.md) · [0.13.2 发布说明（英文）](releases/v0.13.2.md)

## 从这里开始

使用 TAFFISH 0.13.2 时请以本版仓库内的说明为准。独立维护的[快速开始教程](https://github.com/taffish/taffish-docs/blob/main/zh/quick-start.cn.md)可能仍以早期版本为例。

| 我想做什么 | 建议从哪里开始 |
| --- | --- |
| 第一次使用 | 先[安装核心命令](../README-CN.md#快速安装)，再[试用带版本的 App](../README-CN.md#首次使用)。 |
| 校验或升级 | 先[核验平台包](../install/README-CN.md#发布验签)，再[升级核心命令](../install/README-CN.md#升级和移除)。如果安装器拒绝替换命令，请[核对路径和收据](../install/README-CN.md#核对命令路径和安装收据)。 |
| 更新 Hub 索引或已安装的 App | [刷新索引、修复 App 参数资料或预览 App 升级计划](../README-CN.md#更新与升级)。 |
| 请 AI 助手查工具或核对结果 | 用 [Reproducible Bioinformatics Skill](dev/zh-CN/taffish-mcp/usage.md#直接使用随包-skill) 查询指定版本的用法、比对结果或整理交接材料。参见[个人和共享 Skill 链接](../install/README-CN.md#agent-skill)。 |
| 通过 MCP 连接 AI 客户端 | [配置只读连接](dev/zh-CN/taffish-mcp/usage.md#先以只读模式连接)，查看已安装 App 的帮助并预览调用。运行符合条件的计划还需单独配置执行环境，并逐项人工批准。 |
| 封装 Tool 或 Flow | 对照[项目规范](standards/zh-CN/taffish-project-spec.md)练习编写 [help-v1 参数描述](standards/zh-CN/help-v1-examples.md)。开放步骤参数槽前，先核对[参数转发](standards/zh-CN/argument-passing.md)。 |
| 发布 App | 按[发布流程](architecture/zh-CN/app-release-lifecycle.md)和[合规性检查清单](standards/zh-CN/conformance-checklist.md)逐项验收。 |
| 维护 TAFFISH | 阅读[开发者手册](dev/README.zh-CN.md)、[从源码构建](dev/zh-CN/build-from-source.md)或[安装器手册](../install/README-CN.md)。 |

## 文档范围

这里优先记录四类内容：

1. 代码架构：ASDF 系统、包、模块、文件之间的职责边界。
2. 规范草案：TAF 语言、项目格式、Hub index、安装元数据、配置、运行环境等系统契约。
3. 系统架构：GitHub/Gitee 组织、Hub、index、发布、镜像和生态运行方式。
4. 开发流程：修改某个模块时应该读哪里、保持哪些不变量、如何避免破坏上下游。

这个目录不替代官网或公开 Hub 用户指南。公开教程、系统管理员指南、app 作者指南和
应用级示例位于 `taffish/taffish-docs` 或专门的生态仓库；论文叙事不放入当前源码树。

## 入口

- [开发者手册](dev/README.zh-CN.md)
- [TAFFISH 规范草案](standards/README.zh-CN.md)
- [TAFFISH 系统架构](architecture/README.zh-CN.md)
- [TAFFISH 0.13.2 发布说明（英文）](releases/v0.13.2.md)
- [TAFFISH 0.13.1 发布说明（英文）](releases/v0.13.1.md)
- [TAFFISH 0.13.0 发布说明（英文）](releases/v0.13.0.md)
- [TAFFISH 0.12.0 发布说明（英文）](releases/v0.12.0.md)

英文入口：

- [Developer Manual](dev/README.en.md)
- [TAFFISH Specification Draft](standards/README.en.md)
- [TAFFISH System Architecture](architecture/README.en.md)

## 写作原则

每一篇开发文档都应该先回答“这部分代码为什么存在”，再回答“它导出了什么 API”。只列函数名通常是不够的，因为 TAFFISH 的关键复杂度来自模块之间的契约，而不是单个函数本身。

规范文档则应先回答“TAFFISH 对外或对生态承诺什么”，再说明当前参考实现如何满足该承诺。规范可以引用实现，但不应被具体文件结构绑死。

系统架构文档应回答“TAFFISH 生态由哪些仓库、组织、索引、镜像和发布链路组成”。它可以引用规范和开发文档，但重点不是代码实现，也不是单个 schema 的字段定义。

推荐顺序是：

1. 作用。
2. 系统位置。
3. 上下游交互。
4. 核心数据结构或不变量。
5. 公开 API。
6. 实现要点。
7. 修改指南。

## 状态说明

这是一套活文档。它应该随着源码一起演进，而不是等项目完成后再补写。当前已经包含
成对的中英文开发者、规范和架构文档。新版发布说明以英文撰写。普通用户公开文档位于独立的
`taffish-docs` 仓库；这里后续应继续补充贴近源码的实现专题、测试契约和 release runbook。
