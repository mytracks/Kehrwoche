# disk-overview Specification

## Purpose

Shows how full the disks of the Mac are and whether the app has the access rights it needs for a complete analysis.

## Requirements

### Requirement: Volumes are listed with their capacity
The app SHALL list the mounted local volumes that a user can see in the Finder, each with its name, total capacity and available space.

#### Scenario: Internal and external volumes
- **WHEN** an internal volume and an external volume are mounted
- **THEN** both are listed with their capacity and available space

#### Scenario: Network volume
- **WHEN** a network share is mounted
- **THEN** it is not listed

### Requirement: Volumes that share space are shown as one disk
The app SHALL group volumes of the same APFS container, because they share their free space, and SHALL show capacity and available space once per group.

#### Scenario: Two volumes in one container
- **WHEN** two volumes belong to the same APFS container
- **THEN** they appear as one entry that names both volumes
- **AND** the available space is not counted twice

### Requirement: Missing Full Disk Access is explained
The app SHALL detect whether it has Full Disk Access and, if not, explain what cannot be analyzed and offer to open the matching page of System Settings.

#### Scenario: Access is missing
- **WHEN** the app has no Full Disk Access
- **THEN** the overview says that the Trash cannot be analyzed and offers a button that opens System Settings
- **AND** the rest of the analysis works
