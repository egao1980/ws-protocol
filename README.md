# ws-protocol

MIT WebSocket protocol for [cl-stack](https://github.com/egao1980/cl-stack) (RFC 6455 client + **H1 Upgrade / H2 Extended CONNECT accept**; RFC 8441 transport preference).

Brief: [`docs/capabilities/ws-protocol.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ws-protocol.md) · Tracks `#34` / `#35`.

**0.6.0** — `ws:upgrade` / `accept-response`: finish a `ws:accept` inside your own Clack app (see [Mount in your own Clack app](#mount-in-your-own-clack-app-060)). **0.5.0** — `ws-error` cause slot (see [Error causes](#error-causes-050)). **0.4.2** — `:compression :deflate` (RFC 7692 permessage-deflate negotiation knobs). **0.4.0** — `ws:accept` / `ws:make-server` / `start-ws-server` (H1 Upgrade **or** H2 Extended CONNECT via `:transport :http/2`). `extended-connect-request-p` for Clack env.

## Systems

| ASDF | Role |
|------|------|
| `ws-protocol` | Generics, conditions, transport policy, `ws` facade (promises via Blackbird) |

H1 Upgrade: [`ws-backend-websocket-driver`](https://github.com/egao1980/ws-backend-websocket-driver). H2 Extended CONNECT: [`http-backend-async`](https://github.com/egao1980/http-backend-async). Windows H1: [`http-backend-winhttp`](https://github.com/egao1980/http-backend-winhttp).

```lisp
(asdf:load-system "ws-backend-websocket-driver")
(let ((backend (ws-backend-websocket-driver:make-websocket-driver-backend)))
  (ws:with-connection (conn "ws://127.0.0.1:5000/echo"
                            :backend backend :transport :http/1.1)
    (ws:on conn :message (lambda (msg) (print msg)))
    (ws:send conn "hi")))
```

Local echo demo: `ros -l scripts/demo.lisp` in the backend repo. Recipes: [cl-stack websocket cookbook](https://github.com/egao1980/cl-stack/blob/main/docs/cookbooks/websocket.md).

## Mount in your own Clack app (0.6.0)

`ws:make-server` owns its listener. To serve a websocket next to your HTTP routes on one port, call `ws:upgrade` from your Clack app: it accepts the request env, passes the connection to `:on-connect` (register `ws:on` handlers there), and returns the Clack response that starts it. The backend sets the ready state to `:open` when the connection starts.

```lisp
(asdf:load-system "ws-backend-websocket-driver")
(defvar *ws-backend* (ws-backend-websocket-driver:make-websocket-driver-backend))

(defun app (env)
  (if (string= (getf env :path-info) "/ws")
      (ws:upgrade env
                  :backend *ws-backend*   ; or bind ws:*ws-backend*
                  :on-connect (lambda (conn)
                                (ws:on conn :message
                                       (lambda (msg) (ws:send conn msg)))))
      (static env)))
```

The two steps are also available on their own: `(ws:accept env)` returns the connection, and `(ws:accept-response conn)` (generic `ws-protocol:accept-response`, specialized by backends) returns the Clack response. A connection whose backend lacks it signals `unsupported-operation`.

## Error causes (0.5.0)

Every `ws-error` has a `cause` slot (`:cause` initarg, `ws-error-cause` reader, default NIL): the backend condition it translates (an io-socket timeout, a usocket or cl+ssl error). When set, the report ends in ` (cause: …)` unless it already shows it. Backends signal the protocol classes (`ws-timeout-error`, `ws-connection-error`, `ws-handshake-error`, …) with `:cause` instead of defining subclasses to carry it, so callers read the cause with one reader for every backend.

```lisp
(handler-case (ws:connect "ws://127.0.0.1:1/" :backend backend)
  (ws-protocol:ws-connection-error (e)
    (ws-protocol:ws-error-cause e)))   ; the backend's original condition
```

## Send on a closed connection (0.7.0)

`ws:send` / `ws:ping` on a connection whose `ready-state` is `:closing` or `:closed` (closed by you or by the peer) signal `ws-connection-closed`, a `ws-connection-error`. Nothing is sent. Readers: `ws-connection-closed-connection`, `ws-connection-closed-operation`. Restart `continue` drops the message (the send returns NIL).

Backends call `(ws-protocol:ensure-connection-open conn 'send-text)` first in `send-text`, `send-binary` and `ping`.

```lisp
(handler-case (ws:send conn "hi")
  (ws-protocol:ws-connection-closed () (reconnect)))
```

## 0.8.0

- **Bound client + keys.** With `*ws-client*` bound, keys given to `ws:connect` / `ws:connect-async` (`:auth`, `:verify`, `:headers`, …) go over its settings in a copy (`copy-ws-client`); the bound client is not changed. Before, they were dropped.
- **Handshake fields checked.** A header name that is not a token, a CR, LF or NUL in a header value or in the Authorization value, or a subprotocol that is not a token signal `ws-protocol-error` in `make-ws-client`, in `connect` and in `make-http2-websocket-connect-headers`. The report names the header, never the value. Backends that build their own handshake can call `check-ws-handshake-fields`.
- **Client limits.** `make-ws-client … :max-message-octets N :close-timeout S` (readers `ws-client-max-message-octets`, `ws-client-close-timeout`; also `ws:connect` keys). NIL = the backend's default. Backends read them.
- **Ready state.** Backends set it with `(setf (ws-protocol:ready-state conn) :open)` (checks the keyword). `(setf %connection-ready-state)` still works for one release.

```lisp
(ws:connect "wss://h/chat" :max-message-octets (* 1024 1024) :close-timeout 2)
```

## Subprotocols on the server (0.9.0)

`ws:accept`, `ws:upgrade` and `ws:make-server` take `:protocols`, the subprotocols the server speaks, in its order of preference. The first of them the client offered is selected (`select-ws-protocol`), named in the answer's `Sec-WebSocket-Protocol` and returned by `connection-protocol`, on the server's connection and on the client's. None in common, or no `:protocols`: the answer names none and `connection-protocol` is NIL. A browser that offered subprotocols fails a connection whose answer names none, so a server for a page that calls `new WebSocket(url, ["x"])` has to select.

```lisp
(ws:upgrade env :protocols '("ui-wire.1")
                :on-connect (lambda (conn) (ws:connection-protocol conn))) ; "ui-wire.1" or NIL
```

- `(select-ws-protocol offered supported)`: the server's first that the client offered; `offered` is the header text or a list. Case-sensitive.
- `(env-sec-websocket-protocol env)`: the offer of a Clack env.
- `ws-server-protocols`: the list of a `ws-server`.
- The list is checked as a client's is (`check-ws-handshake-fields`): each name an RFC 9110 token.
- `accept` and `make-ws-server` take other keys (`&allow-other-keys`): a backend method written for 0.8.0 still loads, and selects none.

## 0.9.1

- `extended-connect-protocol` and `extended-connect-request-p` read the env's `:protocol` only. A client header named `protocol` no longer makes a plain `CONNECT` an Extended CONNECT (#38). On HTTP/2 this needs http-server-backend-http2 0.11.0 or later.

## A refused handshake (0.10.0)

`ws-handshake-error` keeps the server's answer: `ws-handshake-error-status` is the HTTP status (an integer) and `ws-handshake-error-answer` the text of the body, both NIL when the server gave none or the backend does not know ([#40](https://github.com/egao1980/ws-protocol/issues/40)). Backends pass `:status` and `:answer` and bound the text. The report shows the status, never the answer: that is whatever the server wrote, so clean it before you show it.

```lisp
(handler-case (ws:connect "ws://127.0.0.1:8080/wire")
  (ws-protocol:ws-handshake-error (e)
    (ws-protocol:ws-handshake-error-status e)))   ; 403
```

## Install / test

CI: canned [`cl-repository`](https://github.com/egao1980/cl-repository) (`test-system.yml` / `setup-client` + `ci`). Deps from `ghcr.io/egao1980/cl-systems`.

```bash
# Local: client on the ASDF registry, then
(asdf:test-system "ws-protocol")
```

Protocol tests use an in-tree mock backend. Driver echo / WSS smoke live in `ws-backend-websocket-driver`.

## Publish

Owning-repo canned [`publish-source.yml`](https://github.com/egao1980/cl-repository/blob/main/.github/workflows/publish-source.yml):

```bash
gh workflow run publish-checkout.yml -R egao1980/ws-protocol
```

H1 driver: `gh workflow run publish-checkout.yml -R egao1980/ws-backend-websocket-driver`

## License

MIT — see [LICENSE](LICENSE).
