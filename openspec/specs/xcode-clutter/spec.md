# xcode-clutter Specification

## Purpose

Finds data that Xcode and the simulators leave behind and tells apart what is regenerated from what cannot be restored.

## Requirements

### Requirement: Derived data per project
The app SHALL list the derived data of each Xcode project separately, with the project it belongs to and the date of its last use, at the location configured in Xcode.

#### Scenario: Project no longer exists
- **WHEN** the project of a derived data folder no longer exists although its volume is mounted
- **THEN** the finding is rated safe with the reason that the project is missing

#### Scenario: Volume is not mounted
- **WHEN** the project lies on a volume that is not mounted
- **THEN** the project is not reported as missing

### Requirement: Shared Xcode caches
The app SHALL list the module, compilation, symbol and SDK caches of Xcode as well as the data of SwiftUI previews and rate them safe.

#### Scenario: Compilation cache
- **WHEN** the derived data location holds a compilation cache
- **THEN** it is listed as a shared cache rated safe

### Requirement: Device support files
The app SHALL list device support files per device and system version, and SHALL rate versions safe that are superseded by a newer version for the same device.

#### Scenario: Older version for the same device
- **WHEN** support files for the versions 26.1 and 27.2 exist for the same device model
- **THEN** 26.1 is rated safe as superseded and 27.2 needs a review

### Requirement: Archives are never suggested by default
The app SHALL list Xcode archives with the rating caution, because their debug symbols cannot be restored.

#### Scenario: Old archive
- **WHEN** an archive is two years old
- **THEN** it is listed, rated caution and not preselected

### Requirement: Simulators
The app SHALL list simulators individually with name, system version and last use. Simulators whose runtime is missing SHALL be rated safe, all others need a review.

#### Scenario: Runtime is missing
- **WHEN** a simulator is unavailable because its runtime was removed
- **THEN** it is rated safe

#### Scenario: Simulator is running
- **WHEN** a simulator is booted
- **THEN** it is shown as in use and cannot be selected

### Requirement: Simulator runtimes
The app SHALL list the simulator runtimes that Xcode allows to delete, with version, size and last use, for review.

#### Scenario: Runtime used by a running simulator
- **WHEN** a booted simulator uses a runtime
- **THEN** the runtime cannot be selected

### Requirement: Test and preview simulators
The app SHALL list the simulator sets that Xcode creates for parallel tests and playgrounds and rate them safe.

#### Scenario: Leftover test clones
- **WHEN** the set for parallel tests contains simulators
- **THEN** the set is listed as one finding rated safe

### Requirement: Data on connected devices is not touched
The app MUST NOT analyze, measure or remove anything in the folder where macOS makes the app data of paired iPhones and iPads available, because changes there affect the device itself.

#### Scenario: Paired iPhone
- **WHEN** the file system of a paired iPhone is mounted below `~/Library/Developer/CoreDevice`
- **THEN** nothing below this folder is listed
- **AND** a removal of anything below this folder is refused
