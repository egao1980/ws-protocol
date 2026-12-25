(in-package #:ws-protocol)

(defclass ws-backend ()
  ((name :initarg :name :reader backend-name :initform "unknown")))

(defun ws-backend-p (x) (typep x 'ws-backend))

(defclass ws-client ()
  ((backend :initarg :backend :reader ws-client-backend)
   (headers :initarg :headers :accessor ws-client-headers :initform nil
            :documentation "Alist of extra handshake headers.")
   (protocols :initarg :protocols :accessor ws-client-protocols :initform nil
              :documentation "Sec-WebSocket-Protocol list (strings).")
   (transport :initarg :transport :accessor ws-client-transport :initform :auto
              :documentation
              "WS transport preference: :auto | :http/1.1 (RFC 6455 Upgrade) |
               :http/2 (RFC 8441 Extended CONNECT).")
   (auth :initarg :auth :accessor ws-client-auth :initform nil
         :documentation "(:basic u p) | (:bearer tok) | Authorization string.")
   (proxy :initarg :proxy :accessor ws-client-proxy :initform nil)
   (verify :initarg :verify :accessor ws-client-verify :initform t
           :documentation "TLS verify for wss:// (passed to backend).")
   (ca-path :initarg :ca-path :accessor ws-client-ca-path :initform nil
            :documentation "Optional CA file/dir for wss:// verify (cl+ssl).")
   (compression :initarg :compression :accessor ws-client-compression :initform nil
                :documentation
                "NIL | :deflate (RFC 7692 permessage-deflate).")
   (max-message-octets :initarg :max-message-octets
                       :accessor ws-client-max-message-octets :initform nil
                       :documentation
                       "0.8.0: largest incoming message (all fragments, after
                        inflating) the backend accepts, in octets; past it
                        the backend closes with 1009. NIL: the backend's
                        default.")
   (close-timeout :initarg :close-timeout
                  :accessor ws-client-close-timeout :initform nil
                  :documentation
                  "0.8.0: seconds the backend waits for the peer's Close
                   frame before it drops the connection. NIL: the backend's
                   default."))
  (:documentation "Client settings for CONNECT. Backends read the accessors.
   Handshake headers, subprotocols and auth are checked when the client is
   made and again in CONNECT (CHECK-WS-HANDSHAKE-FIELDS)."))

(defun ws-client-p (x) (typep x 'ws-client))

(defun make-ws-client (backend &rest keys &key &allow-other-keys)
  "A WS-CLIENT for BACKEND. KEYS are the initargs: :headers :protocols
   :transport :auth :proxy :verify :ca-path :compression, and since 0.8.0
   :max-message-octets (non-negative integer or NIL) and :close-timeout
   (non-negative real or NIL). A bad field or option signals
   WS-PROTOCOL-ERROR."
  (apply #'make-instance 'ws-client :backend backend keys))

(defun copy-ws-client (client &rest overrides &key &allow-other-keys)
  "0.8.0: a new client of CLIENT's class with CLIENT's settings and OVERRIDES
   (MAKE-WS-CLIENT initargs) on top. CLIENT is not changed. Slots a subclass
   adds start from their initforms."
  (apply #'make-instance (class-of client)
         (append overrides
                 (list :backend (ws-client-backend client)
                       :headers (ws-client-headers client)
                       :protocols (ws-client-protocols client)
                       :transport (ws-client-transport client)
                       :auth (ws-client-auth client)
                       :proxy (ws-client-proxy client)
                       :verify (ws-client-verify client)
                       :ca-path (ws-client-ca-path client)
                       :compression (ws-client-compression client)
                       :max-message-octets (ws-client-max-message-octets client)
                       :close-timeout (ws-client-close-timeout client)))))

(defclass ws-connection ()
  ((url :initarg :url :reader connection-url)
   (ready-state :initarg :ready-state :accessor %connection-ready-state
                :initform :connecting)
   (protocol :initarg :protocol :accessor connection-protocol :initform nil
             :documentation "0.9.0: the subprotocol the handshake selected, a
                             string, or NIL when it selected none. Backends
                             set it on both sides.")))

(defun ws-connection-p (x) (typep x 'ws-connection))

(defgeneric ready-state (connection)
  (:documentation "Keyword: :connecting :open :closing :closed.")
  (:method ((connection ws-connection))
    (%connection-ready-state connection)))

(defgeneric (setf ready-state) (state connection)
  (:documentation "0.8.0: set CONNECTION's ready state to STATE, one of
   :connecting :open :closing :closed; anything else signals
   WS-PROTOCOL-ERROR. For backends. (SETF %CONNECTION-READY-STATE), the 0.7
   name, still works and will be removed.")
  (:method (state (connection ws-connection))
    (unless (member state '(:connecting :open :closing :closed))
      (error 'ws-protocol-error
             :message (format nil "Unknown ready state ~S" state)))
    (setf (%connection-ready-state connection) state)))

(defclass ws-message ()
  ((type :initarg :type :reader message-type :initform :text
         :documentation ":text or :binary")
   (data :initarg :data :reader message-data)))

(defun ws-message-p (x) (typep x 'ws-message))

(defun make-ws-message (data &key (type :text))
  (make-instance 'ws-message :data data :type type))

(defvar *ws-backend* nil
  "Current WS-BACKEND for facade one-shots.")

(defvar *ws-client* nil
  "Optional default WS-CLIENT for facade one-shots.")

(defmacro with-ws-backend ((backend) &body body)
  `(let ((*ws-backend* ,backend))
     ,@body))

(defmacro with-ws-client ((client) &body body)
  `(let ((*ws-client* ,client))
     ,@body))

(defclass ws-server ()
  ((host :initarg :host :reader ws-server-host :initform "127.0.0.1")
   (port :initarg :port :reader ws-server-port)
   (path :initarg :path :reader ws-server-path :initform "/echo")
   (running :initform nil :accessor ws-server-running-p)
   (on-connect :initarg :on-connect :accessor ws-server-on-connect :initform nil)
   (compression :initarg :compression :accessor ws-server-compression :initform nil
                :documentation "NIL | :deflate (RFC 7692 permessage-deflate).")
   (protocols :initarg :protocols :reader ws-server-protocols :initform nil
              :documentation "0.9.0: the subprotocols the server speaks, in its
                              order of preference.")
   (impl :initform nil :accessor ws-server-impl))
  (:documentation
   "WebSocket listener. H1 Upgrade or H2 Extended CONNECT.
    Backends stash the handler in IMPL."))
