# Shepherd

Shepherd is a desktop companion that makes coding-agent activity visible through a small, expressive character.

## Language

**Shepherd**:
The companion that lives above desktop windows and responds playfully to interaction. He has no feeding, care, or progression requirements.
_Avoid_: Pet game

**Avatar**:
The hand-drawn character Shepherd appears as, chosen from his menu; every avatar performs the same six reactions.
_Avoid_: Skin, character pack

**Working**:
A coding agent is handling a user's request.
_Avoid_: Thinking (which suggests only internal reasoning)

**Finished**:
A coding agent has finished responding; this does not establish that the user's task succeeded.
_Avoid_: Success

**Needs you**:
A coding agent is waiting for a user decision or answer.
_Avoid_: Error

**Session**:
A distinct coding-agent conversation whose activity contributes to Shepherd's displayed state.
_Avoid_: Terminal (multiple conversations can use the same terminal application)

**Multiplexer**:
A terminal multiplexer that hosts sessions and reports their agents' states to Shepherd, such as Herdr or Rex. Shepherd can watch several multiplexers at once.
_Avoid_: Backend, terminal

**Workspace**:
A multiplexer's own grouping of panes, which Herdr and Rex each call a "session".
_Avoid_: Session (reserved for an agent conversation)

**Ready**:
A session's agent has stopped responding and waits for input; its multiplexer reports it as idle, done, or errored. Becoming ready after working is what makes a response finished.
_Avoid_: Done (Herdr's word for an unseen ready state)

**Uncertain**:
An agent is present but its multiplexer cannot classify what it is doing. Uncertain never implies finished.
_Avoid_: Unknown (Herdr's wire value)
