# han ASDF 与包边界

[主系统和开发系统](../01-asdf-system-map.md)均使用内置的 [Han Lisp 0.5.1](README.md)。加载 ASDF 系统 `han` 时会一并加载十一个包。

## 加载顺序

`vendor/han/han.asd` 使用 `:serial t`，当前顺序是：

```text
test
host
process
digest
deflate
zip
source
os
path
json
args
```

在 x86-64 Linux 上，`han.host` 加载 [child-linux.lisp](../../../../vendor/han/host/child-linux.lisp)，由它编译并嵌入 [child-linux.c](../../../../vendor/han/host/child-linux.c)。源码树须保留这两个文件。详见[构建需求](../build-from-source.md#需求)。

这个顺序反映了依赖方向：

1. `test` 最小化，用于其他 han 子系统测试。
2. `host` 封装宿主接口并管理子进程句柄，`process` 基于这些接口监管直接子进程。
3. `digest` 和 `deflate` 先于 `zip` 加载，供后者校验 CRC-32 和解码压缩成员。
4. `source` 提供字符游标抽象。
5. `os` 在 host 上封装文件、环境和 shell。
6. `path` 在 host 上封装 pathname。
7. `json` 提供 index/config/metadata 所需 JSON。
8. `args` 提供 TAFFISH 参数系统。

## 包职责

| 包 | 目录 | 作用 |
| --- | --- | --- |
| `han.test` | `test/` | 极小测试框架。 |
| `han.host` | `host/` | SBCL、LispWorks、Unicode ECL 和 64 位 CCL 的宿主操作适配。 |
| [`han.process`](../../../../vendor/han/docs/user/process.zh-CN.md) | `process/` | 监管直接子进程，限制输出、处理取消，或启动后台程序。 |
| [`han.digest`](../../../../vendor/han/docs/user/digest.zh-CN.md) | `digest/` | 为文件、流和字节向量计算 SHA-256 和 ZIP 兼容的 CRC-32。 |
| [`han.deflate`](../../../../vendor/han/docs/user/deflate.zh-CN.md) | `deflate/` | 按输出上限解码原始 DEFLATE 数据。 |
| [`han.zip`](../../../../vendor/han/docs/user/zip.zh-CN.md) | `zip/` | 只读访问包含 STORE 或 DEFLATE 成员的经典 ZIP 归档。 |
| `han.source` | `source/` | 字符源、mark、span、匹配与消费。 |
| `han.os` | `os/` | IO、环境变量、可执行查找、shell 命令运行。 |
| `han.path` | `path/` | pathname 规范化、join、relative、文件目录操作。 |
| `han.json` | `json/` | JSON 解析、编码、读写。 |
| `han.args` | `args/` | argv 词法、参数规格、绑定、查询。 |

## 依赖边界

`han` 不应该依赖 TAFFISH 业务包。尤其不要让它知道：

1. TAF 语言。
2. taf-app。
3. hub index schema。
4. GitHub/Gitee 组织结构。
5. 生物信息学工具语义。

如果某个能力会被 TAFFISH 多层复用，并且与业务无关，可以考虑放进 `han`。如果它只服务 hub、project 或 TAF 编译器，应留在对应上层。

## 修改 ASDF 的检查点

新增 han 文件时要检查：

1. 是否真的属于基础库。
2. 是否会引入对 TAFFISH 上层包的反向依赖。
3. 是否需要导出 API。
4. 是否影响 ASDF 加载顺序。
5. 是否需要补对应细化文档。
