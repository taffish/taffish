# taffish-core API

`taffish-core` 是 TAF 编译器核心。它的公开 API 主要围绕“源码解析、输入绑定、生成 shell”展开。

## 推荐主入口

### `taffish.core:taffish-to-shell`

稳定性：稳定。

```lisp
(taffish.core:taffish-to-shell taf-code input-args context)
```

作用：把 TAF 源码、输入参数和运行上下文编译成 shell 字符串。

参数：

| 参数 | 类型 | 说明 |
| --- | --- | --- |
| `taf-code` | string | TAF 源码。 |
| `input-args` | list | 不含启动命令名的参数列表，例如 `("--name" "x")`。 |
| `context` | alist 或 `taf-context` | 运行上下文。 |

返回：shell string。

内部链路：

```text
parse-taf -> bind-taf -> compile-taf
```

常见错误：

1. `taf-code` 不是 string。
2. TAF 语法错误。
3. required 参数缺失。
4. emitter 无法匹配 tag。

## 编译阶段 API

### `taffish.core:lex-taf`

```lisp
(taffish.core:lex-taf taf-code)
```

这个半稳定接口在内存中读取源码字符串，返回带位置的 `taf-line` 对象列表。
非字符串输入会报错。词法诊断见[词法分析器](../taffish-core/lexer.md)。

### `taffish.core:parse-taf`

稳定性：稳定。

```lisp
(taffish.core:parse-taf taf-code)
```

作用：把 TAF 源码解析为 `taf-program`。

返回：`taf-program`。

适合场景：

1. 静态检查 TAF。
2. 查看 args-spec。
3. 在 bind 前检查 program body。

不适合场景：不要用它执行参数绑定或生成 shell。

### `taffish.core:analyze-taf-flow`

```lisp
(taffish.core:analyze-taf-flow program)
```

这是供 TAFFISH 模块间使用的半稳定接口。传入 `parse-taf` 返回的 `taf-program`，
静态分析 `<taffish>` 块中的 `[[taf: ...]]` 调用。分析时不绑定参数，不做 I/O，也不执行代码。

返回的 plist 包含 `:phase "compile-before-body"` 和两个向量。

- `:steps` 按源码中的出现顺序从 1 编号，记录每处调用的位置、命令、参数及可识别的
  重定向和管道。动态命令可能为 `:null`。`:shell "partial"` 表示只能识别部分结构。
  不能用步骤编号推断运行顺序或实际进入的分支。
- `:issues` 记录逐行扫描时捕获的 `taffish-error` 的行号、列号及消息。遇到这类错误后
  继续分析后面的行。调用前的解析错误仍需在 `parse-taf` 处处理。

将其中一个步骤传给 [`taf.core:flow-step-help`](taf-core-api.md#tafcoreflow-step-help)，
可以查询本地安装的子 App。

### `taffish.core:normalize-input-args`

稳定性：半稳定。

```lisp
(taffish.core:normalize-input-args input-args)
```

作用：把 list 输入转换为 `han.args:args-input`。

[规范化函数](../taffish-core/input.md)在交给 Han 解析时补上前缀 `taffish`，调用方传入的
整个列表都保留在 `raw-argv`。调用方另行在上下文中提供 `:cmd` 和 `:argv`。

### `taffish.core:normalize-input-context`

稳定性：稳定。

```lisp
(taffish.core:normalize-input-context context)
```

作用：把 context alist 转换为 `taf-context`，并补默认 container config。

已知 context key：

```text
:user :homedir :workdir :loaddir :argv :cmd :cpus :container
```

未知 key 会进入 `taf-context-extras`。

### `taffish.core:bind-taf`

稳定性：稳定。

```lisp
(taffish.core:bind-taf taf-program input-args &optional context)
```

作用：把 `taf-program`、输入参数和上下文绑定为 `taf-result`。

返回：`taf-result`。

副作用：无文件系统副作用。

特殊行为：如果 program 中存在 `<taf-app:...>`，且 argv 是 command mode，`missing-required` 诊断可能被忽略。

### `taffish.core:compile-taf-result`

稳定性：稳定。

```lisp
(taffish.core:compile-taf-result taf-result &optional emitters)
```

作用：从已绑定 `taf-result` 生成完整 shell 字符串。

返回：shell string，包含 `#!/bin/sh`。

### `taffish.core:compile-taf`

稳定性：半稳定。

```lisp
(taffish.core:compile-taf taf-result-or-program &optional emitters)
```

作用：根据输入类型分发到编译函数。

当前只有 `taf-result` 路径可用。传入 `taf-program` 会进入 `compile-taf-program`，但该接口尚未实现。

### 内部保留：`compile-taf-program`

稳定性：保留。

当前不导出且未实现。不要在新代码中通过内部 package 访问它。

原因：从 `taf-program` 直接编译需要决定默认 input args 和 context，这会引入隐式语义。当前稳定链路仍是：

```text
parse-taf -> bind-taf -> compile-taf-result
```

## 数据结构 API

稳定性：半稳定。

以下结构和 accessor 已导出，供调试和跨模块传递：

| 结构 | 说明 |
| --- | --- |
| `taf-token` | 行内 token。 |
| `taf-line` | 逻辑行。 |
| `taf-context` | 运行上下文。 |
| `taf-program` | parser 输出。 |
| `taf-result` | binder 输出。 |

这些结构字段目前直接暴露。可以读，但不要在外部随意构造不完整对象再交给 compiler。优先使用 `parse-taf`、`normalize-input-context`、`bind-taf` 生成合法对象。

## 错误 API

### `taffish.core:taffish-error`

稳定性：稳定。

字段 accessor：

1. `taffish-error-message`
2. `taffish-error-line`
3. `taffish-error-column`
4. `taffish-error-source-string`

### `taffish.core:signal-taffish-error`

稳定性：半稳定。

```lisp
(taffish.core:signal-taffish-error message
  :line line
  :column column
  :source-string source-string)
```

内部模块可用它抛出带位置错误。注意当前仍有部分普通 `error`，错误模型尚未完全统一。

## 调用示例

```lisp
(let* ((taf-code "ARGS
<!(--/-n)name>
RUN
<shell>
echo ::name::")
       (shell (taffish.core:taffish-to-shell
               taf-code
               '("--name" "Alice")
               '((:cmd . "demo")
                 (:argv . ("--name" "Alice"))
                 (:user . "alice")
                 (:workdir . "/tmp")
                 (:loaddir . "/tmp")))))
  shell)
```

## 常见误用

1. 直接调用 `compile-taf-program`。
2. 传入未经过 `bind-taf` 的 program 给 compiler。
3. 在上层代码依赖 `%` 开头内部函数。
4. 在外部手写 `taf-result`，但缺少 `args-result` 或 context。
