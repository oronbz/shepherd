# Watch every running multiplexer, trusting Rex's self-reported status

Shepherd watches Herdr and Rex at the same time: whichever multiplexers are running feed one reaction, with no setup and a single menu toggle that pauses both. This supersedes ADR-0002's scope that sessions outside Herdr are out of scope. Herdr keeps its pane classifications; in Rex there is no detection, so Shepherd trusts the status that agents such as Claude Code report about themselves, and watches every workspace on the local Rex server because Rex has no default one.

## Consequences

- An agent that does not report its status to Rex is invisible there.
- Only an agent's main status record is a session; subagent records are ignored.
- A conversation running in Herdr inside a Rex pane may count twice; this is accepted rather than matched across multiplexers.
- Rex has no plugin startup hook, so Rex-only users start Shepherd themselves or opt in to opening him at login.
