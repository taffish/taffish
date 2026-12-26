# taf-core API

`taf-core` 是 `taf` 命令背后的业务 API。它覆盖项目、hub、系统三类能力，其中不少函数会读写文件、运行外部命令、操作 git 或安装 app。

## 默认值变量

稳定性：半稳定。

| 变量 | 说明 |
| --- | --- |
| `*default-github-host*` | 默认 GitHub host，当前 `github.com`。 |
| `*default-github-owner*` | 默认 GitHub owner，当前 `taffish`。 |
| `*default-container-registry*` | 默认容器 registry，当前 `ghcr.io`。 |
| `*default-docker-base-image*` | `taf new NAME --tool --docker` 的默认 base image。 |
| `*default-index-repository*` | 默认 index repository。 |
| `*default-index-branch*` | 默认 index branch。 |

这些变量影响默认 repo、image、index URL。修改会影响新项目和 hub 默认行为。

## Project API

### `taf.core:project-new`

稳定性：稳定。

```lisp
(taf.core:project-new name args)
```

作用：创建 taf-app 项目骨架。

副作用：创建目录和文件。

返回：当前主要通过 stdout 报告结果，返回值不作为稳定契约。

常见错误：

1. project name 非法。
2. 目标目录已存在。
3. version/release/license/repo 非法。

### `taf.core:project-check`

稳定性：稳定。

```lisp
(taf.core:project-check &optional start-dir verbose dependency-check-p)
```

读取项目和主 TAF，若有 `docs/interface.cwl` 则对其做静态检查。缺少描述或使用合法模板可通过，描述无效或含不支持的能力会报错。

返回字段包括：

```text
:root-dir :toml-file :name :kind :version :release :license
:repository-url :command-name :main-path :main-file :help-file
:target-dir :runtime-pipe :runtime-command-mode :container-image
:dependencies :smoke :dockerfile :container-build-platforms
```

检查通过时，`:interface-status` 为 `:missing`、`:template` 或 `:ready`。文件存在且有效时，还会返回 profile、描述修订号、入口覆盖情况和 SHA-256。两个保留字段 `:interface-stale-translations` 和 `:interface-binding-notes` 分别固定为 `0` 和 `nil`。检查失败时会报错。[项目检查结果](../taf-core/project-check.md#输出-project-plist)

副作用：默认 verbose 时打印摘要，不修改文件。

### `taf.core:project-compile`

稳定性：稳定。

```lisp
(taf.core:project-compile &optional args start-dir &rest options)
```

作用：编译项目 main TAF，返回 shell string。

支持 option：

```lisp
:container-backend
```

副作用：无文件写入，但会探测外部命令和 CPU 数。

### `taf.core:project-run`

稳定性：稳定。

```lisp
(taf.core:project-run :args args
                      :start-dir start-dir
                      :container-backend backend
                      :input input
                      :output output
                      :error-output error-output)
```

作用：编译项目 TAF 到临时 shell 并运行。

副作用：创建并清理临时目录，执行 shell。

返回：

```lisp
(:exit-code code :stdout stdout :stderr stderr)
```

### `taf.core:project-build`

稳定性：稳定。

```lisp
(taf.core:project-build :command-p t
                        :image-p nil
                        :backend backend
                        :user-home user-home
                        :system-home system-home
                        :start-dir start-dir
                        :verbose t)
```

作用：构建 command wrapper 和可选 container image。

副作用：

1. 写入 `target/`。
2. 复制 source snapshot。
3. chmod wrapper。
4. 对 flow 项目可能重写 `[dependencies]`。
5. `:image-p t` 时运行 Docker 或 Podman build。

command-wrapper 产物通过私有 build manifest 建立内容身份。未变化且有效的
wrapper/snapshot 会直接返回，不重写两项产物；重建替换通过 staging 完成，失败时恢复
最后一个有效产物对。即使命令构建返回 `:up-to-date`，Flow 依赖同步也可能已在检查前
改写 `taffish.toml`。

返回：

```lisp
(:project project :command command-result :image image-result)
```

command plist 保留原有字段，并以 additive 方式报告 `:status`、`:source-sha256`、
`:wrapper-sha256` 与 `:manifest-file`。

### `taf.core:project-publish`

稳定性：半稳定。

```lisp
(taf.core:project-publish :start-dir start-dir
                          :dry-run t
                          :build-p nil
                          :channel :latest
                          :prompt-p nil
                          :create-repo-p nil
                          :repo-visibility :public
                          :lock-repo-p t
                          :release-p nil
                          :remote-tags remote-tags
                          :commit-message message
                          :verbose t)
```

作用：发布项目到 GitHub。

默认 `:dry-run t` 仅检查发布条件，不执行发布。预演和发布均须有[状态为 ready 的 `help-v1` 描述](../taf-core/project-publish.md)。

发布不要求当前版本高于历史版本。`:release-p t` 时，`:channel :latest`（默认）
创建正式 GitHub Release 并标记为 Latest；`:pre` 创建 GitHub prerelease 且不设置
Latest；`:no-latest` 创建正式 Release 但不设置 Latest。`:release-p nil` 仍然只发布 tag。

非 dry-run 副作用：

1. git init。
2. git remote add。
3. git add/commit/tag/push。
4. 可选 gh repo create。
5. 可选 gh release create。
6. 仓库预检通过后，在构建或修改本地 Git 仓库前，将[发布事务记录](../taf-core/project-publish.md#publish-journal)写入 TAFFISH 用户目录。

若首次仓库预检失败且此前没有事务记录，可修正选项后用 `:dry-run t` 重新预演。
已有事务仍须保持发布意图一致，包括 `:create-repo-p`。

安全说明：TAFFISH 不接管 GitHub 登录。认证必须由用户在外部完成。

发布内部使用 inspect/ensure 状态机。中断后使用相同参数再次调用会继续匹配的半完成
发布；commit、tag、repository、policy 或 Release 身份冲突时会停止且不覆盖。返回值
保留旧字段，并增加 `:outcome`、`:phases`、`:resumed-p`、`:complete-p`、
`:journal-file`、`:warnings` 与 `:build-status`。`:build-p t` 时会在 commit 前确保
build；匹配的发布 commit/tag 身份建立后会跳过重建。

续跑必须保持相同渠道与 Release 意图。已有匹配 Release 不会被修改，也不会从后续发布
抢回 Latest。旧返回字段 `:remote-latest` 仅是远端 tag 排序诊断，不代表 GitHub Latest，
也不用于决定是否允许发布。

## Interface API

安装视图、参数规划与 Flow 帮助属于半稳定接口，隔离编译和字节解码供内部适配使用。
这些 Lisp 接口可独立于 [MCP 契约](../../../standards/zh-CN/mcp-interface-spec.md)演进。

```lisp
(taf.core:installed-interface-view target &key version (scope :user) user-home system-home)
(taf.core:evaluate-interface-invocation document entry scenario values &optional context)
(taf.core:plan-interface-invocation document entry scenario values &optional context)
```

1. 先读取选定的安装版本。仅 `:status :ready` 返回经过本机核验的 `:document`。同时保留该安装的 profile、描述修订、来源、`:sha256` 和 `:provenance-sha256`。来源记录变化时 CWL 摘要可能相同。读取全程离线，不修复安装。
2. 在已核实的 `help-v1` 描述里选择入口 ID 和用法键。`values` 为以输入 ID 为键的 JSON 对象。判定器返回 JSON 对象，包含有效输入、规则结论、已知的逻辑命令词、风险、缺口及诊断。交互或流信息缺失时，计划可能受限。
3. 用规划器获取封装命令参数。检查返回 plist 中的 `:status`、`:diagnostics`、`:assessment` 及可能存在的 `:collection-restriction`。参数计划就绪不授予执行权限，规划过程不运行命令。

资料可用时，`:review` 的 `"verified"` 表示已核验 v2 库审核原件，`"approved"` 表示旧版库凭据记录了通过审核，`"not-attested"` 表示随包文件没有这项证明。有审核摘要时可读取 `:review-sha256`。

两个调用均要求事先通过校验的 `ready` 描述。遇到未知 profile 字符串，判定器报错，规划器返回 `:status "unsupported"` 和空 `:argv`。缺少 profile 或其值不是字符串时，规划器返回 `:status "invalid"`。两者均不能代替整份文件的校验。

数值的原始写法影响判断时，在 `taf.core:with-interface-number-tokens` 中读取描述、输入并完成判定。用 `taf.core:parse-unique-json` 读取输入对象。`taf.core:interface-number-lexemes` 和 `taf.core:interface-default-lexemes` 可取回本次读取记录的数值原文。不能根据已舍入的数值反推原文。

### `taf.core:flow-step-help`

```lisp
(taf.core:flow-step-help step &key (scope :user) entry scenario user-home system-home)
```

从 [`analyze-taf-flow`](taffish-core-api.md#taffishcoreanalyze-taf-flow) 的结果中取一个
步骤的 plist，指定本地安装范围（`:user` 或 `:system`），可选传子 App 的入口 ID
和用法键。查询时会将 `:user-home` 和 `:system-home` 传给 `installed-interface-view`。
未指定所选范围的根目录时，进程按原有规则选择目录。根据返回 plist 的 `:status` 判断下一步。

| 状态 | 含义 |
| --- | --- |
| `"dynamic"` | 没有可按字面查询的 App 命令。 |
| `"unavailable"` | 本地没有可核实的 `help-v1` 描述，查看 `:reason`。 |
| `"select-entry"` | 未选定唯一入口，查看 `:candidates`，候选列表可能为空。 |
| `"observations"` | 查看 `:help-query`、`:inputs` 和 `:unresolved-from`，判断能静态匹配哪些选项。 |

入口匹配后，未知用法会引发错误。此查询无法验证 shell 运行时会解析到哪个命令，
也不能确认 App 会接受这些参数。

### `taf.core:flow-slot-help`

```lisp
(taf.core:flow-slot-help view process scenario key &optional (trail #()))
```

传入已就绪的父 App 安装视图、其中选定的 `help-v1` 入口对象、用法键和槽位键。
可选的祖先向量 `trail` 不含当前父 App。槽位不属于该用法时会报错。返回的 JSON
对象在 `trail` 末尾加入当前父 App。`helpResolved` 为真时可用 `helpQuery` 查询子 App。
否则查看 `reason`，区分目标缺失、身份或输入不匹配、循环引用和深度超限等情况。
仅凭父 App 的 `provided` 声明无法确认是否发生参数覆盖。

这两个帮助接口每次最多读取同一安装范围内的一个子 App，不查询 Index，不安装或
修复 App，不转发参数，也不执行步骤。

### `taf.core:compile-isolated-invocation`

```lisp
(taf.core:compile-isolated-invocation kind path args &key command base-command (cpus 1))
```

这个内部适配接口为隔离的 `/work` 环境编译程序。用 `:cpus` 传入生效的 CPU 预算以绑定 `*CPUS*`，取值为正整数，默认 1，独立于宿主 CPU 探测。运行时上限由调用方核验。`args` 为不含启动命令名的参数列表。
`:file` 和 `:project` 分别接收工作目录内的 TAF 文件和项目目录。使用 `:app` 时，
调用方须将已核验安装视图中冻结的 `:main-file` 传给 `path`，带版本的 `:artifact` 传给
`:command`，再传入该安装版本绑定计划中的 `:base-command` 向量。

该接口读取本地文件。路径无效、TAF 源码超过 1 MiB、UTF-8 无效、绑定失败、含嵌套
`[[taf:` 标记或容器布局不受支持时会报错。返回的 plist 包含 `:program`、`:file`、
`:image`、`:backend`、`:source-sha256`、`:manifest-sha256` 和 `:program-sha256`。
编译不暂存文件或运行程序。执行资格检查与用户独立审批仍须按
[MCP 流程](../taffish-mcp/usage.md)分别进行。

### `taf.core:decode-utf8-octets`

```lisp
(taf.core:decode-utf8-octets bytes)
```

这个内部辅助函数在内存中将字节向量解码为字符串。UTF-8 格式错误或序列被截断时，
报错并指出字节偏移量。它不插入替换字符，也不读写文件。

## Hub API

### `taf.core:hub-update`

稳定性：稳定。

读取远端或本地索引，写入 `index/current.json` 及快照，返回 `:scope`、`:home`、`:source`、`:current-file`、`:snapshot-file`、`:timestamp` 和 `:bytes`。

索引和来源记录（`index/catalog-source.json`）共用写锁。关键字参数 `:sync-interface-catalog` 默认为 `nil`。CLI 的 `taf update` 显式传入 `t`，只核验和缓存可选的[参数库清单](../taf-core/hub-index-query.md#interface-参数库)。启用后，返回值另含 `:interface-catalog` plist，其中的 `:status` 单独记录清单同步结果。此操作不下载逐版 ZIP，也不改动已安装的资料。

### `taf.core:hub-info` / `hub-info-many`

稳定性：稳定。

作用：从本地 index 解析 package、command 或 artifact query。

副作用：默认 verbose 时打印结果，不修改文件。

`hub-info` 返回解析结果 plist，包含 `:package-name`、`:version-id` 和 `:record`。`hub-info-many` 返回含 `:targets`、`:target-count` 与 `:results` 的汇总。

`:version-id` 始终指定精确 ID。`hub-info-many` 和普通的 `hub-install-many` 默认将 `:targets` 视为独立请求。CLI 传入 `:positionals-p t` 启用[两个位置参数的选版规则](../../../standards/zh-CN/hub-index-spec.md#查询解析)，该选项默认为 `nil`。

### `taf.core:hub-search`

稳定性：稳定。

作用：搜索本地 index。

`:offset` 是非负整数，默认为 0。先按排序跳过相应条目，再应用 `:limit`。返回的 plist 包含 `:query`、`:terms`、分页前总数 `:total` 和当前页 `:matches`。命中发现元数据时，匹配项通过 `:matched-fields` 列出对应字段名。

### `taf.core:hub-install` / `hub-install-many`

稳定性：稳定。

`hub-install-many` 在写入前解析全部直接目标并检查路径冲突。选版和依赖解析共用同一份索引快照。后续获取源码或构建失败时，已成功安装的版本可能保留。

副作用：

1. clone 或复制 source。
2. 调用 `project-build`。
3. 写 install root。
4. 写 launcher。
5. 写 install metadata。
6. 递归安装依赖。
7. 准备并采用[指定版本的资料](../taf-core/hub-install-uninstall.md#安装后的参数资料检查)。实际安装时可能获取单件 ZIP 并写入缓存和历史。可选的 `:interface` 字段独立报告资料处理结果。

传入 `:dry-run-p t` 时离线预演，不写入文件。

可选 `:repair-p` 默认为 `nil`。为 `t` 时，先对全部选中对象只读预检，仅重建来源、身份、
受管理路径及固定源码 commit 均通过修复检查的已有索引身份。已验证的构建保留，资料仍可更新。任一
blocked 目标阻断整批写入。显式目标缺失、未知 schema、私有来源及自定义 launcher 均受阻。
repair 不递归安装依赖，拒绝 `:force-p`；单项 API 的 repair 模式也拒绝调用方提供
`:record`。用 `:dry-run-p t` 预览，否则显式单项/多项 repair 会执行。
启用后返回 `taffish.repair-plan/v1`，`:items` 的每项可单独报告 `:interface`。暂存、备份、验证、回滚和
中断 journal 限制见[修复策略](../taf-core/hub-maintenance.md#显式修复)。不新增 MCP
repair 参数或执行入口。

安全说明：source URL 会通过 system config 的 rewrite 规则解析。安装会运行 git 和 build 逻辑。

### `taf.core:hub-install-from-project`

```lisp
(taf.core:hub-install-from-project &key (start-dir (han.os:current-directory))
  (scope :user) user-home system-home system-bin-dir force-p dry-run-p prompt-p (verbose t))
```

这个半稳定接口用于[安装本地项目](../taf-core/hub-install-uninstall.md)。它检查项目，
从 `taffish.toml` 构造记录，并返回 `hub-install` 的结果。项目元数据无效时会报错。
这条路径不查 Index，不自动安装依赖，只能采用随包提供的参数描述。
用 `:dry-run-p t` 预览。默认安装时可能复制和构建项目，并在选定范围内写入启动器及安装记录。

### `taf.core:hub-install-all`

稳定性：稳定。

作用：按 kind 过滤后计划或安装 index 中的所有 app。

副作用：当 `yes-p` 为真时，对每个 package 执行和 `hub-install` 相同的安装副作用。

支持 `dry-run-p`；CLI 和 MCP planner 层默认应使用 dry-run。可选的 `prune-old-p`
只会在非 dry-run 且安装成功后移除本地旧版本。

默认情况下，`:repair-p t` 仅选择 `:kind`、`:scope` 范围内已安装的 index.latest 身份。
确实不存在的身份计数后跳过，已有目录但元数据损坏时受阻。不升级其他版本、不新装
app/依赖。一个旧身份可通过 `hub-install` 的显式 `:version-id` 指定；全部已安装版本
则使用 `:all-installed-p t`。repair 拒绝
`:force-p`、`:prune-old-p`；只有 `:yes-p t` 且 `:dry-run-p nil` 才执行，否则预览。
整批预检及 `taffish.repair-plan/v1` 返回契约与上文一致。

`:all-installed-p` 默认为 `nil`，必须配合 `:repair-p t`。为真时从本地全部已安装版本
选择目标，而非 index.latest；缺失或无法解析的记录保持受阻。类型/作用域筛选、
预览/yes 和既有安全预检仍适用。修复结果新增 `selection`：`index-latest`、
`installed-all-versions` 或 `explicit`。已有软件字段不变。

### `taf.core:hub-outdated`

稳定性：稳定。

作用：把本地 install metadata 和本地 index 进行比较，报告 outdated、current、
ahead、missing-index、local-project 或 not-installed 状态。

副作用：默认 verbose 时打印，不修改文件。

`:items` 的软件比较与 `:interfaces` 的资料比较相互独立。后者为向量，每个选中的已安装版本对应一项，包含 `:active`，并在可判断时给出 `:recommended`、`:cached` 和 `:requires-fetch`。查询不下载缺失资料。

### `taf.core:hub-upgrade`

稳定性：稳定。

作用：计划或安装本地已安装 app 的 index latest 版本。

副作用：当 `yes-p` 为真时，对 outdated package 执行和 `hub-install` 相同的安装副作用。
本地/私有 `local-project` 安装会被跳过。

支持 `dry-run-p`；dry-run 不应写文件。

### `taf.core:hub-upgrade-interfaces`

```lisp
(taf.core:hub-upgrade-interfaces &key targets all-installed-p (scope :user)
  user-home system-home system-bin-dir dry-run-p yes-p json-p (verbose t))
```

精确指定一个目标，例如 `:targets '((:query "agat" :version-id "1.7.0-r1"))` 或 `:targets '("taf-agat-v1.7.0-r1")`。要选择全部已安装版本，省略 `:targets` 并传入 `:all-installed-p t`。

[单独更新资料](../taf-core/hub-maintenance.md#单独更新已安装版本的说明)默认离线预演。只有 `:yes-p t` 允许取件和启用，不能与 `:dry-run-p t` 同用。该操作不修复或升级软件。返回的 plist 包含 `:schema "taffish.interface-upgrade/v1"`、`:summary`、`:items` 向量和 `:exit-code`。任一项失败则退出码为 1，保留已成功的变更。如需只取返回值，传入 `:verbose nil`。

### `taf.core:hub-prune`

稳定性：稳定。

作用：保留已安装且有效的 index.latest，只移除可靠地更旧的同源版本。
缺失或无效目标跳过；私有/未知/冲突来源、较新或顺序不明确的身份受到保护。

副作用：

1. 删除旧 install root。
2. 删除旧 artifact launcher。
3. 刷新不带版本号的 command alias。

支持 `dry-run-p`。它不会删除 Docker/Podman/Apptainer 镜像、Apptainer cache
或 SIF 文件。

### Package Maintenance 输出

普通 `hub-install-all`（不带 repair）、`hub-outdated`、`hub-upgrade` 和 `hub-prune` 返回或打印同一类
package-plan 结构。JSON 输出保留每个 item。默认文本只隐藏状态正常且无需变更的项，
仍显示验证警告、缺少目标或来源不匹配等问题。版本已是 current 不代表完整性已验证。
没有需要呈现的变更、警告或阻塞时报告 `no changes`。

重复诊断在作用域内按问题类型/状态和策略汇总，含计数及每组至多三个例子，不重复 skip 行；
完整结构化证据仍保留。人类 stderr 进度在 TTY 原地显示阶段/计数，在日志中限频逐行输出。
`:verbose nil`、JSON、MCP 无进度文字；探测缓存仅限同一次只读扫描，不跨变更复用。

在线目标遵循 index.latest，不重新求本地最大值。精确目标已有效安装时为 current，
即使还有更高的本地版本；维护不会自动降级。详见 [Hub 版本策略](../taf-core/hub-system.md#版本选择与安全清理)。

### `taf.core:hub-uninstall` / `hub-uninstall-many`

稳定性：稳定。

`hub-uninstall-many` 在删除前检查所选作用域的本地目标。可选参数 `:positionals-p` 默认为 `nil`。CLI 传入 `t` 以[拦截有歧义的卸载](../taf-core/hub-install-uninstall.md#query-匹配)，即使传入 `:force-p t` 仍会检查。两个卸载接口均不根据上游版本自动选择包装。

副作用：

1. 删除 install root。
2. 删除 artifact launcher。
3. 删除或刷新 command alias。

支持 `dry-run-p`。

### `taf.core:hub-list`

稳定性：稳定。

作用：列出本地安装或本地 index 内容。

mode：

```text
:local / :installed
:online / :index
```

支持 JSON 输出，JSON schema 为 `taffish.list/v1`。

### `taf.core:hub-which` / `hub-which-many`

稳定性：稳定。

作用：定位已安装 app 的 launcher、command file、source、metadata 等路径。

`hub-which-many` 默认将目标逐项独立处理。CLI 传入 `:positionals-p t`，按本地收据区分完整版本 ID 和第二个已安装产物。

`taffish.which/v1` JSON 输出中的 [`interface` 字段](../taf-core/hub-list-which.md#hubwhich)报告本地实际启用的资料，无需索引。

## System API

### `taf.core:system-config`

稳定性：稳定。

作用：返回当前有效配置、home、bin、index、images、cache 等路径。

副作用：默认 verbose 时打印，不写文件。

### `taf.core:system-config-path`

稳定性：稳定。

作用：返回 active/user/system/explicit config 文件路径。

### `taf.core:system-config-init`

稳定性：稳定。

作用：写入 config template。

副作用：创建或覆盖 config 文件。system scope 需要 root。

profile：

```text
:github
:china
```

### `taf.core:system-config-language`

稳定性：增量公开接口。

作用：查看 configured/displayed language 和可用内置/外部语言包，或更新目标 scope 的顶层
`language` 字段。

副作用：`:language` 为 nil 时只读；否则在保留所有非 language config 文本的同时写入目标
配置文件。system scope 需要 root。外部语言 ID 必须存在于当前发现结果中。

### `taf.core:system-doctor`

稳定性：稳定。

作用：返回兼容的目录、executable、PATH 检查，并增加 config、index、command
path、shell completion、Vim/Neovim、Apptainer SIF 策略和有时间上限的
container backend readiness 结构化诊断。

新增可选参数：

```lisp
:shell :auto|:bash|:zsh|:fish
:detail-p boolean
:json-p boolean
:check :environment|:index|:hub
:targets list-of-strings
```

result 保留 `:status`、`:directories`、`:executables` 和 `:paths`，并新增
`:diagnostic-status` 与 `:diagnostics`。`:verbose` 控制渲染；JSON schema 为
`taffish.doctor/v1`。

Hub 默认文本按问题/策略限量摘要（每组至多三个例子）；`:detail-p t` 对应 CLI
`--verbose`，保留逐项完整检查。`:verbose` 控制是否渲染，而非证据完整性；返回 plist
及 JSON 保留全部诊断。Hub 使用批量只读探测，人类进度仅写 stderr，TTY 原地更新，日志
限频，JSON/MCP 不输出进度文字。

`:check` 默认 `:environment`。`:index` 和 `:hub` 为离线只读检查，增量返回
`:check`、`:exit-code` 及每项的 `:inspection` 证据。仅 `:hub` 接受应用/命令名
列表 `:targets`；专项检查拒绝 init 和非默认 shell 选择。退出码 1 表示 invalid/unknown，
0 包括警告。旧字段仍保留，未运行的默认环境检查组返回空列表。
详见 [doctor 契约](../taf-core/system-history-doctor.md)。

副作用：默认无副作用。只有 `init-p t` 时创建 TAFFISH 自己的缺失目录，system
scope init 需要 root。它不修改 shell/editor 配置或权限，不启动服务，不拉取镜像，
也不运行容器。

### `taf.core:system-history`

稳定性：稳定。

作用：查看、定位或清空 history JSONL。

副作用：`clear-p t` 时删除 history 文件。

### `taf.core:system-record-history-event`

稳定性：半稳定。

作用：追加 history event。

默认 `safe t`，写入失败返回 nil，不中断主流程。

内部适配入口 `system-record-wrapper-history` 接收目标路径和生成的 wrapper 字段流，
与原生事件共用同一套持锁追加逻辑。详见[历史记录规范](../../../standards/zh-CN/history-spec.md)。

## API 调用安全表

| API | 主要副作用 |
| --- | --- |
| `project-new` | 创建项目文件。 |
| `project-run` | 执行生成 shell。 |
| `project-build` | 可能改写 Flow 依赖、替换 target 产物或构建镜像。 |
| `project-publish` | git/gh 发布操作。 |
| `hub-update` | 写入索引与来源。可联网获取索引，启用 `:sync-interface-catalog t` 时还可获取清单。 |
| `hub-install` | 克隆或复制源码、构建并写入启动器，可能获取并启用选中的资料。 |
| `hub-install-from-project` | 复制和构建本地项目，写入安装记录和启动器。 |
| `hub-install-all` | `yes-p` 为真时可能批量 clone/copy/build/write launcher。 |
| `hub-upgrade` | `yes-p` 为真时可能安装新版本 app。 |
| `hub-upgrade-interfaces` | `:yes-p t` 时可下载所选 ZIP，写入缓存与历史，切换已安装的资料。 |
| `hub-prune` | `yes-p` 为真时删除旧本地安装目录和 launcher。 |
| `hub-uninstall` | 删除安装目录和 launcher。 |
| `system-config-init` | 写 config。 |
| `system-config-language :language <value>` | 窄更新顶层 language 字段；system scope 需要 root。 |
| `system-doctor :init-p t` | 创建目录。 |
| `system-history :clear-p t` | 删除 history。 |

新代码调用这些 API 时，应明确是否允许副作用，并优先提供 dry-run 或 verbose 控制。
