# `han.args:bind-args`

[English](bind-args.md)

*函数*

## 语法

```text
(han.args:bind-args args-spec args-input &optional builtin-table) → args-result
```

## 说明

将命令规格与解析后的输入绑定。结果保留二者并收集词法警告、绑定错误及各参数的值。遗漏必需参数或重复提供单值选项会产生诊断。如提供 `builtin-table`，应传入从查询键映射到带状态 `arg-binding` 记录的哈希表；省略时结果中的内置绑定表为空。

所有声明完成绑定后，Han 沿必需参数的直接引用链检查状态。若最终状态为 `:missing`，每个受影响的必需参数各产生一条 `:missing-required` 错误。显式空字符串、空块以及状态为 `:input` 的内置 `nil` 都算已提供。冲突保留原诊断。检查时保留原始表达式，循环引用仍在查询时报错。

需要忽略内置键的大小写时请用 `equalp`。Han 保留原表及其键比较方式。若 [`parse-args-spec`](parse-args-spec.zh-CN.md) 合并了同一参数名或引用的不同大小写拼写，这些拼写必须都查不到，或都指向同一个 `arg-binding` 对象（`eq`）。若仅部分命中或取到不同对象，即使命令行显式提供了选项，也会在绑定前发出 `simple-error`。没有合并过的独立引用仍可指向区分大小写的不同键。

## 示例

检查遗漏必需输入后返回的绑定及诊断。

```lisp
(let* ((specs (han.args:parse-args-spec
               (list (han.args:parse-arg-spec "!(--/-i)input"))))
       (result (han.args:bind-args specs (han.args:parse-args-input '("demo")))))
  (list (multiple-value-list (han.args:get-arg "input" result))
        (mapcar #'han.args:arg-diagnostic-code
                (han.args:args-result-diagnostics result))))
;; => ((nil :missing) (:missing-required))
```

同一个单值选项同时用长、短入口提供，会被记为冲突。

```lisp
(let ((result
        (han.args:bind-args
         (han.args:parse-args-spec
          (mapcar #'han.args:parse-arg-spec '("(--/-n)name")))
         (han.args:parse-args-input '("demo" "--name=A" "-n" "B")))))
  (values (multiple-value-list (han.args:get-arg "name" result))
          (mapcar #'han.args:arg-diagnostic-code (han.args:args-result-diagnostics result))))
;; => values ((nil :conflict) (:conflict))
```

将命名槽中的参数转交给下一个程序，同时保留空字符串。

```lisp
(let ((result
        (han.args:bind-args
         (han.args:parse-args-spec
          (mapcar #'han.args:parse-arg-spec '("(@:)child")))
         (han.args:parse-args-input '("demo" "@child:" "--name" "")))))
  (mapcar #'han.args:arg-token-text (han.args:get-arg "child" result)))
;; => ("--name" "")
```

当内置绑定与规格默认值同名，优先取得应用上下文提供的值。

```lisp
(let ((builtins (make-hash-table :test 'equalp))
      (schema (han.args:parse-args-spec (list (han.args:parse-arg-spec "mode=local")))))
  (setf (gethash "mode" builtins)
        (han.args:make-arg-binding :name "mode" :value "cluster" :status :input))
  (han.args:get-arg "mode" (han.args:bind-args schema
                                              (han.args:parse-args-input '("demo")) builtins)))
;; => values ("cluster" :input)
```

必需参数引用可选参数时，检查引用的最终状态。

```lisp
(let* ((specs (han.args:parse-args-spec
               (mapcar #'han.args:parse-arg-spec '("!(--)q=@x" "(--)x"))))
       (result (han.args:bind-args specs (han.args:parse-args-input '("demo")))))
  (list (multiple-value-list (han.args:get-arg "q" result))
        (mapcar #'han.args:arg-diagnostic-code
                (han.args:args-result-diagnostics result))))
;; => ((nil :missing) (:missing-required))
```

拒绝让声明的先后次序决定是否命中内置值。

```lisp
(let ((table (make-hash-table :test #'equal))
      (specs (han.args:parse-args-spec
              (mapcar #'han.args:parse-arg-spec '("q=@x" "q=@X")))))
  (setf (gethash "x" table)
        (han.args:make-arg-binding :name "x" :value "local" :status :input))
  (han.args:bind-args specs (han.args:parse-args-input '("demo")) table))
;; signals simple-error
```

[`han.args:get-arg`](get-arg.zh-CN.md) · [`han.args:args-result-diagnostics`](args-result-diagnostics.zh-CN.md) · [源码](../../../args/bind.lisp) · [索引](../README.zh-CN.md)
