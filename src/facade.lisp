(in-package #:ws)

;;; Thin browser-shaped helpers (API.md facade layer).

(defun %backend (backend)
  (or backend
      *ws-backend*
      (error 'ws-error :message "*ws-backend* is not bound")))

(defun connect (url &key (backend nil) (client nil clientp)
                      headers protocols auth proxy (verify t) ca-path
                      (transport :auto) compression)
  "Blocking WebSocket connect → WS-CONNECTION.

   TRANSPORT — :auto | :http/1.1 (RFC 6455 Upgrade) | :http/2 (RFC 8441).
   COMPRESSION — NIL | :deflate (RFC 7692 permessage-deflate)."
  (let* ((backend (%backend backend))
         (client (if clientp
                     client
                     (or *ws-client*
                         (make-ws-client backend
                                         :headers headers
                                         :protocols protocols
                                         :transport transport
                                         :auth auth
                                         :proxy proxy
                                         :verify verify
                                         :ca-path ca-path
                                         :compression compression)))))
    (ws-protocol:connect backend client url :transport transport)))

(defun connect-async (url &key (backend nil) (client nil clientp)
                            headers protocols auth proxy (verify t) ca-path
                            (transport :auto) compression)
  "Async connect → Blackbird promise of WS-CONNECTION.
   Do not call blocking CONNECT on an event-protocol loop thread."
  (let* ((backend (%backend backend))
         (client (if clientp
                     client
                     (or *ws-client*
                         (make-ws-client backend
                                         :headers headers
                                         :protocols protocols
                                         :transport transport
                                         :auth auth
                                         :proxy proxy
                                         :verify verify
                                         :ca-path ca-path
                                         :compression compression)))))
    (blackbird:with-promise (resolve reject)
      (ws-protocol:connect-async
       backend client url
       :transport transport
       :callback (lambda (conn) (resolve conn))
       :error-callback (lambda (e) (reject e))))))

(defun send (connection message &key (type :text))
  "Send MESSAGE (:text string or :binary octets)."
  (ecase type
    (:text (send-text connection message))
    (:binary (send-binary connection message))))

(defun ping (connection &optional payload)
  (ws-protocol:ping connection payload))

(defun close (connection &key code reason)
  (close-connection connection :code code :reason reason))

(defun on (connection event handler)
  (on-event connection event handler))

(defmacro with-connection ((var url &rest keys) &body body)
  "Bind VAR to a connected client; CLOSE on exit."
  `(let ((,var (connect ,url ,@keys)))
     (unwind-protect (progn ,@body)
       (ignore-errors (close ,var)))))

(defun accept (env &key (backend nil) compression)
  "Accept a WebSocket from Clack ENV → WS-CONNECTION (:connecting).
   Register handlers with ON, then return (ACCEPT-RESPONSE connection)
   from the Clack app. UPGRADE does both."
  (ws-protocol:accept (%backend backend) env :compression compression))

(defun upgrade (env &key (backend nil) compression on-connect)
  "Accept a WebSocket from Clack ENV inside your own Clack app and return
   the Clack response that starts it.

   ON-CONNECT — function of the WS-CONNECTION, called before the response
   is returned: register ON handlers there.
   COMPRESSION — NIL | :deflate (RFC 7692 permessage-deflate).

   (lambda (env)
     (if (string= (getf env :path-info) \"/ws\")
         (ws:upgrade env :on-connect #'session)
         (static env)))"
  (let ((connection (accept env :backend backend :compression compression)))
    (when on-connect
      (funcall on-connect connection))
    (accept-response connection)))

(defun make-server (&key (backend nil) host port path ssl-cert ssl-key
                      on-connect (transport :auto) compression)
  (ws-protocol:make-ws-server (%backend backend)
                              :host host :port port :path path
                              :ssl-cert ssl-cert :ssl-key ssl-key
                              :on-connect on-connect
                              :transport transport
                              :compression compression))
