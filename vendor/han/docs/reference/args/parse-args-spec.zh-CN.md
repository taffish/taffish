# `han.args:parse-args-spec`

[English](parse-args-spec.md)

*函数*

## 语法

```text
(han.args:parse-args-spec spec-list &optional (command "my-args")) → args-spec
```

## 说明

将 `arg-spec` 列表合并为一个命令规格。同名且相容的声明可以互补字段。字段值冲突、不同查询名占用相同入口、位置编号不连续时会报错。位置编号要从 0 或 1 开始。

参数名和选项入口的比较忽略大小写。默认值里的字面文本必须逐字符相同，包括大小写。引用按查询键比较，拼接表达式按顺序比较每一段。同一参数首次声明的位置决定它在缺参诊断中的次序。

合并后的规格保留参数名和默认值各自首次出现时的拼写。注入内置绑定时，[`bind-args`](bind-args.zh-CN.md) 会检查同一参数名或引用的不同大小写拼写在表中是否对应同一绑定，或均未命中。

## 示例

合并描述同一参数的两条互补规格。

```lisp
(let* ((specs (han.args:parse-args-spec
               (mapcar #'han.args:parse-arg-spec '("(--/-j)jobs" "jobs=4"))
               "report"))
       (jobs (gethash "jobs" (han.args:args-spec-args-table specs))))
  (list (han.args:args-spec-command specs)
        (han.args:arg-spec-short-entry jobs)
        (han.args:arg-spec-default jobs)))
;; => ("report" "-j" "4")
```

两个不同的参数不能占用同一个短选项入口。

```lisp
(defparameter *example-option-declarations*
  (mapcar #'han.args:parse-arg-spec '("(-v)verbose?" "(-v)version?")))

(han.args:parse-args-spec *example-option-declarations*)
;; signals simple-error
```

检查位置参数编号是否连续。

```lisp
(defparameter *example-position-declarations*
  (mapcar #'han.args:parse-arg-spec '("$1" "$3")))

(han.args:parse-args-spec *example-position-declarations*)
;; signals simple-error
```

命令可以使用空规格表，同时保留其名称。

```lisp
(let ((spec (han.args:parse-args-spec nil "version")))
  (values (han.args:args-spec-command spec)
          (hash-table-count (han.args:args-spec-args-table spec))))
;; => values ("version" 0)
```

合并等价引用并保留字面后缀。

```lisp
(let* ((specs (han.args:parse-args-spec
               (mapcar #'han.args:parse-arg-spec
                       '("input=In/A" "q=@input.txt" "q=@{INPUT}.txt"))))
       (result (han.args:bind-args specs (han.args:parse-args-input '("demo")))))
  (han.args:get-arg "q" result))
;; => values ("In/A.txt" :default)
```

拒绝同一选项的两种不同字面默认值。

```lisp
(han.args:parse-args-spec
 (mapcar #'han.args:parse-arg-spec '("q=In/A" "q=in/a")))
;; signals simple-error
```

[`han.args:parse-arg-spec`](parse-arg-spec.zh-CN.md) · [`han.args:args-spec`](args-spec.zh-CN.md) · [源码](../../../args/spec.lisp) · [索引](../README.zh-CN.md)
