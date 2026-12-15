# hub/install、uninstall

`hub/install.lisp` 和 `hub/uninstall.lisp` 管理 TAFFISH app 的本地安装状态。

## install 的作用

`hub-install` 把 hub index 中的一个 package/version 安装到 TAFFISH home：

1. 解析 query 和 version。
2. 解析 source URL，并应用 source rewrite。
3. 解析依赖。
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
  generations/<id>/
    interface.cwl
    provenance.json
```

用户安装的启动器位于用户 home 下，系统安装则使用配置的系统命令目录。用户安装的相对路径如下。

```text
bin/<artifact-name>
bin/<command-name>
```

带版本的启动器指向指定版本。无版本别名指向同一作用域和命令目录内该命令已安装的最高版本，不受索引推荐版本影响。安装成功表示已构建命令，实际运行需另用带版本的启动器验证。

## 安装后的参数资料检查

`hub/install-interface.lisp` 核对安装身份，优先采用随包的 `docs/interface.cwl`。
源码原文须与冻结快照一致，并通过共享静态检查，状态为 `ready`。遇到模板、无效文件
或暂不支持的 profile 时报告原因，不从参数库替换。已安装的旧描述保留原 profile，
不能按 [`help-v1`](../../../standards/zh-CN/taffish-project-spec.md#app-参数描述) 重新解释。

对于固定了 Git 提交的源码，提交中的普通文件须与安装原文逐字节相同，检出过滤器也不能改变原文。提交中没有的忽略文件不能作为随包描述。确认原件缺失后才可查询同一作用域的[本地参数库](hub-index-query.md)。旧版没有本地 Git 对象时，仅在源码和冻结快照均缺文件且收据能证明提交的情况下查询。
规范仓库、包名、含 `-rN` 的完整包装版本、命令及已核实的源码提交须全部匹配。
检查过程离线核验命中的 CWL 和审核记录。资料缺失或校验失败不会回滚已成功的 App 安装。
可用 `taf update` 刷新库，再用 [`taf install APP VERSION --repair`](hub-maintenance.md)
为已装版本补齐资料。普通安装仍保留同版本重复安装保护。

`hub/install-interface-store.lisp` 将原文字节与来源记录保存到同一代目录，最后原子切换
`interfaces/current.json`。即使移走共享库，安装副本仍可读取。卸载时随对应版本的安装根
删除副本，共享库保持不变。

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

`force-p` 允许替换已存在 install root 或 launcher。`dry-run-p` 只返回计划结果，不克隆、不构建、不写文件。

安装预演的每项结果增加 `:path-effects`、`:install-dependencies-p` 和 `:dependency-preview`。预演只根据本地索引和路径检查直接依赖，不刷新别名。对应的 JSON 字段和判断范围见[安装与卸载预演](../../../standards/zh-CN/mcp-interface-spec.md#安装与卸载预演)。

安装失败时会清理已写 launcher 和 install root，避免半安装状态。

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

如果多个版本匹配且没有指定 version-id，会要求用户明确版本。

## 修改指南

修改 install/uninstall 时要检查：

1. `install.json` schema 是否仍和 list/which/uninstall 兼容。
2. alias 刷新是否正确处理多版本。
3. source rewrite 是否只在 config 层定义。
4. 失败清理是否完整。
5. 递归依赖是否能避免循环。
6. dry-run 是否不产生副作用。
7. source commit 校验是否仍发生在 `project-build` 之前。
