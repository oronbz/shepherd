# Rex integration

Shepherd reads agent activity from the local Rex server's control API and
combines it with Herdr's into one character (see
[ADR 0003](adr/0003-watch-every-running-multiplexer.md)). Rex is the only
state authority for its panes: Shepherd never parses terminal screens, never
sends input to a block and never asks Rex to focus anything while watching.

Verified against the Rex.app server `rex_version` 1.0.2-preview.1, API
revision 37, on 2026-12-08.

## Pieces

- `Shepherd/Rex/RexTransport.swift`: a minimal WebSocket client over a plain
  BSD Unix socket, for the same reason as Herdr's (see Limitations in
  [Herdr integration](herdr-integration.md)). It answers server pings,
  queues messages sent before the upgrade completes and hands whole text
  messages to the connection on the main queue.
- `Shepherd/Rex/WebSocketFraming.swift`: the opening handshake and RFC 6455
  framing, kept pure so it is tested byte for byte.
- `Shepherd/Rex/RexProtocol.swift`: message envelopes, requests and the state
  mapping.
- `Shepherd/Rex/RexConnection.swift`: the `MultiplexerSource` for Rex. It
  attaches, builds the baseline, applies events and reports activity tagged
  `rex`.

There is no plugin and no connection context: the socket is always
`~/Library/Application Support/rex/server.sock`, the macOS app server's
default. The menu's Connect/Disconnect covers Rex together with Herdr.

## Translation

Only a terminal block's root program status record is a session. Child
records, which Claude Code uses for subagents, are ignored whether they start,
change or finish.

| Rex root record `state` | Session status | Shepherd |
| --- | --- | --- |
| `working` | working | concentration |
| `blocked` (any `kind`: permission, question, auth) | needs you | wave, then held questioning pose |
| `idle`, `done`, `error` | ready | idle breathing when nothing else is happening |
| anything else | uncertain | resting pose, unless another session is working or needs you |

Any app that reports program status counts, not only Claude Code. The agent
name is the record's `effective_app` (else `app`); a different agent taking
over a block is a new occupant and never hops. Removing the root record
(`program_status_removed` with id `""`), closing the block (`block_closed`) or
destroying the workspace (`session_destroyed`) removes the session without
celebrating. A Rex workspace is what Rex calls a session; the session handle
is the block id, with the workspace id and, when known, the window id beside
it for navigation.

## Wire

### Connecting

`GET /api/control` over the Unix socket with `Upgrade: websocket`,
`Sec-WebSocket-Version: 13` and `Sec-WebSocket-Protocol: rex.control.v1`, and
no extensions. Response headers come back in Go's canonical case
(`Sec-Websocket-Accept`), so they are compared case-insensitively. A `101`
without `Sec-Websocket-Protocol: rex.control.v1` is a failure: the server
would close with `1002` once the hello arrives.

- Client frames must be masked. An unmasked frame makes the server drop the
  connection without a close frame.
- Server frames have been single, unmasked and FIN=1, up to the 16-bit length
  form; the decoder still joins continuation frames and reads 64-bit lengths,
  capped at 2 MiB (the welcome advertises 1 MiB).
- The server answers pings but never sends one. Shepherd sends no keepalive:
  quitting Rex, a crash or a server restart closes the Unix socket, which
  arrives as end of file at once.

The first text message is the hello, then the server's welcome:

```json
{"type":"hello","api_revision":37,"client":{"kind":"other","name":"Shepherd","version":"0.1.9"}}
{"type":"welcome","protocol":"rex.control.v1","limits":{"max_message_bytes":1048576},"client":{"id":"client:…","reconnect_token":"…"},"api_revision":37,"api_server_revision":37}
```

The server never rejects a hello revision; it echoes `min(client, server)` as
`api_revision` and its own as `api_server_revision`. A welcome whose
`api_server_revision` is below 37, or missing, counts as Rex not running: he
closes the connection quietly and keeps retrying.

### Envelopes

```json
{"type":"request","id":"shepherd-4","method":"block.method","payload":{…}}
{"type":"response","id":"shepherd-4","seq":0,"payload":{…}}
{"type":"response","id":"shepherd-4","seq":0,"error":{"code":"not_found","message":"block not found: block:…","status":404}}
{"type":"event","seq":14,"payload":{"type":"session_event","payload":{"session_id":"session:…","event":{"type":"block_event","payload":{"block_id":"block:…","creator_name":"com.superlogical.terminal","name":"program_status_changed","payload":{"id":"","record":{…},"reason":"report"}}}}}}
```

Responses are matched by `id`, never by order, and events may arrive before
the response that caused them. `seq` counts events per connection from 1 with
no gaps; a response carries the `seq` of the last event sent before it.
Server-level events (`session_destroyed`, `client_joined`, …) are one layer
shallower than session events. The wire event keeps this outer envelope,
unlike `rex events --json`.

### Baseline

1. `session.attach_all` with `{"event_scope":"all"}`. It returns every
   workspace and starts the event stream. It must come first: every method
   taking a `session_id` answers `409 conflict` before it. The `"session"`
   scope sends no block events, so no program status.
2. `session.list_blocks` once per workspace (there is no cross-workspace
   listing). Only `creator_name == "com.superlogical.terminal"` blocks have
   program status. A detached block has no `window_id`.
3. `block.method` with `{"session_id","block_id","method":"program_status"}`
   per terminal block. Records are sorted root first; the root record has no
   `id` here, while in events its id is `""`. Both mean root.

Events that arrive while the baseline is being read are held. Once every
answer is in, the baseline is reported (it never celebrates), then held events
are applied only if their `seq` is greater than the `seq` of the response that
read their block, or of the attach response for blocks the baseline did not
read. So an attach never replays a completion the baseline already shows, and a
real change that lands during the baseline is not lost. `not_found` or
`session_not_found` for a block or workspace that closed meanwhile simply
leaves it out.

### Live events

- `block_event` `program_status_changed`: `{id, record, reason}`; only id `""`
  matters.
- `block_event` `program_status_removed`: `{ids, reason}` (`clear` or
  `child_exited`); `""` in `ids` removes the session. A `working` or `blocked`
  record is dropped when the process exits or at a new prompt; `done` and
  `error` survive.
- `block_closed` (session event) and `session_destroyed` (server event).
- Everything else the all scope sends (client events, `process_changed`,
  `session_view_changed`, window events) is ignored.

## Losing Rex

When the socket is missing, the upgrade or hello is refused, the server is
older than revision 37, the attach is refused or the connection drops, he
rests at once if Rex was connected, with Herdr's sessions untouched, and tries
again with the same backoff as Herdr: 1 s, doubling up to 30 s, back to 1 s
after a successful baseline. Reopening him or choosing Connect tries at once.
The next baseline is a fresh one, so a reconnect never hops for completions
that happened while he was away. Messages still arriving from the lost
connection are ignored.

## Clicking

Clicking him on a Rex session calls `session.focus_block` for its block on
the watching connection; the click counts as focused when the server accepts
it. He then looks up the local Rex.app with `client.list` (`kinds: ["app"]`,
connected, over the Unix socket) and asks it to show the workspace with
`client.perform session.select`, passing the block's window when the
baseline knew it and the workspace alone otherwise (the server focus already
made the block's window active). Rex.app refuses (`refused`, 403) unless
Remote Control is on in its Settings under General; a refusal, a missing
Rex.app or any other perform error still leaves the click focused. Every
click tries the select again, since no API reports the setting. Finally he
raises Rex.app by bundle id `com.superlogical.rex`, launching it when only the
server runs. When the server focus fails (the block is gone or detached, or
the connection is down), he raises Rex.app anyway, and plays his playful
reaction only if that fails too. A click with no session to go to brings
the Herdr terminal forward when a Herdr client runs in Ghostty or Rex, and
otherwise raises Rex.app when Rex.app or its server is running (found by the
server's bundle id among running processes). The success shape of `client.perform`
(`{"performed_by": …}`) is documented but not yet seen live; he does not read
it.

## Limitations

- The socket path is fixed to the macOS app server's default; `REX_SERVER` and
  other runtime directories are not consulted.
- A server that hangs with its socket still open is not detected, since there
  is no keepalive.
- A block that appears after connecting has no window id until the next
  baseline, so a click selects only its workspace in Rex.app.
