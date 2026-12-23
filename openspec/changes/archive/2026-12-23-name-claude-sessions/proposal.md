## Why

Session folders of Claude Code carry only a number, such as `841195249853`. The largest finding on a Mac can be such a folder, and nobody can tell which session it belongs to and whether it is still needed.

## What Changes

- Findings for temporary session files carry the name of the session, as shown in Claude Code.
- Without a known name the folder name is shown as before.
- Names come from the session lists of Claude Code. Conversations are still never read.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `claude-code-clutter`: session folders are listed with the name of their session; conversations are not read either.

## Impact

- `ClaudeCodeDetector` and a new helper in `KehrwocheKit`, the test fixture. No change to the removal.
