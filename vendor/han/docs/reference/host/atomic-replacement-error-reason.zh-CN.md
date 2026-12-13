# `han.host:atomic-replacement-error-reason`

[English](atomic-replacement-error-reason.md)

*读取器*

## 语法

```text
(han.host:atomic-replacement-error-reason condition) → keyword
```

## 说明

文件名无效时返回 `:invalid-path`，元数据检查失败返回 `:inspect`，端点不是普通文件时返回 `:not-regular`，两端指向同一文件时返回 `:same-file`，跨文件系统重命名时返回 `:cross-device`，其他重命名失败返回 `:rename`。有可用的系统错误编号时诊断会包含该编号。

## 示例

识别同一文件的别名，文件保持原状。

```lisp
(uiop:with-temporary-file (:pathname file)
  (let ((name (han.host:native-namestring file)))
    (handler-case (han.host:atomic-replace-file name name)
      (han.host:atomic-replacement-error (e)
        (han.host:atomic-replacement-error-reason e)))))
;; => :SAME-FILE
```

识别无效的源文件名。

```lisp
(handler-case (han.host:atomic-replace-file "" "unused")
  (han.host:atomic-replacement-error (e)
    (han.host:atomic-replacement-error-reason e)))
;; => :INVALID-PATH
```

[`han.host:atomic-replace-file`](atomic-replace-file.zh-CN.md) · [`han.host:atomic-replacement-error`](atomic-replacement-error.zh-CN.md) · [common.lisp](../../../host/common.lisp) · [索引](../README.zh-CN.md)
