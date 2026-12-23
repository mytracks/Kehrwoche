# project-clutter Specification

## Purpose

Finds build products and downloaded dependencies inside project folders, where most of the space of an active developer Mac is lost, without ever touching source code.

## Requirements

### Requirement: Project folders to search
The app SHALL search the project folders the user configured. Without a configuration it SHALL suggest folders derived from the projects known to Xcode and from common names for project folders.

#### Scenario: First start
- **WHEN** the user has not configured folders and Xcode knows projects below `/Volumes/Dev/Projects`
- **THEN** `/Volumes/Dev/Projects` is searched

#### Scenario: Own selection
- **WHEN** the user adds or removes folders in the settings
- **THEN** the next analysis searches exactly these folders

### Requirement: Build products are recognized by evidence
The app SHALL offer a folder only if its name and its surroundings or contents identify it as build products or dependencies, for example a `.build` folder next to a `Package.swift`.

#### Scenario: Folder with a matching name only
- **WHEN** a folder is called `build` but neither its contents nor Git identify it as build products
- **THEN** it is not offered

### Requirement: Versioned files are never offered
The app MUST NOT offer a folder that contains files tracked by Git.

#### Scenario: Tracked build folder
- **WHEN** a `build` folder contains a tracked file
- **THEN** it is not offered

#### Scenario: Git cannot answer
- **WHEN** a folder lies in a Git repository but Git fails to answer
- **THEN** it is not offered

### Requirement: Release products need a review
The app SHALL ask for a review instead of rating a build folder safe if it contains archives, disk images, installer packages or app packages for distribution, or if it is recognized only because Git ignores it.

#### Scenario: Archive in a build folder
- **WHEN** a `build` folder contains an `.xcarchive`
- **THEN** it is rated as needing a review with the reason that it contains release products
