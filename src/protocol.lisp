(in-package #:ws-protocol)

;;; Protocol generics. Backends specialize CONNECT / SEND-* / …

(defgeneric connect (backend client url &key transport)
  (:documentation
   "Blocking connect → WS-CONNECTION (open after handshake).

    TRANSPORT — :auto | :http/1.1 | :http/2 (overrides CLIENT :transport).
    :BEFORE checks CLIENT's handshake fields (CR, LF, NUL refused; 0.8.0)
    and resolves the transport against BACKEND-WS-TRANSPORTS.")
  (:method :before ((backend ws-backend) client url &key transport)
    (declare (ignore url))
    (when client (%check-client client))
    (resolve-ws-transport backend client :transport transport)
    (resolve-ws-compression backend client))
  (:method ((backend ws-backend) client url &key transport)
    (declare (ignore client url transport))
    (error 'unsupported-operation :operation 'connect
                                  :message (format nil "backend ~A does not implement CONNECT"
                                                   (backend-name backend)))))

(defgeneric connect-async (backend client url &key transport callback error-callback)
  (:documentation
   "Start CONNECT off the calling thread.
    CALLBACK receives WS-CONNECTION; ERROR-CALLBACK a condition.
    Default: BT thread around CONNECT.")
  (:method :before ((backend ws-backend) client url &key transport callback error-callback)
    (declare (ignore url callback error-callback))
    (when client (%check-client client))
    (resolve-ws-transport backend client :transport transport)
    (resolve-ws-compression backend client))
  (:method ((backend ws-backend) client url &key transport callback error-callback)
    (bt:make-thread
     (lambda ()
       (handler-case
           (let ((conn (connect backend client url :transport transport)))
             (when callback (funcall callback conn)))
         (error (e)
           (if error-callback
               (funcall error-callback e)
               (warn "ws connect-async error (no handler): ~A" e)))))
     :name "ws-protocol-connect-async")))

(defun ensure-connection-open (connection operation)
  "T when CONNECTION can still send. Once READY-STATE is :CLOSING or :CLOSED,
signal WS-CONNECTION-CLOSED for OPERATION with a CONTINUE restart that drops
the message: ENSURE-CONNECTION-OPEN then returns NIL. Backends call it first
in SEND-TEXT, SEND-BINARY and PING (0.7.0)."
  (if (member (ready-state connection) '(:closing :closed))
      (restart-case (error 'ws-connection-closed :connection connection
                                                 :operation operation)
        (continue ()
          :report "Drop the message and go on."
          nil))
      t))

(defgeneric send-text (connection text &key)
  (:documentation "Send TEXT frame. TEXT is a string. On a closed or closing
connection: WS-CONNECTION-CLOSED (ENSURE-CONNECTION-OPEN), never a silent drop.")
  (:method ((connection ws-connection) text &key)
    (declare (ignore text))
    (error 'unsupported-operation :operation 'send-text)))

(defgeneric send-binary (connection octets &key)
  (:documentation "Send BINARY frame. OCTETS is a vector of (unsigned-byte 8).
On a closed or closing connection: WS-CONNECTION-CLOSED, as SEND-TEXT.")
  (:method ((connection ws-connection) octets &key)
    (declare (ignore octets))
    (error 'unsupported-operation :operation 'send-binary)))

(defgeneric ping (connection &optional payload &key)
  (:documentation "Send ping; optional PAYLOAD octets. On a closed or closing
connection: WS-CONNECTION-CLOSED, as SEND-TEXT.")
  (:method ((connection ws-connection) &optional payload &key)
    (declare (ignore payload))
    (error 'unsupported-operation :operation 'ping)))

(defgeneric close-connection (connection &key code reason)
  (:documentation "Close CONNECTION with optional CODE/REASON.")
  (:method ((connection ws-connection) &key code reason)
    (declare (ignore code reason))
    (error 'unsupported-operation :operation 'close-connection)))

(defgeneric on-event (connection event handler)
  (:documentation
   "Register HANDLER for EVENT (:open :message :close :error :pong).
    Handler arity matches websocket-driver / event-emitter conventions.")
  (:method ((connection ws-connection) event handler)
    (declare (ignore event handler))
    (error 'unsupported-operation :operation 'on-event)))

(defun env-sec-websocket-protocol (env)
  "0.9.0: Sec-WebSocket-Protocol from a Clack ENV plist: the subprotocols the
   client offers, as the header's text, or NIL."
  (or (getf env :sec-websocket-protocol)
      (header-map-get-ci (getf env :headers) "sec-websocket-protocol")))

(defun select-ws-protocol (offered supported)
  "0.9.0: the subprotocol a server answers with, or NIL for none: the first
   of SUPPORTED (strings, the server's order of preference) that the client
   offered. OFFERED is the Sec-WebSocket-Protocol text (comma-separated) or
   a list of strings. Names compare case-sensitively (RFC 6455 4.2.2)."
  (let ((offer (if (stringp offered)
                   (loop for part in (uiop:split-string offered :separator ",")
                         for name = (string-trim '(#\Space #\Tab) part)
                         unless (string= name "") collect name)
                   offered)))
    (find-if (lambda (name) (member name offer :test #'string=)) supported)))

(defgeneric accept (backend env &key compression &allow-other-keys)
  (:documentation
   "Accept a WebSocket from a Clack ENV → WS-CONNECTION.
    H1 Upgrade or H2 Extended CONNECT (`extended-connect-request-p`).
    COMPRESSION — NIL | :deflate (RFC 7692 permessage-deflate).
    PROTOCOLS (0.9.0) — the subprotocols the server speaks, in its order of
    preference: the backend answers with SELECT-WS-PROTOCOL of the client's
    offer and sets CONNECTION-PROTOCOL. A method that does not name the key
    selects none.
    Return ACCEPT-RESPONSE of the connection from the Clack app to start it.")
  (:method ((backend ws-backend) env &key compression)
    (declare (ignore env compression))
    (error 'unsupported-operation :operation 'accept
                                  :message (format nil "backend ~A does not implement ACCEPT"
                                                   (backend-name backend)))))

(defgeneric accept-response (connection)
  (:documentation
   "Clack response that finishes the upgrade of CONNECTION (from ACCEPT).
    Return it from the Clack app that received the request env: the server
    then writes the handshake and starts reading frames. The backend sets
    the ready state to :open once the connection is started.
    Register ON-EVENT handlers before returning it.")
  (:method ((connection ws-connection))
    (error 'unsupported-operation :operation 'accept-response
           :message (format nil "~A does not implement ACCEPT-RESPONSE"
                            (class-name (class-of connection))))))

(defgeneric make-ws-server (backend &key host port path ssl-cert ssl-key
                                      on-connect transport compression
                            &allow-other-keys)
  (:documentation
   "Return a stopped WS-SERVER ready to START-WS-SERVER.
    TRANSPORT — :auto | :http/1.1 (RFC 6455 Upgrade) | :http/2 (RFC 8441).
    :http/2 requires :ssl-cert / :ssl-key.
    COMPRESSION — NIL | :deflate (RFC 7692 permessage-deflate).
    PROTOCOLS (0.9.0) — the subprotocols the server speaks, as for ACCEPT;
    WS-SERVER-PROTOCOLS of the server. A method that does not name the key
    selects none.")
  (:method ((backend ws-backend) &key host port path ssl-cert ssl-key
                                   on-connect transport compression)
    (declare (ignore host port path ssl-cert ssl-key on-connect transport
                     compression))
    (error 'unsupported-operation :operation 'make-ws-server
                                  :message (format nil "backend ~A does not implement MAKE-WS-SERVER"
                                                   (backend-name backend)))))

(defgeneric start-ws-server (server &key background)
  (:documentation "Bind/listen. BACKGROUND T → return immediately.")
  (:method ((server ws-server) &key background)
    (declare (ignore background))
    (error 'unsupported-operation :operation 'start-ws-server)))

(defgeneric stop-ws-server (server)
  (:documentation "Stop accepting.")
  (:method ((server ws-server))
    (setf (ws-server-running-p server) nil)
    server))
