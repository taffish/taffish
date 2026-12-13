# `han.process:result-stdout`

[English](result-stdout.md)

*读取函数*

## 语法

```text
(han.process:result-stdout result) → octets or nil
```

## 说明

返回标准输出已捕获的字节前缀。零字节返回空向量，未捕获返回 `nil`。先检查 `result-stdout-status`。

[进程监管](../../user/process.zh-CN.md)

## 示例

捕获两个字节。

```lisp
(coerce (han.process:result-stdout
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 64)) 'list)
;; => (65 66)
```

超过合计预算。

```lisp
(coerce (han.process:result-stdout
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1)) 'list)
;; => (65)
```
