# clutter-scan Specification

## Purpose

Defines how an analysis runs and which guarantees hold for every finding, regardless of where the finding comes from.

## Requirements

### Requirement: Scanning changes nothing
The analysis MUST NOT create, change or delete user files, and MUST NOT start container engines or simulators.

#### Scenario: Container engine is stopped
- **WHEN** a container engine is installed but not running
- **THEN** the analysis leaves it stopped and reports that its data was not analyzed

### Requirement: Progress and cancellation
The app SHALL show findings while the analysis is running and SHALL let the user cancel it.

#### Scenario: Findings appear early
- **WHEN** one source has been analyzed while others are still running
- **THEN** its findings are already visible

#### Scenario: Cancel
- **WHEN** the user cancels a running analysis
- **THEN** it stops within a few seconds
- **AND** findings with a known size remain usable

### Requirement: Sizes reflect occupied disk space
The app SHALL report the space a finding occupies on disk rather than its logical file size, and SHALL count hard-linked files within a finding once.

#### Scenario: Sparse file
- **WHEN** a finding contains a sparse file with a logical size of 100 GB that occupies 5 GB
- **THEN** 5 GB are reported

### Requirement: Uncertain sizes are marked
The app SHALL mark a size as an upper bound when the space that would be freed cannot be determined exactly, and totals MUST NOT exceed what the source reports as reclaimable.

#### Scenario: Images with shared layers
- **WHEN** several container images share layers
- **THEN** their sizes are shown as "up to"
- **AND** the total for a selection of them does not exceed the reclaimable space the engine reports

### Requirement: Items in use are blocked
The app SHALL show findings that a running process of the user has open, or that are otherwise in active use, but MUST NOT let the user select them, and SHALL state the reason.

#### Scenario: Open file in a session folder
- **WHEN** a process has a file or its working directory inside a found folder
- **THEN** the finding is shown as in use, with the name of the process, and cannot be selected

#### Scenario: Open files cannot be determined
- **WHEN** the list of open files is not available
- **THEN** no finding is preselected and the app says why

### Requirement: No overlapping findings
The app MUST NOT offer a finding that lies inside another removable finding.

#### Scenario: Build folder in a removable worktree
- **WHEN** a removable worktree contains a build folder
- **THEN** only the worktree is offered

#### Scenario: Build folder in a blocked worktree
- **WHEN** a worktree cannot be removed but contains a build folder that can
- **THEN** the build folder is offered on its own

### Requirement: Small findings are left out
The app SHALL leave out findings below a configurable minimum size.

#### Scenario: Below the minimum
- **WHEN** the minimum size is 10 MB and a cache occupies 2 MB
- **THEN** the cache is not listed

### Requirement: Failing sources do not stop the analysis
The app SHALL complete the analysis when single sources are missing, unreadable or fail, and SHALL report sources that could not be analyzed.

#### Scenario: Tool is not installed
- **WHEN** no container engine is installed
- **THEN** the analysis completes without container findings and without an error

#### Scenario: Tool fails
- **WHEN** an installed tool returns an error or does not answer in time
- **THEN** the analysis completes and names the source that could not be analyzed
