# `han.host:atomic-replacement-error`

[English](atomic-replacement-error.md)

*条件类型*

## 语法

```text
han.host:atomic-replacement-error → condition type
```

## 说明

此 `file-error` 子类用于无效的原生文件名字符串、检查失败、不允许的文件身份及重命名失败。用 `file-error-pathname` 取得相关输入字符串，按[原因](atomic-replacement-error-reason.zh-CN.md)判断失败类型。非字符串参数仍然触发 `type-error`。

## 示例

检查目标之前拒绝空源路径。

```lisp
(handler-case (han.host:atomic-replace-file "" "unused")
  (han.host:atomic-replacement-error (e)
    (han.host:atomic-replacement-error-reason e)))
;; => :INVALID-PATH
```

从文件错误处理器中取得输入路径。

```lisp
(handler-case (han.host:atomic-replace-file "" "unused")
  (file-error (e) (list (typep e 'han.host:atomic-replacement-error)
                        (file-error-pathname e))))
;; => (T "")
```

[`han.host:atomic-replace-file`](atomic-replace-file.zh-CN.md) · [`han.host:atomic-replacement-error-reason`](atomic-replacement-error-reason.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
