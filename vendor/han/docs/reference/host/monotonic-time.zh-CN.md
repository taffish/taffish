# `han.host:monotonic-time`

[English](monotonic-time.md)

*函数*

## 语法

```text
(han.host:monotonic-time) → seconds
```

## 说明

返回宿主单调时钟的有理数秒数。相减同一宿主的两次读数可得到经过时间。不要把读数当日期持久化。将浮点时长转为有理数后再加到较大的读数上。

[进程监管](../../user/process.zh-CN.md)

## 示例

测量经过时间。

```lisp
(let ((start (han.host:monotonic-time)))
  (>= (- (han.host:monotonic-time) start) 0))
;; => t
```

构造精确的期限。

```lisp
(let ((start (han.host:monotonic-time)))
  (- (+ start 1/20) start))
;; => 1/20
```
