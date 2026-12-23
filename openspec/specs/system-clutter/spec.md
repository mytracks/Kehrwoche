# system-clutter Specification

## Purpose

Finds caches, logs, temporary files and Trash contents that accumulate outside of single projects.

## Requirements

### Requirement: Package manager caches
The app SHALL list the download caches of common package managers individually and rate them safe, because they are downloaded again when needed.

#### Scenario: Swift Package Manager
- **WHEN** the cache of the Swift Package Manager exists
- **THEN** it is listed with the name of the tool and rated safe

#### Scenario: Cache that may hold local work
- **WHEN** a cache can contain packages or models that the user installed locally, such as the local Maven repository
- **THEN** it needs a review

### Requirement: App caches
The app SHALL list large caches of apps in the user's library for review and MUST leave out the caches of macOS itself.

#### Scenario: Cache of the system
- **WHEN** a cache belongs to a component of macOS
- **THEN** it is not listed

### Requirement: Logs and temporary files
The app SHALL list logs and temporary files of the user that have not been changed for the configured number of days and rate them safe.

#### Scenario: Files of another user
- **WHEN** a temporary folder belongs to another user or the system
- **THEN** it is not listed

### Requirement: Trash
The app SHALL list the contents of the user's Trash as one finding per volume for review, if access is granted.

#### Scenario: Emptying the Trash
- **WHEN** the user selects the Trash
- **THEN** its contents are deleted permanently, regardless of the chosen way of removal
- **AND** the confirmation says so
