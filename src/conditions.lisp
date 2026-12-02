(in-package #:ws-protocol)

(define-condition ws-error (error)
  ((message :initarg :message :reader ws-error-message :initform nil)
   ;; 0.5.0 (ws-protocol#26): the backend condition this error translates.
   (cause :initarg :cause :reader ws-error-cause :initform nil))
  (:documentation "Root of every ws-protocol condition. MESSAGE is a short
text; CAUSE (0.5.0) is the original condition a backend translated (an
io-socket timeout, a usocket or cl+ssl error), or NIL. Backends signal the
protocol classes with :CAUSE instead of defining a subclass to carry it.")
  (:report (lambda (c s)
             (format s "~@[~A~]" (ws-error-message c)))))

(defmethod print-object :around ((condition ws-error) stream)
  "Append \" (cause: <cause>)\" to every WS-ERROR report when CAUSE is set and
the report does not already show it."
  (let ((cause (ws-error-cause condition)))
    (if (or *print-escape* (null cause))
        (call-next-method)
        (let ((report (with-output-to-string (s) (call-next-method condition s)))
              (cause-text (ignore-errors (princ-to-string cause))))
          (write-string report stream)
          (when (and cause-text
                     (plusp (length cause-text))
                     (not (search cause-text report)))
            (format stream "~:[ ~;~](cause: ~a)" (zerop (length report)) cause-text))
          condition))))

(define-condition ws-protocol-error (ws-error) ())

(define-condition ws-handshake-error (ws-error) ())

(define-condition ws-connection-error (ws-error) ())

(define-condition ws-timeout-error (ws-error) ())

(define-condition unsupported-operation (ws-protocol-error)
  ((operation :initarg :operation :reader unsupported-operation-operation :initform nil))
  (:report (lambda (c s)
             (format s "Unsupported WebSocket operation~@[ ~S~]~@[ — ~A~]"
                     (unsupported-operation-operation c)
                     (ws-error-message c)))))

(define-condition ws-transport-not-available (unsupported-operation)
  ((requested :initarg :requested :reader ws-transport-not-available-requested
              :initform :http/2)
   (negotiated :initarg :negotiated :reader ws-transport-not-available-negotiated
               :initform nil))
  (:default-initargs :operation 'ws-transport)
  (:report (lambda (c s)
             (format s "WS transport ~S not available~@[ (negotiated ~S)~]~@[ — ~A~]"
                     (ws-transport-not-available-requested c)
                     (ws-transport-not-available-negotiated c)
                     (ws-error-message c)))))

(define-condition ws-compression-not-available (unsupported-operation)
  ((requested :initarg :requested :reader ws-compression-not-available-requested
              :initform :deflate)
   (negotiated :initarg :negotiated :reader ws-compression-not-available-negotiated
               :initform nil))
  (:default-initargs :operation 'ws-compression)
  (:report (lambda (c s)
             (format s "WS compression ~S not available~@[ (negotiated ~S)~]~@[ — ~A~]"
                     (ws-compression-not-available-requested c)
                     (ws-compression-not-available-negotiated c)
                     (ws-error-message c)))))
