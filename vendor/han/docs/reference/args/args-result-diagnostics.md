# `han.args:args-result-diagnostics`

[简体中文](args-result-diagnostics.zh-CN.md)

*Accessor*

## Syntax

```text
(han.args:args-result-diagnostics result) → list of arg-diagnostic
(setf (han.args:args-result-diagnostics result) new-value) → new-value
```

## Description

Return the collected lexer and binding diagnostics. Empty means that neither phase reported a warning or error for this result. Inspect each item's kind or code before using the bound values.

Lexer warnings come first in their original order. Binding diagnostics follow in token order, then those without a token position. Ties keep their generation order. Missing required arguments come last, in order of first declaration. A table supplied directly to `make-args-spec` uses ascending position numbers followed by names in `string<` order.

## Examples

Verify that a valid invocation has no diagnostics.

```lisp
(let ((result
        (han.args:bind-args
         (han.args:parse-args-spec (list (han.args:parse-arg-spec "(--/-j)jobs=1")))
         (han.args:parse-args-input '("demo" "-j" "4")))))
  (han.args:args-result-diagnostics result))
;; => nil
```

Locate an option whose value was omitted.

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

List missing arguments in the order in which their keys first appear.

```lisp
(let* ((specs (han.args:parse-args-spec
               (mapcar #'han.args:parse-arg-spec '("!(--)z" "!(--)a" "z"))))
       (result (han.args:bind-args specs (han.args:parse-args-input '("demo")))))
  (mapcar #'han.args:arg-diagnostic-message (han.args:args-result-diagnostics result)))
;; => ("Required argument z is missing." "Required argument a is missing.")
```

[`han.args:args-result`](args-result.md) · [`han.args:bind-args`](bind-args.md) · [Source](../../../args/bind.lisp) · [Index](../README.md)
