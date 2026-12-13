(in-package :taffish.mcp)

;;;; ============================================================
;;;; taffish-mcp / i18n.lisp
;;;; ============================================================

(defparameter *taffish-mcp-cli-help-en*
  "{version}

Usage:
  taffish-mcp
  taffish-mcp approve PLAN_ID
  taffish-mcp (-h | --help | help)
  taffish-mcp (-v | --version | version)

Purpose:
  Start TAFFISH MCP for local references, App usage, TAF development
  and invocation previews. Use taffish_get_help topic reference offline.

Transport:
  stdio JSON-RPC. stdout is reserved for MCP messages; logs go to stderr.

Language:
  This human CLI help follows `taf config language` and TAFFISH_LANGUAGE.
  MCP tools, resources, prompts, schemas, and structured results stay English.

TAFFISH_MCP_MODE:
  classic (default)  Existing local management tools. No execution.
  readonly           Queries and previews only.
  execute            No management writes. Set TAFFISH_MCP_RUNNER to the
                     absolute path of this binary and TAFFISH_MCP_STATE to
                     a private directory outside the workspace. Review in
                     a separate human terminal before approving one plan.

Compile tools only preview shell. Publishing, container image builds
and arbitrary shell execution are unavailable.
")

(defparameter *taffish-mcp-cli-help-zh*
  "{version}

用法：
  taffish-mcp
  taffish-mcp approve PLAN_ID
  taffish-mcp (-h | --help | help)
  taffish-mcp (-v | --version | version)

用途：
  为 AI 客户端提供本地参考、App 用法、TAF 开发和调用预览。
  使用 taffish_get_help 的 reference 主题离线查阅规范。

传输：
  使用 stdio JSON-RPC。stdout 仅用于 MCP 消息，日志输出到 stderr。

语言：
  此人类 CLI help 遵循 `taf config language` 和 TAFFISH_LANGUAGE。
  MCP tools、resources、prompts、schema 和结构化结果始终保持英文。

TAFFISH_MCP_MODE：
  classic（默认）  保留已有本地管理工具，禁止执行。
  readonly         仅允许查询和预览。
  execute          禁用管理写入。TAFFISH_MCP_RUNNER 指向本程序的绝对路径，
                   TAFFISH_MCP_STATE 指向工作区外的私有目录。由用户在另一
                   终端审阅，每次只批准一份计划。

编译工具只提供 shell 预览。禁止发布、构建容器镜像和执行任意 shell。
")

(defun %get-taffish-mcp-cli-help-string ()
  (taffish.i18n:help-text
   "taffish-mcp" nil
   *taffish-mcp-cli-help-en*
   *taffish-mcp-cli-help-zh*
   (list (cons "version" *taffish-mcp-version*))))
