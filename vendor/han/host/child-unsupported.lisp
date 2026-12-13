(in-package :han.host)

(macrolet ((unavailable (&rest names)
             `(progn ,@(loop for name in names collect
                             `(defun ,name (&rest args)
                                (declare (ignore args))
                                (error 'unsupported-host-function
                                       :function-name ',name
                                       :implementation (lisp-implementation-type)))))))
  (unavailable monotonic-time %p-launch %p-events %p-collect-status %p-send %p-start-reaper))
