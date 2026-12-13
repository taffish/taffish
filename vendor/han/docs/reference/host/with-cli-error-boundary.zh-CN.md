# `han.host:with-cli-error-boundary`

[English](with-cli-error-boundary.md)

*宏*

## 语法

```text
(han.host:with-cli-error-boundary (prefix) form*) → values of the body
```

## 说明

在命令行程序最外层使用。`prefix` 求值一次，正常完成时保留主体的所有返回值。发生未处理的错误时，尝试将带前缀的诊断写入标准错误，然后调用 `quit` 并请求状态 1。正常退出由应用控制，中断由宿主适配层按实现处理。退出时标准输出刷新失败会将成功状态改为失败。库函数内部应让错误传给调用方。

## 示例

保留成功计算的两个结果。

```lisp
(han.host:with-cli-error-boundary ("[APP]")
  (floor 11 4))
;; => values (2 3)
```

由应用在边界内处理预期条件。

```lisp
(han.host:with-cli-error-boundary ("[APP]")
  (handler-case (parse-integer "none")
    (parse-error () :invalid)))
;; => :INVALID
```

[`han.host:quit`](quit.zh-CN.md) · [`han.host:configure-runtime-io`](configure-runtime-io.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
