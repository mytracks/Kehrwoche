# cleanup-execution Specification

## Purpose

Removes what the user selected, and nothing else, and reports honestly what happened.

## Requirements

### Requirement: Confirmation
The app MUST remove nothing before the user confirmed a summary that names all selected findings, their total size and the way of removal.

#### Scenario: Caution findings
- **WHEN** the selection contains findings rated caution
- **THEN** the summary points them out separately with the consequence of the removal

#### Scenario: Cancel
- **WHEN** the user cancels the confirmation
- **THEN** nothing is removed and the selection is kept

### Requirement: Way of removal
The app SHALL let the user choose between deleting permanently and moving to the Trash. Files rated caution SHALL always be moved to the Trash.

#### Scenario: Moving to the Trash
- **WHEN** the user chooses the Trash
- **THEN** the app points out that the space is freed only when the Trash is emptied
- **AND** names findings that can only be deleted permanently, such as simulators and container data

#### Scenario: Archive with permanent deletion
- **WHEN** the user deletes permanently and the selection contains an Xcode archive
- **THEN** the archive is moved to the Trash

### Requirement: Checks right before removal
The app MUST check every file or folder again right before its removal and skip it if it was replaced since the analysis, is a symbolic link, is a mount point, belongs to another user, or lies outside the area the finding was found in.

#### Scenario: Folder was replaced
- **WHEN** a found folder was replaced by another folder of the same name after the analysis
- **THEN** it is skipped and the result says so

#### Scenario: In use since the analysis
- **WHEN** a process opened a file in a found folder after the analysis
- **THEN** the folder is skipped and the result says so

### Requirement: Protected locations
The app MUST NOT remove the home folder, its standard folders, configured project folders, the root of a volume or any folder that contains one of them.

#### Scenario: Faulty finding
- **WHEN** a finding points to the user's Documents folder
- **THEN** the removal is refused

### Requirement: Use of the responsible tool
The app SHALL remove simulators, runtimes, worktrees and container data through the tool that manages them and MUST NOT override a refusal of the tool.

#### Scenario: Worktree changed in the meantime
- **WHEN** a file was added to a worktree after the analysis
- **THEN** the worktree is kept and the result names the uncommitted changes as the reason

### Requirement: Result
The app SHALL report for each finding whether it was removed, skipped or failed, with the reason, and SHALL show the change of the available space.

#### Scenario: Partial failure
- **WHEN** one of ten findings cannot be removed
- **THEN** the other nine are removed and the result names the failed one with its reason

### Requirement: Stopping a removal
The app SHALL let the user stop a running removal between two findings.

#### Scenario: Stop
- **WHEN** the user stops the removal
- **THEN** the current finding is completed, the remaining ones are kept and reported as not processed

### Requirement: History
The app SHALL keep a local log of all removals with time, location, size and result.

#### Scenario: Looking up a removal
- **WHEN** a removal has finished
- **THEN** the log contains one entry per finding and can be opened from the app
