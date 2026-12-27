(defsystem "ws-protocol"
  :version "0.10.0"
  :description "CLOS WebSocket protocol for cl-stack (client + H1/H2 accept + deflate)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("blackbird" "encoding-protocol" "bordeaux-threads" "quri" "uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "conditions")
               (:file "types")
               (:file "auth")
               (:file "features")
               (:file "transport")
               (:file "compression")
               (:file "protocol")
               (:file "facade"))
  :in-order-to ((test-op (test-op "ws-protocol/tests"))))

(defsystem "ws-protocol/tests"
  :depends-on ("ws-protocol" (:version "rove" "0.15.1") (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "protocol-test")
               (:file "transport-test")
               (:file "release-050-test")
               (:file "release-060-test")
               (:file "release-070-test")
               (:file "release-080-test")
               (:file "release-090-test")
               (:file "release-0100-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))
