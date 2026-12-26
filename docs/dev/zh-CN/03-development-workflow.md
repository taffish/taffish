# 开发流程与维护约定

本页记录维护 TAFFISH 源码时的基本流程。它不是用户安装教程，也不是测试报告。

## 开发前先定位层级

改代码前先判断需求属于哪一层：

| 需求类型 | 优先位置 |
| --- | --- |
| 人类语言解析、catalog 与回退 | `taffish-i18n` |
| TAF 语法、参数绑定、编译输出 | `taffish-core` |
| `taffish` 命令行参数和输出格式 | `taffish-cli` |
| 项目创建、检查、构建、运行、发布 | `taf-core/project/` |
| hub index、搜索、安装、卸载、定位 | `taf-core/hub/` |
| TAFFISH home、配置、历史、诊断 | `taf-core/system/` |
| `taf` 子命令分发和 CLI 文本 | `taf-cli` |
| 面向 AI 的保守结构化接口 | `taffish-mcp` |
| 跨模块基础能力 | `vendor/han` |

如果一个改动看起来要同时碰很多层，先确认是不是职责切分不清。TAFFISH 最重要的维护原则之一是：语言核心保持干净，上层生态逻辑放在 `taf-core`。

## 推荐阅读路径

修 `taffish-core` 时，建议按顺序读：

```text
package.lisp
model.lisp
lexer.lisp
parser.lisp
input.lisp
binder.lisp
emitter/model.lisp
emitter/registry.lisp
emitter/builtins/*.lisp
compiler.lisp
main.lisp
```

修 `taf-core` 时，建议先看：

```text
package.lisp
project/common.lisp
system/home.lisp
system/config.lisp
```

再进入具体子系统，例如 `project/check.lisp` 或 `hub/info.lisp`。

## 更新 Han

`vendor/han` 应完整对应[核验过的同一提交](han/README.md)。核对两份 ASDF 系统声明的最低版本，用新 Lisp 进程重建，分别运行 [Han 自测](build-from-source.md)和 TAFFISH 测试。迁移到 0.5 时，加入包含方括号、反斜杠的路径。在 CLI、项目编译和 MCP 中核对实际选中的文件，另测历史追加、锁竞争及回调报错。即便退出码为零，也可能选错文件。

在 x86-64 Linux 上验收 Han 0.5.1 时，分别核对[构建要求](build-from-source.md#需求)和[目标主机的运行条件](../../../install/README-CN.md#linux-运行条件)。验证进程启动、已安装 App 查询和调用预览。逐项核对结果，尤其要区分 `not-installed` 和 `inspection-failed`。

升级和回退测试使用独立的 home。切换前停止旧写入进程，恢复写入前核对原有历史文件与锁的名称。见[升级检查](../../../install/README-CN.md#升级和移除)。

## 修改后的自查问题

每次修改后至少自问：

1. 这个改动是否改变了公开 API？
2. 是否改变了 `.taf` 到 shell 的输出契约？
3. 是否改变了 `taffish.toml`、hub index、config 的格式或默认值？
4. 是否需要同步更新 README、completion、install 脚本或文档？
5. 是否会影响 GitHub 与 Gitee 镜像场景？
6. 是否意外翻译或改变了 JSON、生成 shell、命令 token、MCP schema 等机器接口？

## 测试说明

Common Lisp 单元测试是实现变更的第一道检查：

```sh
sbcl --load load-taffish.dev.lisp \
  --eval '(multiple-value-bind (passed failed) (han.test:run-all-tests) (han.host:quit (if (and (plusp passed) (zerop failed)) 0 1)))' \
  --quit
```

如果改动影响 CLI、生成 shell、项目、Hub、进程或交付程序，从仓库根目录构建三个命令后，用它们的实际路径运行完整外测。

```sh
work=$(mktemp -d) &&
sh test/ci-build.sh "$work/bin" &&
./test/run-tests.sh \
  --taf "$work/bin/taf" \
  --taffish "$work/bin/taffish" \
  --taffish-mcp "$work/bin/taffish-mcp"
```

`test/ci-build.sh` 使用独立的 SBCL 构建流程。若修改了 `load-taffish.lisp` 或配套构建脚本，还应在各平台运行对应的[加载器测试](../../../test/loader-build.py)。测试在临时源码副本中构建，检查同轮缓存复用、单个命令重建，以及编译出错后原有程序是否保留。

```sh
# macOS 上使用 SBCL
python3 -I test/loader-build.py sbcl

# Linux 上使用 LispWorks
python3 -I test/loader-build.py lispworks
```

宿主、进程、路径或流的改动需要在 macOS/SBCL 和 Linux/LispWorks 上验证。公开 CI 还会在 Apple Silicon macOS 上用 CCL 构建并测试三个命令。维护者在 Linux 上另行验证商业 LispWorks 构建。

运行器从 `taffish.asd` 推断版本并隔离宿主状态。修改入口或错误报告时，可以在同一条命令末尾加 `--filter cli-boundary/` 运行定向回归。[外部测试指南](../../../test/README.md)

这些回归用例检查启动失败、编译器诊断、不可用的输出流、中断和 MCP 恢复。探测保留控制终端并设置
超时。运行时启动时可能重用已关闭的描述符编号，因此写入失败测试应使用只读描述符或
断开的管道等可靠条件，不能假定关闭 stdout/stderr 就一定会失败。

## 发布证据

为 0.13.1 验收正式载荷时，按[构建指南](build-from-source.md#二进制冒烟测试)校验已签名的包外清单，用严格 GPG 模式安装本机平台包，再对安装所得的三个程序运行完整外测。在两个平台分别验证从已签名的 0.13.0 沿用原范围和前缀升级。记录测试平台、程序摘要、测试结果与安装收据，供本版本发布验收使用。

验收[随包 Skill](../../../test/README.md#bundled-skill) 时，分别检查自定义前缀安装和标准个人安装。核对各链接实际指向的副本，并通过启动脚本确认服务模式。共享系统还需用普通账户验证能否访问。

程序和压缩包的校验和随各自的签名清单分发。公开 Release 正文说明用户可见的变化和升级注意事项。打标签前核对候选提交的 CI，发布后再从 GitHub 和 Gitee 的实际标签入口验证安装。

## 文档同步

[taffish.asd](../../../taffish.asd) 列出的五份英文规范会编入 [MCP 参考资源](../../../taffish-mcp/reference.lisp)。修改其中任何一份时，同步核对译文，重新构建 `taffish-mcp`，在上面的外测命令中加上 `--filter taf-system/mcp-reference`，用新程序与同一份源码核对。

新增文件或改变模块职责时，请同步更新：

1. [ASDF 系统与模块地图](01-asdf-system-map.md)
2. 对应模块 README
3. 相关标准文档

如果只是内部实现优化，可以只在对应模块的“实现要点”或“修改指南”里补充。

## 文档公开状态

`docs/` 是公开源码仓库的一部分。请把它视为需要维护的契约表面：避免私人笔记、过期的临时判断，以及未公开的研究或合作细节。行为发生变化时，应在同一个变更中同步更新相关开发者文档、规范文档或架构文档。
