(in-package #:ws-protocol/tests)

;;; 0.6.0: ws-protocol#25 (ACCEPT-RESPONSE / WS:UPGRADE for a websocket
;;; mounted in your own Clack app). Mock backend; the round trip over a real
;;; server lives in ws-backend-websocket-driver.

(defclass accepting-backend (mock-backend) ()
  (:default-initargs :name "accepting"))

(defclass accepted-connection (mock-connection)
  ((env :initarg :env :reader accepted-env)
   (compression :initarg :compression :reader accepted-compression)))

(defmethod ws-protocol:accept ((backend accepting-backend) env &key compression)
  (make-instance 'accepted-connection :backend backend :env env
                                      :compression compression
                                      :url (getf env :path-info)
                                      :ready-state :connecting))

(defmethod ws-protocol:accept-response ((connection accepted-connection))
  (lambda (responder)
    (declare (ignore responder))
    (setf (%connection-ready-state connection) :open)))

(deftest accept-response-default-unimplemented
  (let ((conn (make-instance 'ws-connection :url "/ws")))
    (ok (signals (accept-response conn) 'unsupported-operation))
    (ok (handler-case (progn (accept-response conn) nil)
          (unsupported-operation (e)
            (eq 'accept-response (unsupported-operation-operation e)))))))

(deftest upgrade-default-backend-unimplemented
  (let ((*ws-backend* (make-instance 'mock-backend)))
    (ok (signals (ws:upgrade '(:path-info "/ws")) 'unsupported-operation))))

(deftest upgrade-accepts-calls-on-connect-returns-response
  (let* ((*ws-backend* (make-instance 'accepting-backend))
         (env (list :path-info "/ws"))
         (seen nil)
         (response (ws:upgrade env :compression :deflate
                                   :on-connect (lambda (conn) (setf seen conn)))))
    (ok (typep seen 'accepted-connection) "ON-CONNECT got the accepted connection")
    (ok (eq env (accepted-env seen)))
    (ok (eq :deflate (accepted-compression seen)) "COMPRESSION reaches ACCEPT")
    (ok (eq :connecting (ready-state seen)) "not open before the response runs")
    (ok (functionp response) "the backend's Clack response")
    (funcall response (lambda (&rest args) (declare (ignore args))))
    (ok (eq :open (ready-state seen)))))

(deftest upgrade-explicit-backend
  (let* ((*ws-backend* nil)
         (seen nil))
    (ok (functionp (ws:upgrade '(:path-info "/ws")
                               :backend (make-instance 'accepting-backend)
                               :on-connect (lambda (conn) (setf seen conn)))))
    (ok (typep seen 'accepted-connection))))
