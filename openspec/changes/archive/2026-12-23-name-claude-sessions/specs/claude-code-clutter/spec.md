# Spec Delta

## MODIFIED Requirements

### Requirement: Temporary session files
The app SHALL list the temporary folders of Claude Code sessions individually, with the name of the session if it is known, and rate them safe once they have not been changed for the configured number of days.

#### Scenario: Finished session
- **WHEN** a session folder has not been changed for longer than the configured period and no process uses it
- **THEN** it is rated safe and preselected

#### Scenario: Recent session
- **WHEN** a session folder was changed today
- **THEN** it is not preselected

#### Scenario: Session with a name
- **WHEN** a session folder belongs to a session that Claude Code lists under a name
- **THEN** the finding shows this name, and the folder remains visible

#### Scenario: Session without a known name
- **WHEN** no session list names the session of a folder
- **THEN** the finding shows the name of the folder

### Requirement: Conversations are not touched
The app MUST NOT offer conversation histories, settings, memories or credentials of Claude Code, and MUST NOT read conversation histories.

#### Scenario: History folder
- **WHEN** the folder with conversation histories occupies several gigabytes
- **THEN** it is not listed
