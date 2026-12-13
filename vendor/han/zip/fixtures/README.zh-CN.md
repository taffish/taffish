# ZIP 示例文件

[English](README.md) · [符号参考](../../docs/reference/README.zh-CN.md)

符号示例直接读取这些小型构造样本，无须联网或调用外部程序。`example.zip` 的三个成员按以下顺序出现在中央目录中。

| 名称 | 方法 | 压缩字节数 | 原始字节数 | CRC-32 | 内容 |
| --- | --- | ---: | ---: | --- | --- |
| `note.txt` | STORE | 3 | 3 | `572413d3` | ASCII 文本 `Han`，末尾没有换行 |
| `data/repeat.bin` | DEFLATE | 7 | 30 | `48b1fc81` | ASCII 文本 `abc` 重复十次 |
| `空.txt` | STORE | 0 | 0 | `00000000` | 文件名为 UTF-8 的空文件 |

`empty.zip` 不含任何成员。其余三个文件专门用来验证错误处理，只用于测试读取器，**请勿解压到文件系统**。

| 文件 | 验证内容 |
| --- | --- |
| `bad-crc.zip` | 第一个成员的首字节改为小写 `h`，两个文件头仍保留 `Han` 的 CRC。读取这个成员或验证整包时应报错。 |
| `unsafe-name.zip` | 成员名 `../unsafe` 包含上级目录分段。打开时应报错。 |
| `unsupported.zip` | 压缩方法字段为 99。打开时应拒绝这一未支持的方法。 |

在本目录运行 `python3 build-fixtures.py`，可对照构造规则核验现有文件。只有重新生成时才需运行 `python3 build-fixtures.py --write`。这个可选脚本使用 Python 标准库和固定的 raw DEFLATE 字节序列。
