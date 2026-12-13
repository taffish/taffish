# `han.process:result-stderr`

[English](result-stderr.md)

*读取函数*

## 语法

```text
(han.process:result-stderr result) → octets or nil
```

## 说明

返回标准错误已捕获的字节前缀。捕获到的空输出长度为零，未捕获返回 `nil`。解码前检查 `result-stderr-status`。

[进程监管](../../user/process.zh-CN.md)

## 示例

写入标准错误。

```lisp
(coerce (han.process:result-stderr
 (han.process:run-program-supervised '("/bin/sh" "-c" "printf Z >&2") :max-output-bytes 64)) 'list)
;; => (90)
```

丢弃两路输出。

```lisp
(han.process:result-stderr
 (han.process:run-program-supervised '("/usr/bin/true") :output :null :error-output :null))
;; => nil
```
