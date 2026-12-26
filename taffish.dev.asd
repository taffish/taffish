(asdf:defsystem "taffish.dev"
  :description "TAFFISH project (core + cli)"
  :author "Kaiyuan Han"
  :license "Apache-2.0"
  :version "0.13.1"
  :depends-on ((:version "han" "0.5.1"))
  :serial t
  :components
  (;; -------------------------
   ;; shared i18n
   ;; -------------------------
   (:module "taffish-i18n"
    :serial t
    :components
    ((:file "package")
     (:file "locale")
     (:file "render")
     (:file "catalog")
     (:file "builtin")
     (:file "test")))

   ;; -------------------------
   ;; taffish-core
   ;; -------------------------
   (:module "taffish-core"
    :serial t
    :components
    ((:file "package")
     (:file "model")
     (:file "lexer")
     (:file "parser")
     (:file "input")
     (:file "binder")
     (:module "emitter"
      :serial t
      :components
      ((:file "model")
       (:file "registry")
       (:module "builtins"
        :serial t
        :components
                ((:file "taf-app")
                 (:file "taffish")
                 (:file "shell")
                 (:file "container")))))
     (:file "flow")
     (:file "compiler")
     (:file "main")
     (:file "test")))

   ;; -------------------------
   ;; taf-core
   ;; -------------------------
   (:module "taf-core"
    :serial t
    :components
    ((:file "package")
     (:file "version")
     (:file "display")
     (:file "display-test")
     (:file "progress")
     (:file "progress-test")
     (:module "project"
     :serial t
     :components
      ((:file "i18n")
       (:file "common")
       (:file "digest")
       (:file "interface-reader")
       (:file "interface-metadata")
       (:file "interface-io")
       (:file "interface-form-rules")
       (:file "interface-bind-values")
       (:file "interface-bind-conditions")
       (:file "interface-bind-plan")
       (:file "interface-profile")
       (:file "interface-v1")
       (:file "interface-v1-form")
       (:file "interface-bind")
       (:file "interface-bind-test")
       (:file "new")
       (:file "check")
       (:file "compile")
       (:file "build")
       (:file "run")
       (:file "publish")
       (:file "test")
       (:file "publish-regression-test")))
     (:module "hub"
     :serial t
     :components
      ((:file "i18n")
       (:file "catalog-common")
       (:file "info")
       (:file "catalog-manifest")
       (:file "catalog-verify")
       (:file "catalog-fetch")
       (:file "catalog-cache")
       (:file "catalog-history")
       (:file "catalog-object")
       (:file "update")
       (:file "search")
       (:file "install-interface-store")
       (:file "install-interface")
       (:file "install")
       (:file "uninstall")
       (:file "list")
       (:file "which")
       (:file "diagnostics")
       (:file "repair")
       (:file "upgrade")
       (:file "interface-upgrade")
       (:file "installed-view")
       (:file "interface-status")
       (:file "flow-help")
       (:file "invocation")
       (:file "test")
       (:file "interface-upgrade-test")
       (:file "interface-status-test")
       (:file "repair-test")
       (:file "catalog-manifest-test")
       (:file "catalog-verify-test")
       (:file "catalog-fetch-test")
       (:file "catalog-test")
       (:file "catalog-history-test")
       (:file "install-interface-store-test")
       (:file "install-store-test")
       (:file "install-interface-test")))
     (:module "system"
     :serial t
     :components
     ((:file "home")
      (:file "config")
      (:file "history-i18n")
      (:file "history")
      (:file "doctor-i18n")
      (:file "doctor")
      (:file "test")))))

   ;; -------------------------
   ;; taffish-cli (可执行入口相关)
   ;; -------------------------
   (:module "taffish-cli"
    :serial t
    :components
    ((:file "package")
     (:file "i18n")
     (:file "run")
     (:file "main")
     (:file "test")))

   ;; -------------------------
   ;; taf-cli
   ;; -------------------------
   (:module "taf-cli"
    :serial t
    :components
    ((:file "package")
     (:file "i18n")
     (:file "run")
     (:file "main")
     (:file "test")))

   ;; -------------------------
   ;; taffish-mcp
   ;; -------------------------
   (:module "docs/standards/en"
    :components
    ((:static-file "taf-language-spec.md")
     (:static-file "taffish-project-spec.md")
     (:static-file "argument-passing.md")
     (:static-file "generated-shell-contract.md")
     (:static-file "runtime-container-spec.md")))
   (:module "taffish-mcp"
    :serial t
    :components
    ((:file "package")
     (:file "mode")
     (:file "protocol")
     (:file "reference")
     (:file "i18n")
     (:file "compiler")
     (:file "app")
     (:file "project")
     (:file "tools")
     (:file "interface")
     (:file "runner-policy")
     (:file "runner-oci")
     (:file "runner")
     (:file "invocation")
     (:file "resources")
     (:file "prompts")
     (:file "server")
     (:file "reference-test")
     (:file "interface-test")
     (:file "invocation-test")
     (:file "runner-test")
     (:file "main")
     (:file "test")))
   ))
