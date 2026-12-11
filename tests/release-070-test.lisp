(in-package #:ws-protocol/tests)

;;; 0.7.0: WS-CONNECTION-CLOSED + ENSURE-CONNECTION-OPEN
;;; (ws-backend-websocket-driver#24: a send after close was a silent drop).

(defclass guarded-connection (mock-connection) ())

(defmethod ws-protocol:send-text ((connection guarded-connection) text &key)
  (when (ensure-connection-open connection 'send-text)
    (push text (mock-inbox connection))
    t))

(defun %guarded (state)
  (make-instance 'guarded-connection :url "ws://h/x" :ready-state state))

(deftest ensure-connection-open-on-open
  (ok (eq t (ensure-connection-open (%guarded :open) 'send-text)))
  (ok (eq t (ensure-connection-open (%guarded :connecting) 'send-text))))

(deftest send-on-closed-connection-signals
  (dolist (state '(:closing :closed))
    (let ((conn (%guarded state)))
      (ok (signals (ws:send conn "x") 'ws-connection-closed) (format nil "~S signals" state))
      (ok (typep (handler-case (ws:send conn "x") (error (e) e))
                 'ws-connection-error)
          "a WS-CONNECTION-ERROR")
      (let ((e (handler-case (ws:send conn "x") (ws-connection-closed (e) e))))
        (ok (eq conn (ws-connection-closed-connection e)))
        (ok (eq 'send-text (ws-connection-closed-operation e)))
        (ok (search "closed connection" (princ-to-string e))))
      (ok (null (mock-inbox conn)) "nothing sent"))))

(deftest continue-drops-the-message
  (let ((conn (%guarded :closed)))
    (ok (null (handler-bind ((ws-connection-closed #'continue))
                (ws:send conn "x"))))
    (ok (null (mock-inbox conn)))))
