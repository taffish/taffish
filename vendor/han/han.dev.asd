(asdf:defsystem "han.dev"
  :description "Han foundational Common Lisp utilities"
  :author "Kaiyuan Han"
  :license "MIT"
  :version "0.5.0"
  :depends-on ("han" "uiop")
  :serial t
  :components
  ((:module "test" :components ((:file "test")))
   (:module "host" :components ((:file "test")))
   (:module "process" :components ((:file "test")))
   (:module "digest" :components ((:file "test")))
   (:module "deflate" :components ((:file "test")))
   (:module "zip" :components ((:file "test")))
   (:module "source" :components ((:file "test")))
   (:module "os" :components ((:file "test")))
   (:module "path" :components ((:file "test")))
   (:module "json" :components ((:file "test")))
   (:module "args" :components ((:file "test")))
   (:module "tests" :components ((:file "cli") (:file "files")))))
