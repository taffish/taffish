# ZIP examples

[简体中文](README.zh-CN.md) · [Symbol reference](../../docs/reference/README.md)

The reference examples read these small, synthetic files directly. They require no network access or external programs. The three entries in `example.zip` appear in the following directory order.

| Name | Method | Compressed bytes | Original bytes | CRC-32 | Content |
| --- | --- | ---: | ---: | --- | --- |
| `note.txt` | STORE | 3 | 3 | `572413d3` | ASCII `Han`, with no newline |
| `data/repeat.bin` | DEFLATE | 7 | 30 | `48b1fc81` | ASCII `abc` repeated ten times |
| `空.txt` | STORE | 0 | 0 | `00000000` | Empty file with a UTF-8 name |

`empty.zip` contains no entries. The other three archives deliberately exercise error paths. Use them only as inputs to a reader. **Do not extract them.**

| File | What to check |
| --- | --- |
| `bad-crc.zip` | The first payload starts with a lowercase `h`. Both headers still carry the CRC of `Han`. Reading that entry or verifying the archive must fail. |
| `unsafe-name.zip` | The member name `../unsafe` contains a parent directory segment. Opening must fail. |
| `unsupported.zip` | The method field contains 99. Opening must reject the unsupported method. |

To compare the files with their deterministic construction, run `python3 build-fixtures.py` in this directory. Use `python3 build-fixtures.py --write` only to regenerate them. The optional script uses Python's standard library and a fixed raw DEFLATE sequence.
