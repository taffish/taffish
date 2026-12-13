# `han.args:args-result-diagnostics`

[English](args-result-diagnostics.md)

*访问器*

## 语法

```text
(han.args:args-result-diagnostics result) → list of arg-diagnostic
(setf (han.args:args-result-diagnostics result) new-value) → new-value
```

## 说明

返回词法和绑定阶段收集到的诊断列表。空表表示本次处理的两个阶段均未报告警告或错误。可先检查诊断的类别或代码，再使用绑定值。

先保留词法警告的原始顺序。随后按 token 位置列出绑定诊断，无位置的排在有位置的之后，同位置保留生成顺序。最后按首次声明顺序报告缺少的必需参数。直接传给 `make-args-spec` 的无序表先按位置编号升序，再按 `string<` 排列名称。

## 示例

检查合法输入是否产生诊断。

```lisp
(let ((result
        (han.args:bind-args
         (han.args:parse-args-spec (list (han.args:parse-arg-spec "(--/-j)jobs=1")))
         (han.args:parse-args-input '("demo" "-j" "4")))))
  (han.args:args-result-diagnostics result))
;; => nil
```

单值选项出现却没有跟值时，诊断会指出其 argv 位置。

```lisp
(let ((result
        (han.args:bind-args
         (han.args:parse-args-spec
          (mapcar #'han.args:parse-arg-spec '("(--)name")))
         (han.args:parse-args-input '("demo" "--name")))))
  (let ((d (first (han.args:args-result-diagnostics result))))
    (values (han.args:arg-diagnostic-kind d)
            (han.args:arg-diagnostic-code d)
            (han.args:arg-diagnostic-position d))))
;; => values (:error :missing-option-value 0)
```

按查询键第一次出现的次序列出缺少的必需参数。

```lisp
(let* ((specs (han.args:parse-args-spec
               (mapcar #'han.args:parse-arg-spec '("!(--)z" "!(--)a" "z"))))
       (result (han.args:bind-args specs (han.args:parse-args-input '("demo")))))
  (mapcar #'han.args:arg-diagnostic-message (han.args:args-result-diagnostics result)))
;; => ("Required argument z is missing." "Required argument a is missing.")
```

[`han.args:args-result`](args-result.zh-CN.md) · [`han.args:bind-args`](bind-args.zh-CN.md) · [源码](../../../args/bind.lisp) · [索引](../README.zh-CN.md)
