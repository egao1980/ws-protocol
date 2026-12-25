(in-package #:ws-protocol/tests)

;;; 0.9.0: ws-protocol#35 (a server selects a subprotocol; CONNECTION-PROTOCOL
;;; says which one a connection speaks).

(defclass old-server-backend (mock-backend) ()
  (:documentation "A backend written against 0.8.0: no :PROTOCOLS key."))

(defmethod ws-protocol:accept ((backend old-server-backend) env &key compression)
  (declare (ignore env compression))
  (make-instance 'ws-connection :url "/old"))

(defmethod make-ws-server ((backend old-server-backend)
                           &key host port path ssl-cert ssl-key
                             on-connect transport compression)
  (declare (ignore host ssl-cert ssl-key on-connect transport compression))
  (make-instance 'ws-server :port port :path path))

(defclass selecting-backend (mock-backend)
  ((seen :initform nil :accessor backend-seen))
  (:documentation "A backend written against 0.9.0."))

(defclass answered-connection (ws-connection) ())

(defmethod ws-protocol:accept ((backend selecting-backend) env
                               &key compression protocols)
  (declare (ignore compression))
  (setf (backend-seen backend) protocols)
  (make-instance 'answered-connection
                 :url "/new"
                 :protocol (select-ws-protocol (env-sec-websocket-protocol env)
                                               protocols)))

(defmethod accept-response ((connection answered-connection))
  (list :response (connection-protocol connection)))

(defmethod make-ws-server ((backend selecting-backend)
                           &key host port path ssl-cert ssl-key
                             on-connect transport compression protocols)
  (declare (ignore host ssl-cert ssl-key on-connect transport compression))
  (make-instance 'ws-server :port port :path path :protocols protocols))

(defun %offer-env (offer)
  (let ((headers (make-hash-table :test 'equal)))
    (when offer
      (setf (gethash "sec-websocket-protocol" headers) offer))
    (list :path-info "/ws" :headers headers)))

(deftest-parametrize select-ws-protocol-picks-the-servers-first
    ((offered supported expected)
     :ids ("server-order" "one-in-common" "offer-as-list" "none-in-common"
           "server-speaks-none" "client-offers-none" "case-matters"
           "spaces-around-commas" "empty-offer")
     ("chat, superchat" '("superchat" "chat") "superchat")
     ("chat, superchat" '("mqtt" "chat") "chat")
     ('("chat" "superchat") '("superchat") "superchat")
     ("chat, superchat" '("mqtt") nil)
     ("chat" '() nil)
     (nil '("chat") nil)
     ("Chat" '("chat") nil)
     ("  a ,b,  ui-wire.1  " '("ui-wire.1") "ui-wire.1")
     ("" '("chat") nil))
  (ok (equal expected (select-ws-protocol offered supported))))

(deftest env-sec-websocket-protocol-reads-the-offer
  (ok (equal "chat, superchat"
             (env-sec-websocket-protocol (%offer-env "chat, superchat"))))
  (ok (null (env-sec-websocket-protocol (%offer-env nil))))
  (ok (equal "a" (env-sec-websocket-protocol '(:sec-websocket-protocol "a")))))

(deftest connection-protocol-reader
  (ok (null (connection-protocol (make-instance 'ws-connection :url "ws://h/")))
      "none selected: NIL")
  (let ((conn (make-instance 'ws-connection :url "ws://h/" :protocol "chat")))
    (ok (equal "chat" (connection-protocol conn)))
    (setf (connection-protocol conn) "superchat")
    (ok (equal "superchat" (connection-protocol conn)) "backends set it")))

(deftest facade-accept-passes-protocols
  (let* ((b (make-instance 'selecting-backend))
         (conn (ws:accept (%offer-env "chat, ui-wire.1")
                          :backend b :protocols '("ui-wire.1"))))
    (ok (equal '("ui-wire.1") (backend-seen b)))
    (ok (equal "ui-wire.1" (connection-protocol conn))))
  (let* ((b (make-instance 'selecting-backend))
         (conn (ws:accept (%offer-env "chat") :backend b)))
    (ok (null (backend-seen b)))
    (ok (null (connection-protocol conn)))))

(deftest facade-upgrade-passes-protocols
  (let* ((b (make-instance 'selecting-backend))
         (seen nil)
         (response (ws:upgrade (%offer-env "ui-wire.1")
                               :backend b :protocols '("ui-wire.1")
                               :on-connect (lambda (c) (setf seen (connection-protocol c))))))
    (ok (equal "ui-wire.1" seen) "selected before ON-CONNECT runs")
    (ok (equal '(:response "ui-wire.1") response))))

(deftest facade-make-server-passes-protocols
  (let ((server (ws:make-server :backend (make-instance 'selecting-backend)
                                :port 0 :path "/ws" :protocols '("a" "b"))))
    (ok (equal '("a" "b") (ws-server-protocols server))))
  (ok (null (ws-server-protocols (make-instance 'ws-server :port 0)))))

(deftest a-backend-of-080-still-loads-and-is-called
  (let ((b (make-instance 'old-server-backend)))
    (ok (equal "/old" (connection-url
                       (ws:accept (%offer-env "chat") :backend b :protocols '("chat"))))
        ":PROTOCOLS is ignored by a method that does not name it")
    (ok (equal "/ws" (ws-server-path
                      (ws:make-server :backend b :port 0 :path "/ws"
                                      :protocols '("chat")))))))

(deftest-parametrize server-protocols-are-checked
    ((call) :ids ("accept-space" "accept-crlf" "upgrade-space" "make-server-space")
     ((lambda (b) (ws:accept (%offer-env "chat") :backend b :protocols '("chat room"))))
     ((lambda (b) (ws:accept (%offer-env "chat") :backend b
                                                 :protocols (list (%crlf "chat" "evil: 1")))))
     ((lambda (b) (ws:upgrade (%offer-env "chat") :backend b :protocols '("chat room"))))
     ((lambda (b) (ws:make-server :backend b :port 0 :protocols '("chat room")))))
  (let ((b (make-instance 'selecting-backend)))
    (ok (signals (funcall call b) 'ws-protocol-error))
    (ok (null (backend-seen b)) "refused before the backend is asked")))
