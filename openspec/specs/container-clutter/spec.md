# container-clutter Specification

## Purpose

Finds unused data of the container engines Podman and Docker on this Mac.

## Requirements

### Requirement: Only local engines
The app SHALL analyze Podman and Docker engines that run on this Mac and MUST NOT analyze or change remote engines.

#### Scenario: Remote connection
- **WHEN** the active connection of an engine points to another host
- **THEN** its data is not listed and the app reports the engine as not analyzed

### Requirement: Unused images
The app SHALL list images that no container uses. Untagged images SHALL form one finding rated safe, tagged images are listed individually and need a review.

#### Scenario: Image built on this Mac
- **WHEN** a tagged image was built locally
- **THEN** the app points out that it must be built again and cannot be downloaded

#### Scenario: Image in use
- **WHEN** a container, running or stopped, uses an image
- **THEN** the image is not listed

### Requirement: Stopped containers and build cache
The app SHALL list stopped containers for review and the build cache of Docker as safe.

#### Scenario: Running container
- **WHEN** a container is running
- **THEN** it is not listed

### Requirement: Volumes hold data
The app SHALL list volumes that no container uses with the rating caution.

#### Scenario: Unused volume
- **WHEN** no container uses a volume
- **THEN** it is listed, rated caution and not preselected

### Requirement: Unused space in the disk image of the virtual machine
The app SHALL show how much space the disk image of a running Podman machine occupies beyond the data inside it, and SHALL offer to return this space to the Mac.

#### Scenario: Images were deleted earlier
- **WHEN** the disk image occupies 30 GB and holds 23 GB of data
- **THEN** the app offers to return up to 7 GB

#### Scenario: Together with images
- **WHEN** the user removes images and returns unused space in one run
- **THEN** the images are removed first
