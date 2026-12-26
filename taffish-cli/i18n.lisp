(in-package :taffish.cli)

;;;; ============================================================
;;;; i18n.lisp
;;;; ============================================================

(defparameter *taffish-help-zh*
  "将 TAF 源码编译为 POSIX shell，输出到标准输出，不执行。

用法：
  taffish <FILE.TAF> [ARGS...]
  taffish [ARGS...]
  taffish -- [ARGS...]
  taffish [-h | --help]
  taffish [-v | --version]

输入：
  编译时，首参数为已存在的普通文件，则从该文件读取源码。
  否则从标准输入读取源码，全部参数交给 TAF 程序。
  注意：文件名不存在时也会读取标准输入，可能等待输入。
  开头的 -- 强制从标准输入读取，并转交后续参数。

编写 TAF：
  <shell> 下写 shell 命令。用 ::$1:: 引用首个位置参数（从 1 编号）。
  <taffish> 下可组合 [[taf: taf-demo-v1.0-r1 ]]，管道和重定向写在 ]] 外。
  命名参数示例 ::(--)name=World:: 接受 --name，省略时使用 World。
  标签单独成行，不写结束标签。标量按文本替换，不自动引用。

容器设置：
  TAFFISH_CONTAINER_BACKEND
    可选：apptainer、podman、docker；未设置时自动选择可用后端。
    仅影响 <container:...>，不覆盖显式指定后端的标签。

  TAFFISH_DOCKER_RUN_ARGS        追加 Docker 运行参数
  TAFFISH_PODMAN_RUN_ARGS        追加 Podman 运行参数
  TAFFISH_APPTAINER_RUN_ARGS     追加 Apptainer 运行参数

示例：
  taffish example.taf > example.sh
  taffish -- < example.taf > example.sh
  TAFFISH_CONTAINER_BACKEND=podman taffish example.taf > example.sh

语言：
  taf config language         查看当前语言及可用语言
  taf config language zh      切换中文；en 为英文，auto 跟随系统 [默认]

更多信息：
  官网：https://taffish.com
  Hub：https://taffish.github.io/
  支持：support@taffish.com")

(declaim (ftype (function () string) %get-taffish-help-string-english))

(defun %get-taffish-help-string ()
  (taffish.i18n:help-text
   "taffish" nil
   (%get-taffish-help-string-english)
   *taffish-help-zh*))

(taffish.i18n:register-message
 "taffish.cli.command-missing"
 "Command missing!"
 "缺少命令！")

(defun %taffish-command-missing-message ()
  (taffish.i18n:message "taffish.cli.command-missing"))

(taffish.i18n:register-message "taffish.cli.hint" "Hint:" "提示：")
(dolist (entry
         '(("arg-close" "Close the argument with :: on the same line."
                         "在同一行用 :: 结束参数。")
           ("call-close" "Close the call with ]] before any outer pipe or redirection."
                         "用 ]] 结束调用，再写外层管道或重定向。")
           ("call" "Use [[taf: taf-NAME ... ]] for a child App. Write ordinary shell commands outside it."
                   "子 App 用 [[taf: taf-NAME ... ]]，普通 shell 命令写在调用外。")
           ("position" "Supply the missing positional value. Keep the placeholder in the source."
                       "按顺序传入缺少的位置参数，保留源码中的占位符。")
           ("block" "Pass {entry} followed by the tokens for this block."
                    "先传入 {entry}，再逐项传入该参数块的值。")
           ("option" "Pass {entry} followed by its value."
                     "传入 {entry} 及其值。")
           ("spec" "Check the parameter syntax. For example, ::$1:: reads a positional value."
                   "检查参数语法，例如用 ::$1:: 读取位置参数。")
           ("entry" "Declare an input or a default. For example, ::(--)name=World:: accepts --name."
                    "声明输入方式或默认值。例如 ::(--)name=World:: 接受 --name。")
           ("tag" "Use a supported tag such as <shell> or <taffish> on its own line."
                  "单独一行写入支持的标签，例如 <shell> 或 <taffish>。")
           ("empty-tag" "Add a command under the tag. TAF needs no closing tag."
                        "在标签下写入命令。TAF 不需要结束标签。")
           ("duplicate-run" "Keep one RUN and put successive tagged blocks under it."
                            "只保留一个 RUN，在下面依次写多个带标签的块。")
           ("duplicate-args" "Group all declarations under one ARGS before RUN."
                             "把所有声明集中在 RUN 前的同一个 ARGS 中。")
           ("args-first" "Move the ARGS block before RUN."
                         "将 ARGS 块移到 RUN 前。")
           ("args-head" "Keep only the declaration in the tag. Put a default on the next line."
                        "标签内只写参数声明，默认值写在下一行。")))
  (taffish.i18n:register-message (concatenate 'string "taffish.cli.hint." (first entry))
                                 (second entry) (third entry)))
