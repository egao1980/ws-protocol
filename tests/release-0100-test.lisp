(in-package #:ws-protocol/tests)

;;; 0.10.0: ws-protocol#40 (a refused handshake keeps the server's answer).

(deftest a-refused-handshake-keeps-the-answer
  (let ((refusal (make-condition 'ws-protocol:ws-handshake-error
                                 :message "the server refused the upgrade"
                                 :status 403 :answer "not from here")))
    (ok (eql (ws-protocol:ws-handshake-error-status refusal) 403))
    (ok (equal (ws-protocol:ws-handshake-error-answer refusal) "not from here"))
    (ng (search "not from here" (princ-to-string refusal))
        "the report never repeats what the server wrote")))

(deftest-parametrize a-handshake-error-reports-its-status
    ((arguments report)
     :ids ("nothing-known" "status" "message" "message-and-status")
     ('() "")
     ('(:status 503) "the server answered the handshake with 503")
     ('(:message "no TLS") "no TLS")
     ('(:message "refused" :status 503) "refused (status 503)"))
  (let ((refusal (apply #'make-condition 'ws-protocol:ws-handshake-error arguments)))
    (ok (equal (princ-to-string refusal) report))
    (ok (null (ws-protocol:ws-handshake-error-answer refusal)))))
