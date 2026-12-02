(in-package #:ws-protocol/tests)

;;; 0.5.0: ws-protocol#26 (WS-ERROR :CAUSE / WS-ERROR-CAUSE).

(defun %simple-cause (text)
  (make-condition 'simple-error :format-control "~a" :format-arguments (list text)))

(deftest ws-error-cause-defaults-to-nil
  (let ((c (make-condition 'ws-protocol:ws-error :message "boom")))
    (ok (null (ws-protocol:ws-error-cause c)))
    (ok (equal "boom" (princ-to-string c))
        "no cause → report unchanged")))

(deftest ws-error-cause-on-every-protocol-class
  (let ((cause (%simple-cause "read timed out in backend")))
    (dolist (class '(ws-protocol:ws-error
                     ws-protocol:ws-protocol-error
                     ws-protocol:ws-handshake-error
                     ws-protocol:ws-connection-error
                     ws-protocol:ws-timeout-error
                     ws-protocol:unsupported-operation
                     ws-protocol:ws-transport-not-available
                     ws-protocol:ws-compression-not-available))
      (let ((c (make-condition class :message "outer" :cause cause)))
        (ok (eq cause (ws-protocol:ws-error-cause c)) (format nil "~a reader" class))
        (ok (search "(cause: read timed out in backend)" (princ-to-string c))
            (format nil "~a report names the cause" class))))))

(deftest ws-error-cause-without-message
  (let ((c (make-condition 'ws-protocol:ws-timeout-error
                           :cause (%simple-cause "deadline passed"))))
    (ok (equal "(cause: deadline passed)" (princ-to-string c))
        "empty report → no leading space")))

(deftest ws-error-cause-not-repeated
  (let* ((cause (%simple-cause "connection refused"))
         (c (make-condition 'ws-protocol:ws-connection-error
                            :message "connect failed: connection refused"
                            :cause cause))
         (text (princ-to-string c)))
    (ok (= 1 (loop for start = 0 then (1+ pos)
                   for pos = (search "connection refused" text :start2 start)
                   while pos count t))
        "report already shows the cause: printed once")))

(deftest ws-error-unreadable-print-unchanged
  (let ((c (make-condition 'ws-protocol:ws-error :cause (%simple-cause "x"))))
    (ok (null (search "cause:" (prin1-to-string c))))))
