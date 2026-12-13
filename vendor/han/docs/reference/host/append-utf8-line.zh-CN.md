# `han.host:append-utf8-line`

[English](append-utf8-line.md)

*函数*

## 语法

```text
(han.host:append-utf8-line path line) → file pathname
```

## 说明

将字符串 `line` 以 UTF-8 追加到文件，再写入一个换行符。字符串中原有的换行保留。自动创建缺少的父目录和文件，返回文件 pathname，字符串路径作为实际文件名。打开或写入失败时报错。需要跨进程协作时可配合共享锁。

原生打开操作和文件锁共用 [`native-namestring`](native-namestring.zh-CN.md) 的拼写规则。返回的具体 pathname 可以用于下一次追加。如果实现把返回的 pathname 判为通配路径，例如 ECL 中带字面星号的名称，请继续传入原始字符串。相对名从操作系统的当前工作目录开始。

## 示例

依次追加一行中文和一行英文，再按写入顺序读回。

```lisp
(uiop:with-temporary-file (:pathname file)
  (han.host:append-utf8-line file "一")
  (han.host:append-utf8-line file "two")
  (han.os:load-lines file))
;; => ("一" "two")
```

首次追加时连同缺少的父目录一起创建。

```lisp
(let ((root (uiop:ensure-directory-pathname (uiop:run-program '("mktemp" "-d") :output :line))))
  (unwind-protect
       (let ((file (han.path:join-path root "history" "events.log")))
         (han.host:append-utf8-line file "start")
         (han.os:load-lines file))
    (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore)))
;; => ("start")
```

传入空字符串，显式追加一条空记录。

```lisp
(uiop:with-temporary-file (:pathname log)
  (han.host:append-utf8-line log "")
  (han.os:load-lines log))
;; => ("")
```

[`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.zh-CN.md) · [`han.os:load-lines`](../os/load-lines.zh-CN.md) · [sbcl.lisp](../../../host/sbcl.lisp) · [lispworks.lisp](../../../host/lispworks.lisp) · [ecl.lisp](../../../host/ecl.lisp) · [ccl.lisp](../../../host/ccl.lisp) · [索引](../README.zh-CN.md)
