(asdf:defsystem "han"
  :description "Han foundational Common Lisp utilities"
  :author "Kaiyuan Han"
  :license "MIT"
  :version "0.5.1"
  :serial t
  :components
  ((:module "test"
    :serial t
    :components
    ((:file "package")
     (:file "core")))
   (:module "host"
    :serial t
    :components
    ((:file "package")
     (:file "characters")
     (:file "common")
     (:file "parameters")
     #+lispworks
     (:file "lispworks")
     #+sbcl
     (:file "sbcl")
     #+(and ecl unicode (or darwin linux))
     (:file "ecl")
     #+(and ccl 64-bit-target (or darwin linux))
     (:file "ccl")
     #-(or lispworks sbcl (and ecl unicode (or darwin linux))
           (and ccl 64-bit-target (or darwin linux)))
     (:file "unsupported")
     (:file "files-native")
     (:file "files")
     (:file "child")
     #+(and (or darwin macosx linux) (or sbcl lispworks (and ecl unicode) (and ccl 64-bit-target)))
     (:file "child-native")
     #+(and linux (or x86-64 x86_64) (or sbcl lispworks (and ecl unicode) (and ccl 64-bit-target)))
     (:static-file "child-linux.c")
     #+(and linux (or x86-64 x86_64) (or sbcl lispworks (and ecl unicode) (and ccl 64-bit-target)))
     (:file "child-linux")
     #-(and (or darwin macosx linux) (or sbcl lispworks (and ecl unicode) (and ccl 64-bit-target)))
     (:file "child-unsupported")))
   (:module "process"
    :serial t
    :components
    ((:file "package")
     (:file "result")
     (:file "supervise")))
   (:module "digest"
    :serial t
    :components
    ((:file "package")
     (:file "core")
     (:file "sha256")))
   (:module "deflate"
    :serial t
    :components
    ((:file "package")
     (:file "codes")
     (:file "inflate")))
   (:module "zip"
    :serial t
    :components
    ((:file "package")
     (:file "directory")
     (:file "reader")))
   (:module "source"
    :serial t
    :components
    ((:file "package")
     (:file "char-source")))
   (:module "os"
    :serial t
    :components
    ((:file "package")
     (:file "io")
     (:file "env")
     (:file "run-shell")))
   (:module "path"
    :serial t
    :components
    ((:file "package")
     (:file "core")))
   (:module "json"
    :serial t
    :components
    ((:file "package")
     (:file "core")))
   (:module "args"
    :serial t
    :components
    ((:file "package")
     (:file "lexer")
     (:file "spec")
     (:file "bind")
     (:file "query")))))
