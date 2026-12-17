(in-package #:ws-protocol)

;;; Handshake Authorization — same shapes as http-protocol :auth.

;;; Handshake fields (0.8.0, ws-protocol#31): a CR, LF or NUL in a value would
;;; split an HTTP/1.1 Upgrade request. Reports never carry the value.

(defun %token-char-p (c)
  "RFC 9110 tchar."
  (or (char<= #\a c #\z) (char<= #\A c #\Z) (char<= #\0 c #\9)
      (find c "!#$%&'*+-.^_`|~")))

(defun %token-p (string)
  (and (stringp string)
       (plusp (length string))
       (every #'%token-char-p string)))

(defun %field-value-ok-p (string)
  (notany (lambda (c) (member c '(#\return #\newline #\nul))) string))

(defun %field-text (value)
  (if (stringp value) value (princ-to-string value)))

(defun check-ws-handshake-fields (headers protocols)
  "Signal WS-PROTOCOL-ERROR when a HEADERS (alist) name is not an RFC 9110
   token or its value holds CR, LF or NUL, or when a PROTOCOLS entry is not a
   token (a PROTOCOLS string is one header value: no CR, LF or NUL). Names
   may be strings or symbols; NIL values are skipped. Returns NIL. CONNECT
   and MAKE-WS-CLIENT call it; backends that build their own handshake may
   too. The report names the header, never the value."
  (loop for pair in headers
        for name = (if (consp pair) (car pair) pair)
        for value = (if (consp pair) (cdr pair) nil)
        for name-text = (string-downcase (string name))
        do (unless (%token-p name-text)
             (error 'ws-protocol-error
                    :message "Handshake header name is not a token"))
           (when (and value (not (%field-value-ok-p (%field-text value))))
             (error 'ws-protocol-error
                    :message (format nil "Handshake header ~A holds CR, LF or NUL"
                                     name-text))))
  (cond
    ((null protocols))
    ((stringp protocols)
     (unless (%field-value-ok-p protocols)
       (error 'ws-protocol-error
              :message "Sec-WebSocket-Protocol holds CR, LF or NUL")))
    (t
     (dolist (p protocols)
       (unless (%token-p (%field-text p))
         (error 'ws-protocol-error
                :message "Subprotocol is not a token")))))
  nil)

(defun %basic-b64 (user password)
  (encoding-protocol:encode (format nil "~A:~A" user password) :encoding :base64))

(defun authorization-header-value (auth)
  "Return Authorization header value, or NIL.
   AUTH: NIL | string | (:basic user password) | (:bearer token).
   A value that would hold CR, LF or NUL signals WS-PROTOCOL-ERROR (0.8.0)."
  (let ((value
          (cond
            ((null auth) nil)
            ((stringp auth) auth)
            ((not (consp auth))
             (error 'ws-protocol-error
                    :message "Invalid :auth: not a string or list"))
            (t
             (ecase (first auth)
               (:basic
                (let ((user (second auth))
                      (password (third auth)))
                  (unless (and user password)
                    (error 'ws-protocol-error
                           :message ":auth (:basic user password) needs two args"))
                  (format nil "Basic ~A" (%basic-b64 user password))))
               (:bearer
                (let ((token (second auth)))
                  (unless token
                    (error 'ws-protocol-error
                           :message ":auth (:bearer token) needs a token"))
                  (format nil "Bearer ~A" token)))
               (:digest
                (error 'unsupported-operation
                       :operation :auth-digest
                       :message "Digest auth is P2")))))))
    (when (and value (not (%field-value-ok-p value)))
      (error 'ws-protocol-error
             :message "Authorization value holds CR, LF or NUL"))
    value))

(defun inject-auth-headers (headers &key auth)
  "Alist HEADERS with Authorization applied. Existing key wins."
  (if (assoc "authorization" headers :test #'string-equal)
      headers
      (let ((v (authorization-header-value auth)))
        (if v
            (acons "authorization" v headers)
            headers))))

(defun %check-client (client)
  "Handshake fields and limit options of CLIENT; WS-PROTOCOL-ERROR if bad."
  (check-ws-handshake-fields (ws-client-headers client) (ws-client-protocols client))
  (authorization-header-value (ws-client-auth client))
  (let ((octets (ws-client-max-message-octets client))
        (timeout (ws-client-close-timeout client)))
    (unless (or (null octets) (typep octets '(integer 0)))
      (error 'ws-protocol-error
             :message (format nil ":max-message-octets must be a non-negative integer or NIL, not ~S"
                              octets)))
    (unless (or (null timeout) (and (realp timeout) (not (minusp timeout))))
      (error 'ws-protocol-error
             :message (format nil ":close-timeout must be a non-negative real or NIL, not ~S"
                              timeout))))
  client)

(defmethod initialize-instance :after ((client ws-client) &key)
  (%check-client client))
