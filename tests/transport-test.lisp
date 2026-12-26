(in-package #:ws-protocol/tests)

(deftest normalize-ws-transport-keywords
  (ok (eq :auto (normalize-ws-transport nil)))
  (ok (eq :http/1.1 (normalize-ws-transport :http/1.1)))
  (ok (eq :http/2 (normalize-ws-transport "h2")))
  (ok (eq :http/1.1 (normalize-ws-transport "upgrade")))
  (ok (eq :http/2 (normalize-ws-transport "rfc8441"))))

(deftest backend-ws-transports-default-empty
  (let ((b (make-instance 'ws-backend :name "bare")))
    (ok (null (backend-ws-transports b)))
    (ok (not (backend-supports-ws-transport-p b :auto)))
    (ok (not (backend-supports-ws-transport-p b :http/1.1)))))

(deftest make-http2-websocket-connect-headers-rfc8441
  (let* ((uri (quri:uri "wss://example.com:8443/chat?x=1"))
         (hdrs (make-http2-websocket-connect-headers
                uri '(("X-Token" . "a") ("Connection" . "upgrade"))
                :protocols '("chat" "superchat"))))
    (ok (equal "CONNECT" (cdr (assoc :method hdrs))))
    (ok (equal "websocket" (cdr (assoc :protocol hdrs))))
    (ok (equal "https" (cdr (assoc :scheme hdrs))))
    (ok (equal "/chat?x=1" (cdr (assoc :path hdrs))))
    (ok (equal "example.com:8443" (cdr (assoc :authority hdrs))))
    (ok (equal "chat, superchat"
               (cdr (assoc "sec-websocket-protocol" hdrs :test #'string=))))
    (ok (equal "a" (cdr (assoc "x-token" hdrs :test #'string=))))
    (ok (null (assoc "connection" hdrs :test #'string-equal)))))

(deftest extended-connect-request-p-from-env
  (ok (extended-connect-request-p
       (list :request-method "CONNECT" :protocol "websocket")))
  (ng (extended-connect-request-p
       (list :request-method :get :protocol "websocket")))
  (ok (equal "websocket" (extended-connect-protocol (list :protocol "websocket")))))

(deftest protocol-header-is-no-extended-connect
  ;; #38: a client field cannot stand for the :protocol pseudo-header.
  (dolist (name '("protocol" ":protocol"))
    (let ((headers (make-hash-table :test 'equal)))
      (setf (gethash name headers) "websocket")
      (let ((env (list :request-method :connect :headers headers)))
        (ok (null (extended-connect-protocol env)) name)
        (ok (not (extended-connect-request-p env)) name)
        (ok (extended-connect-request-p (list* :protocol "websocket" env)) name)))))

(deftest normalize-ws-compression
  (ok (null (normalize-ws-compression nil)))
  (ok (eq :deflate (normalize-ws-compression :deflate)))
  (ok (eq :deflate (normalize-ws-compression :permessage-deflate)))
  (ok (eq :deflate (normalize-ws-compression "deflate")))
  (ok (null (normalize-ws-compression "off"))))

(deftest backend-ws-compressions-default-empty
  (let ((b (make-instance 'ws-backend :name "bare")))
    (ok (null (backend-ws-compressions b)))
    (ok (backend-supports-ws-compression-p b nil))
    (ok (not (backend-supports-ws-compression-p b :deflate)))))

(deftest parse-sec-websocket-extensions-deflate
  (let ((exts (parse-sec-websocket-extensions
               "permessage-deflate; client_no_context_takeover, mux")))
    (ok (equal "permessage-deflate" (car (first exts))))
    (ok (eq t (cdr (assoc "client_no_context_takeover" (cdr (first exts))
                          :test #'string=))))
    (ok (permessage-deflate-accepted-p
         "permessage-deflate; server_no_context_takeover"))
    (ok (not (permessage-deflate-accepted-p "mux")))))

(deftest permessage-deflate-offer-mentions-extension
  (ok (search "permessage-deflate" (permessage-deflate-offer)))
  (ok (search "permessage-deflate" (permessage-deflate-response))))

(deftest resolve-ws-compression-rejects-unsupported
  (let ((b (make-instance 'ws-backend :name "bare"))
        (c (make-ws-client (make-instance 'ws-backend :name "bare")
                           :compression :deflate)))
    (ok (signals (resolve-ws-compression b c) 'ws-compression-not-available))))

(deftest feature-or-env-enabled-p-basic
  (ok (feature-or-env-enabled-p :common-lisp))
  (ok (not (feature-or-env-enabled-p :definitely-not-a-feature-xyzzy)))
  (let ((name "WS_PROTOCOL_FEATURE_OR_ENV_TEST"))
    (setf (uiop:getenv name) "1")
    (ok (feature-or-env-enabled-p nil name))
    (setf (uiop:getenv name) "0")
    (ok (not (feature-or-env-enabled-p nil name)))
    (setf (uiop:getenv name) "")))
