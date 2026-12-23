## Context

Claude Code stores temporary files in `/private/tmp/claude-<user>/s/<number>` and, in older versions, in `/private/tmp/claude-<user>/<project>/<session ID>`. The number is not stored anywhere. It equals the first 8 bytes of the SHA-256 of the session ID, read as a big-endian integer, modulo 10^12. This was found by comparison and confirmed for all 8 session folders with contents on a real Mac; it is not documented.

Session names are in two places:

- `~/Library/Application Support/Claude/claude-code-sessions/*/*/local_*.json`: all sessions of the desktop app with `title`, `cliSessionId` and `priorCliSessionIds`
- `~/.claude/sessions/*.json`: running sessions, also those of the command line tool, with `name` and `sessionId`

## Decisions

- **Compute the number for every known session and look the folder up.** The number cannot be reversed.
- **No name from transcripts in `~/.claude/projects`.** They hold conversations. A missing name is better than reading them. Ended sessions of the command line tool therefore keep their number.
- **Read single fields tolerantly.** The files are internal to Claude Code. If their format or the calculation changes, the folder name is shown as before; nothing else depends on the name.
- **The name is for display only.** The identity of a finding and its removal still depend on the path, which stays visible.

## Risks / Trade-offs

- A wrong name could lead to a wrong decision. Two of a few hundred sessions sharing one of 10^12 numbers is practically impossible.
