# `han.host:unsupported-host-function`

[English](unsupported-host-function.md)

*条件类型*

## 语法

```text
han.host:unsupported-host-function → condition type
```

## 说明

所有后端均定义这个 `error` 子类，公共代码可直接在处理器中使用它。回退后端会在调用 `argv` 等未支持的原语时发出该条件。不能根据类是否存在来判断某个操作是否受支持。

## 示例

检查条件的继承关系。

```lisp
(nth-value 0 (subtypep 'han.host:unsupported-host-function 'error))
;; => T
```

当宿主没有 argv 原语时使用空参数列表。

```lisp
(listp (handler-case (han.host:argv)
         (han.host:unsupported-host-function () nil)))
;; => T
```

[`han.host:*supported-implementations*`](var-supported-implementations.zh-CN.md) · [`han.host:argv`](argv.zh-CN.md) · [parameters.lisp](../../../host/parameters.lisp) · [unsupported.lisp](../../../host/unsupported.lisp) · [索引](../README.zh-CN.md)
