# cleanup-suggestions Specification

## Purpose

Turns findings into understandable suggestions, so that the user can decide quickly and without risk what to remove.

## Requirements

### Requirement: Risk rating
The app SHALL rate every finding as safe (regenerated automatically or without use), review (can be restored with effort, or may still be wanted) or caution (may hold data that cannot be restored).

#### Scenario: Rating is visible
- **WHEN** a finding is shown
- **THEN** its rating is recognizable by text or symbol, not by color alone

### Requirement: Reasons
The app SHALL state for every finding why it is suggested and what its removal means.

#### Scenario: Derived data of an old project
- **WHEN** derived data has not been used for 40 days
- **THEN** the app says when it was last used and that Xcode creates it again

### Requirement: Preselection
The app SHALL preselect exactly those findings that are rated safe, are not in use and have not been used for the configured number of days.

#### Scenario: Recently used
- **WHEN** a safe finding was used yesterday and the period is 14 days
- **THEN** it is listed but not preselected

#### Scenario: Review and caution
- **WHEN** a finding is rated review or caution
- **THEN** it is not preselected, regardless of its age

### Requirement: Selection
The app SHALL let the user select findings individually or by group, show the total size of the selection at any time, and SHALL offer to restore the suggested selection.

#### Scenario: Selecting a group
- **WHEN** the user selects a whole group
- **THEN** all findings of the group that are not blocked are selected

### Requirement: Inspecting a finding
The app SHALL show the location of a finding and offer to reveal it in the Finder, if it is a file or folder.

#### Scenario: Reveal
- **WHEN** the user chooses to reveal a build folder
- **THEN** the Finder shows the folder

### Requirement: Exclusions
The app SHALL let the user exclude a finding permanently and undo this in the settings.

#### Scenario: Excluded folder
- **WHEN** the user excluded a folder
- **THEN** neither the folder nor anything inside it is listed in later analyses
