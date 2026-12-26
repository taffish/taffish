# 为 Tool 和 Flow 编写 help-v1 参数描述

[English](../en/help-v1-examples.md) · [项目规范](taffish-project-spec.md#app-参数描述) · [参数转发](argument-passing.md)

从 TAFFISH 0.13.0 起，`taf new` 会创建 `docs/interface.cwl`。先核实该包装版本实际提供的命令、输入和结果，再把模板改为英文的 `help-v1` 描述。以下虚构项目只演示写法，仓库地址用于匹配身份。无需下载、安装或运行示例 App。

## 准备练习目录

在 TAFFISH 源码仓库根目录用同一个 shell 依次操作。先确认 `taf` 和 `taffish` 都是 0.13.1。命令只在新建的临时目录中写入练习项目。

```sh
repo=$PWD
work=$(mktemp -d) && cd "$work" || exit 1
taf new contract-demo --tool --version 0.1.0
taf new greetings --tool --version 0.1.0
taf new counter-flow --flow --version 0.1.0
```

生成的 `template` 可以通过 `taf check`。发布预演就要求 `ready`，且发布所选提交须包含相符的描述。下面两个 Tool 保留了脚手架中的占位程序，便于观察静态检查能验证到哪一步。

## 单入口 Tool 如何处理零值

打开[计数器原件](../../../test/taf-project/interface-v1.cwl)，从 `#main` 的 `count` 用法找到 `zero` 示例。省略 `sample_count` 时 CWL 填入 1，显式给 0 时保留 0，对应参数为 `--count 0`。`quiet` 默认为 false，启用时才发出 `--quiet`。`outputs: []` 表示没有声明 CWL 收集端口。实际结果去向写在 `taffish:form.results` 中，本例为标准输出。

```sh
cp "$repo/test/taf-project/interface-v1.cwl" contract-demo/docs/interface.cwl
(cd contract-demo && taf check)
```

## 多入口 Tool 如何选择子命令

[问候工具](../examples/greetings.cwl)把项目身份和证据写在根对象里，`$graph` 中的 `#hello` 和 `#bye` 各有自己的固定命令词、用法和结果。要告别就选 `#bye`，其 `baseCommand` 为 `["taf-greetings", "bye"]`。该工具没有默认操作，调用方必须选一个入口。`#main` 只用于有依据的主操作或真实的帮助入口。

```sh
cp "$repo/docs/standards/examples/greetings.cwl" greetings/docs/interface.cwl
(cd greetings && taf check)
```

## Flow 如何固定子命令

先把 `counter-flow/src/main.taf` 的内容替换为下面两行。只在练习项目中操作。

```taf
<taffish>
[[taf: taf-contract-demo-v0.1.0-r1 --count 3 ]]
```

在 `counter-flow/taffish.toml` 末尾添加以下一节。版本要包含包装修订。若已有 `[dependencies]`，合并条目即可。

```toml
[dependencies]
taf-contract-demo = "0.1.0-r1"
```

```sh
(cd counter-flow && taf check && taffish src/main.taf > fixed.sh)
```

打开 `counter-flow/fixed.sh`，找到包含 `taf-contract-demo-v0.1.0-r1 --compile --count 3` 的子步骤。这里仍在使用模板。给这个固定调用写描述时，保留 Flow 的用法和结果，`entry.dispatch` 设为 `flow`。没有向用户开放参数块，就省略 `slots`。子工具的选项、默认值和规则由子工具维护。

## Flow 如何开放一个步骤参数槽

现在用下面的内容替换 `counter-flow/src/main.taf`，依赖保持不变。`<(@:)count>` 声明参数块，`::(@:)count::` 决定这组参数传到哪里。

```taf
ARGS
<(@:)count>
RUN
<taffish>
[[taf: taf-contract-demo-v0.1.0-r1 --count 3 ::(@:)count:: ]]
```

```sh
cp "$repo/docs/standards/examples/counter-flow.cwl" counter-flow/docs/interface.cwl
(cd counter-flow && taf check &&
  taffish src/main.taf > plain.sh &&
  taffish src/main.taf @count: --quiet @: > quiet.sh)
```

检查 `plain.sh` 和 `quiet.sh` 的子命令。前者保留 `--count 3`，后者在它后面追加 `--quiet`。这里仅生成 shell 文本。对照[完整 Flow 描述](../examples/counter-flow.cwl)中的 `taffish:form.slots` 逐项核实。

| 字段 | 在这个 Flow 里怎么读 |
| --- | --- |
| `key`、`marker`、`uses` | `count` 是槽键，`@count:` 是起始词，`@:` 结束参数块。槽用于父入口的 `three` 用法。即使调用同一个子工具，不同步骤也要分槽。 |
| `target` | 用 `repository`、`appName`、`version`、`command` 和 `entry` 一起定位子工具 `contract-demo` 的 `0.1.0-r1` 版 `#main`，不能猜测最新版本。 |
| `provided` | `sample_count` 是子入口的输入。父 Flow 已传入 3。再次给 `--count` 会怎样仍需核实，因此 `rules` 为 `partial`，`gaps` 只对这个槽提示复核。 |

无法确定目标时，保留已知的转交方式，省略 `target` 和 `provided`。在 `taffish:coverage.gaps` 增加单独的 `impact=review` 缺口，用 `slots` 只列这个槽键，并相应降低受影响维度的覆盖程度。若无法确保参数能忠实转交，再记录 `binding` 缺口。

`slots` 本身不生成参数。查询[已安装的 Flow 子步骤](mcp-interface-spec.md#查看-flow-子步骤)时，带上父描述摘要、入口、用法和槽键。`slotResolution.helpResolved` 仅表示找到了匹配的子帮助。使用返回的 `helpQuery` 继续查询，逐层保留 `trail`。父级预览无法证明子步骤已收到参数或获准执行。

## 用于真实项目之前

三个项目最后一次 `taf check` 都应显示 `ready`。这里的 `complete` 只覆盖虚构功能。真实项目还要核实封装器的帮助、版本查询和编译预览等入口。已知有遗漏时，入口覆盖应标为 `partial`。把每个入口和基础用法与对应版本的帮助、实际分派和输出对照，检查省略值、边界值、文件写入与覆盖风险。把只编译的结果与实际运行记录分开保存。模板、占位程序和示例证据都不能直接用于真实发布。
