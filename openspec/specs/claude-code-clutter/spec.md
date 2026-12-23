# claude-code-clutter Specification

## Purpose

Finds what sessions of Claude Code leave behind, without endangering running sessions or unfinished work.

## Requirements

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

### Requirement: Worktrees without unfinished work
The app SHALL offer Git worktrees that Claude Code created in a project only if they have no uncommitted or untracked files and their commit is contained in a branch or tag. They need a review.

#### Scenario: Clean worktree on a branch
- **WHEN** a worktree is clean and has a branch checked out
- **THEN** it is offered for review
- **AND** the app says that the branch is kept

#### Scenario: Uncommitted changes
- **WHEN** a worktree has uncommitted changes or untracked files
- **THEN** it is shown as blocked with this reason

#### Scenario: Commit without a branch
- **WHEN** a worktree has a detached commit that no branch or tag contains
- **THEN** it is shown as blocked with this reason

#### Scenario: Locked worktree
- **WHEN** a worktree is locked in Git
- **THEN** it is shown as blocked with this reason

### Requirement: Old versions
The app SHALL list installed versions of Claude Code that are older than the newest version at the same location and rate them safe.

#### Scenario: Three versions
- **WHEN** three versions are installed at one location
- **THEN** the two older ones are listed and the newest is not

### Requirement: Conversations are not touched
The app MUST NOT offer conversation histories, settings, memories or credentials of Claude Code, and MUST NOT read conversation histories.

#### Scenario: History folder
- **WHEN** the folder with conversation histories occupies several gigabytes
- **THEN** it is not listed
