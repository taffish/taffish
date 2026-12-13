# 从 Han 0.4 升级到 0.5

[English](upgrade-0.5.md) · [用户手册](user/README.zh-CN.md) · [开发流程](developer/workflow.zh-CN.md)

继续依赖 ASDF 系统 `han`。使用新符号时，把依赖声明为 `(:version "han" "0.5.0")`。运行 Han 自测时加载 `han.dev`。再次加载运行库会保留调用方已登记的测试。

跨版本时请在全新的 Lisp 进程里重建应用和参数声明，参数规格结构的内部布局已有变化。两个加载脚本只会临时选中自己的源码目录。若 ASDF 未登记这份源码，开发时请显式加载 `load-han.dev.lisp`。

## 选择新的进程与文件接口

- 已有文本命令可以继续调用 [`han.os:run-program`](reference/os/run-program.zh-CN.md)。需要原始字节、输出限额或取消时，改用 [`han.process:run-program-supervised`](reference/process/run-program-supervised.zh-CN.md)。传入绝对程序路径和逐项参数，为捕获通道设置字节限额。它返回一个结果对象，调用方须分别核对结束原因、真实退出状态和数据完整性。
- [`start-child`](reference/host/start-child.zh-CN.md) 返回专属句柄。已有 `host-process` 仍配合 `process-wait` 和 `process-close` 使用。旧入口的环境参数约定保持不变。新入口的 `:environment-mode :replace` 配合 `:environment nil` 给子进程一个空环境，`:merge` 则在父环境基础上增补或覆盖。
- 监管出错时，除首次清理错误外还要核对 `result-close-error`。关闭失败可能附带仍可等待的句柄。非局部退出时失败的等待由宿主接管，长期应用可使用 `han.host:reap-pending-children` 定期检查。
- [`write-file-octets-exclusive`](reference/host/write-file-octets-exclusive.zh-CN.md) 拒绝已存在的目标。[`write-file-octets-atomically`](reference/host/write-file-octets-atomically.zh-CN.md) 可替换已有普通文件，新文件的默认权限为 0600。更新可执行程序时须指定所需的 `:mode`。默认写入会先同步文件，目录同步仍由应用处理。

## 将文件名交给操作系统

`HOME` 和临时目录变量按 Unix 字面目录解释，跳过空值。实现视为通配的目录可能发出 `file-error`。JSON、摘要和 ZIP 文件函数保留 CL 路径语义，原始字符串中的反斜杠可能使其选到另一个文件。可通过[宿主字节接口](user/host.zh-CN.md)读取后按内容处理，或使用确认可保真的物理 pathname。

接受 Unix 字面文件名的操作可以直接使用原始字符串。若持有具体的物理 pathname，用 [native-namestring](reference/host/native-namestring.zh-CN.md) 得到单个操作系统参数。[->namestring](reference/path/to-namestring.zh-CN.md) 仍返回 CL 表示，可能含有转义。需要交给 shell 解释时，再单独处理引用。

```lisp
(let ((name "events[1].log"))
  (string= name (han.host:native-namestring name)))
;; => T
```

SBCL 下，追加和加锁现在对字面文件名及对应 pathname 操作同一个文件。升级共享写入程序前，先停止旧版写入者，检查是否曾生成额外的转义文件。Han 不会自行合并文件或清除旧锁。

清理父目录受调用方控制的目录时，可以使用[带检查的删除](reference/path/delete-directory-tree-checked.zh-CN.md)，它会拒绝末端符号链接。旧入口可能跟随链接。检查本身不能阻止其他进程并发替换目录分量。

## 升级时检查的调用

合并大小写变体时建议内建参数表使用 `equalp`。合并的参数名或默认值引用仅大小写不同时，各种拼写必须全部未命中或指向同一对象（`eq`）。否则 `bind-args` 在处理 argv 前发出 `simple-error`。

- [参数声明](user/args.zh-CN.md)按大小写区分字面默认值，按结构比较引用。必填值最终引用已声明但缺失的参数时，产生 `:missing-required` 诊断。显式空输入仍有效。多项缺失按声明顺序报告。
- 可执行程序最外层使用 [with-cli-error-boundary](reference/host/with-cli-error-boundary.zh-CN.md)。0.5 系列保留旧私有宏并转发给公开入口。库函数应向调用方发出条件。
- [锁超时](reference/host/file-lock-timeout.zh-CN.md)仍可用 `simple-error` 捕获，[原子替换失败](reference/host/atomic-replacement-error.zh-CN.md)仍可用 `file-error` 捕获。回调内部也可能再取锁，调用方仍需区分未进入回调和回调内部失败。
- [parse-json-unique-keys](reference/json/parse-json-unique-keys.zh-CN.md) 拒绝同一对象中解码后同名的键。原 JSON 入口仍保留最后一个值。[ZIP 条件](user/zip.zh-CN.md)在现有 `zip-error` 体系下区分成员缺失、归档状态和不同限额。
