(in-package #:ws-protocol/tests)

;;; 0.8.0: ws-protocol#31 (facade keys over a bound client; CR/LF refused in
;;; handshake fields) and ws-protocol#32 (client limits; public ready-state setter).

(defclass recording-backend (mock-backend)
  ((client :initform nil :accessor recorded-client)))

(defmethod ws-protocol:connect ((backend recording-backend) client url &key transport)
  (declare (ignore transport))
  (setf (recorded-client backend) client)
  (make-instance 'mock-connection :backend backend :url url :ready-state :open))

(defun %crlf (&rest parts)
  (format nil "~{~a~^~c~c~}"
          (loop for (p . more) on parts
                collect p
                when more collect #\return and collect #\newline)))

(deftest facade-keys-over-bound-client
  (let* ((backend (make-instance 'recording-backend))
         (bound (make-ws-client backend :verify t :headers '(("x-a" . "1")))))
    (let ((*ws-backend* backend) (*ws-client* bound))
      (ws:connect "ws://h/x" :auth '(:bearer "t") :verify nil)
      (let ((used (recorded-client backend)))
        (ok (not (eq bound used)) "a copy, not the bound client")
        (ok (equal '(:bearer "t") (ws-client-auth used)))
        (ok (null (ws-client-verify used)) "explicit :verify nil wins")
        (ok (equal '(("x-a" . "1")) (ws-client-headers used)) "unnamed keys keep the bound value"))
      (ok (null (ws-client-auth bound)) "the bound client is not changed")
      (ok (eq t (ws-client-verify bound)))
      (ws:connect "ws://h/y")
      (ok (eq bound (recorded-client backend)) "no keys: the bound client itself"))))

(deftest facade-async-keys-over-bound-client
  (let* ((backend (make-instance 'recording-backend))
         (bound (make-ws-client backend))
         (done nil))
    (let ((*ws-backend* backend) (*ws-client* bound))
      (blackbird:attach (ws:connect-async "ws://h/x" :protocols '("chat"))
                        (lambda (c) (declare (ignore c)) (setf done t))))
    (loop repeat 100 until done do (sleep 0.02))
    (ok done)
    (ok (equal '("chat") (ws-client-protocols (recorded-client backend))))
    (ok (null (ws-client-protocols bound)))))

(deftest copy-ws-client-overrides
  (let* ((c (make-ws-client (make-instance 'mock-backend) :protocols '("a")
                                                          :max-message-octets 10))
         (d (copy-ws-client c :protocols '("b"))))
    (ok (equal '("b") (ws-client-protocols d)))
    (ok (eql 10 (ws-client-max-message-octets d)))
    (ok (eq (ws-client-backend c) (ws-client-backend d)))))

(deftest-parametrize handshake-field-refused
    ((make) :ids ("header-value-crlf" "header-value-lf" "header-value-nul"
                  "header-name-space" "header-name-colon" "protocol-crlf"
                  "protocol-space" "bearer-crlf" "auth-string-crlf")
     ((lambda (b) (make-ws-client b :headers (list (cons "x-a" (%crlf "1" "x-b: 2"))))))
     ((lambda (b) (make-ws-client b :headers (list (cons "x-a" (format nil "1~cx" #\newline))))))
     ((lambda (b) (make-ws-client b :headers (list (cons "x-a" (format nil "1~cx" (code-char 0)))))))
     ((lambda (b) (make-ws-client b :headers '(("x a" . "1")))))
     ((lambda (b) (make-ws-client b :headers '(("x:a" . "1")))))
     ((lambda (b) (make-ws-client b :protocols (list (%crlf "chat" "evil: 1")))))
     ((lambda (b) (make-ws-client b :protocols '("chat room"))))
     ((lambda (b) (make-ws-client b :auth (list :bearer (%crlf "secret-token" "x: 1")))))
     ((lambda (b) (make-ws-client b :auth (%crlf "Bearer secret-token" "x: 1")))))
  (let ((b (make-instance 'mock-backend)))
    (ok (signals (funcall make b) 'ws-protocol-error))
    (let ((c (handler-case (funcall make b) (ws-protocol-error (c) c))))
      (ok (not (search "secret" (princ-to-string c))) "no value in the report")
      (ok (not (search "evil" (princ-to-string c)))))))

(deftest connect-checks-fields-set-after-creation
  (let* ((backend (make-instance 'recording-backend))
         (c (make-ws-client backend)))
    (setf (ws-client-headers c) (list (cons "x-a" (%crlf "1" "x-b: 2"))))
    (let ((*ws-backend* backend))
      (ok (signals (ws:connect "ws://h/x" :client c) 'ws-protocol-error))
      (ok (null (recorded-client backend)) "the backend never saw it"))))

(deftest http2-connect-headers-refuse-crlf
  (ok (signals (make-http2-websocket-connect-headers
                "wss://h/chat" (list (cons "x-a" (%crlf "1" "x-b: 2"))))
               'ws-protocol-error))
  (ok (signals (make-http2-websocket-connect-headers
                "wss://h/chat" nil :protocols (list (%crlf "chat" "evil: 1")))
               'ws-protocol-error))
  (ok (equal "chat, superchat"
             (cdr (assoc "sec-websocket-protocol"
                         (make-http2-websocket-connect-headers
                          "wss://h/chat" '(("x-a" . "1")) :protocols '("chat" "superchat"))
                         :test #'equal)))))

(deftest valid-fields-pass
  (let ((c (make-ws-client (make-instance 'mock-backend)
                           :headers '(("x-api-version" . "2026-12-17") (:x-trace . "a b"))
                           :protocols '("graphql-transport-ws" "v1.chat")
                           :auth '(:basic "user" "p:ss"))))
    (ok (ws-client-p c))
    (ok (null (check-ws-handshake-fields (ws-client-headers c) (ws-client-protocols c))))))

(deftest client-limit-options
  (let ((c (make-ws-client (make-instance 'mock-backend)
                           :max-message-octets (* 1024 1024) :close-timeout 2.5)))
    (ok (eql (* 1024 1024) (ws-client-max-message-octets c)))
    (ok (eql 2.5 (ws-client-close-timeout c))))
  (let ((c (make-ws-client (make-instance 'mock-backend))))
    (ok (null (ws-client-max-message-octets c)) "NIL: backend default")
    (ok (null (ws-client-close-timeout c))))
  (ok (signals (make-ws-client (make-instance 'mock-backend) :max-message-octets -1)
               'ws-protocol-error))
  (ok (signals (make-ws-client (make-instance 'mock-backend) :close-timeout "5")
               'ws-protocol-error)))

(deftest facade-passes-limit-options
  (let ((backend (make-instance 'recording-backend)))
    (let ((*ws-backend* backend))
      (ws:connect "ws://h/x" :max-message-octets 4096 :close-timeout 1))
    (ok (eql 4096 (ws-client-max-message-octets (recorded-client backend))))
    (ok (eql 1 (ws-client-close-timeout (recorded-client backend))))))

(deftest setf-ready-state
  (let ((conn (make-instance 'ws-connection :url "ws://h/")))
    (ok (eq :connecting (ready-state conn)))
    (setf (ready-state conn) :open)
    (ok (eq :open (ready-state conn)))
    (setf (ready-state conn) :closed)
    (ok (eq :closed (ready-state conn)))
    (ok (signals (setf (ready-state conn) :gone) 'ws-protocol-error))
    (ok (eq :closed (ready-state conn)))
    ;; The 0.7 name still works for one release.
    (setf (%connection-ready-state conn) :open)
    (ok (eq :open (ready-state conn)))))
