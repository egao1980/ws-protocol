(in-package #:ws)

;;; Thin browser-shaped helpers (API.md facade layer).

(defun %backend (backend)
  (or backend
      *ws-backend*
      (error 'ws-error :message "*ws-backend* is not bound")))

(defun %facade-client (backend client clientp keys)
  "The client a facade call uses: CLIENT when given; else, with *WS-CLIENT*
   bound, that client or (when the call named client KEYS) a copy with KEYS
   on top, so the bound client is not changed; else a new client from KEYS."
  (let ((client-keys (loop for (k v) on keys by #'cddr
                           unless (member k '(:backend :client))
                             collect k and collect v)))
    (cond
      (clientp client)
      ((null *ws-client*) (apply #'make-ws-client backend client-keys))
      ((null client-keys) *ws-client*)
      (t (apply #'copy-ws-client *ws-client* client-keys)))))

(defun connect (url &rest keys
                &key (backend nil) (client nil clientp)
                  headers protocols auth proxy (verify t) ca-path
                  transport compression max-message-octets close-timeout)
  "Blocking WebSocket connect → WS-CONNECTION.

   TRANSPORT — :auto | :http/1.1 (RFC 6455 Upgrade) | :http/2 (RFC 8441).
   COMPRESSION — NIL | :deflate (RFC 7692 permessage-deflate).
   MAX-MESSAGE-OCTETS, CLOSE-TIMEOUT — see MAKE-WS-CLIENT (0.8.0).
   With *WS-CLIENT* bound, the keys given here go over its settings in a
   copy (0.8.0); the bound client is not changed."
  (declare (ignore headers protocols auth proxy verify ca-path compression
                   max-message-octets close-timeout))
  (let* ((backend (%backend backend))
         (client (%facade-client backend client clientp keys)))
    (ws-protocol:connect backend client url :transport transport)))

(defun connect-async (url &rest keys
                      &key (backend nil) (client nil clientp)
                        headers protocols auth proxy (verify t) ca-path
                        transport compression max-message-octets close-timeout)
  "Async connect → Blackbird promise of WS-CONNECTION. Keys as CONNECT.
   Do not call blocking CONNECT on an event-protocol loop thread."
  (declare (ignore headers protocols auth proxy verify ca-path compression
                   max-message-octets close-timeout))
  (let* ((backend (%backend backend))
         (client (%facade-client backend client clientp keys)))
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

(defun accept (env &key (backend nil) compression protocols)
  "Accept a WebSocket from Clack ENV → WS-CONNECTION (:connecting).
   Register handlers with ON, then return (ACCEPT-RESPONSE connection)
   from the Clack app. UPGRADE does both.
   PROTOCOLS (0.9.0) — the subprotocols this server speaks, in its order of
   preference; CONNECTION-PROTOCOL of the result is the selected one."
  (check-ws-handshake-fields nil protocols)
  (ws-protocol:accept (%backend backend) env
                      :compression compression :protocols protocols))

(defun upgrade (env &key (backend nil) compression protocols on-connect)
  "Accept a WebSocket from Clack ENV inside your own Clack app and return
   the Clack response that starts it.

   ON-CONNECT — function of the WS-CONNECTION, called before the response
   is returned: register ON handlers there.
   COMPRESSION — NIL | :deflate (RFC 7692 permessage-deflate).
   PROTOCOLS (0.9.0) — the subprotocols this server speaks, in its order of
   preference. The first one the client offered is selected, named in the
   answer and is CONNECTION-PROTOCOL of the connection; none in common:
   the answer names none.

   (lambda (env)
     (if (string= (getf env :path-info) \"/ws\")
         (ws:upgrade env :on-connect #'session)
         (static env)))"
  (let ((connection (accept env :backend backend :compression compression
                                :protocols protocols)))
    (when on-connect
      (funcall on-connect connection))
    (accept-response connection)))

(defun make-server (&key (backend nil) host port path ssl-cert ssl-key
                      on-connect (transport :auto) compression protocols)
  "A stopped WS-SERVER of BACKEND. PROTOCOLS (0.9.0) as for UPGRADE."
  (check-ws-handshake-fields nil protocols)
  (ws-protocol:make-ws-server (%backend backend)
                              :host host :port port :path path
                              :ssl-cert ssl-cert :ssl-key ssl-key
                              :on-connect on-connect
                              :transport transport
                              :compression compression
                              :protocols protocols))
