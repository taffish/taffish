(require :asdf)

;; Prefer this checkout even when a different vendor tree was loaded earlier.
(let* ((root (uiop:pathname-directory-pathname *load-truename*))
       (asdf:*central-registry* (cons root asdf:*central-registry*)))
  (asdf:load-asd (merge-pathnames "han.asd" root))
  (asdf:load-asd (merge-pathnames "han.dev.asd" root))
  (asdf:load-system "han.dev" :force '("han" "han.dev")))
