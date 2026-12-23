# Proposal

## Why

Building iOS and macOS apps with Xcode and Claude Code fills the SSD quickly: every session leaves derived data, build folders, simulators, worktrees, temporary files and container images behind. Generic cleaners miss most of it, because it lies in project folders, in `/private/tmp` and inside container engines, and nobody can tell at a glance what is still needed.

## What Changes

- New macOS app "Kehrwoche" that analyzes the mounted volumes and known sources of development clutter.
- It lists findings with size, last use, a risk rating and the reason for the suggestion.
- It covers Xcode data, simulators and runtimes, build folders in projects, Claude Code session files and worktrees, Podman and Docker data, package manager caches, app caches, logs, temporary files and the Trash.
- Findings that are regenerated automatically and have not been used for a while are preselected; everything else needs an explicit choice.
- After a confirmation it removes the selected findings, either permanently or by moving files to the Trash, and reports what was freed.
- Out of scope: automatic or scheduled cleaning, finding duplicate or large personal files, uninstalling apps, cleaning that needs administrator rights.

## Capabilities

### New Capabilities

- `disk-overview`: volumes with their capacity and free space, and the state of the access rights the analysis needs
- `clutter-scan`: running an analysis: read-only operation, progress, cancellation, sizes, items in use, unavailable sources
- `xcode-clutter`: findings from Xcode and the simulators
- `project-clutter`: build products and dependency folders inside project folders
- `claude-code-clutter`: session files, worktrees and old versions of Claude Code
- `container-clutter`: images, containers, volumes and disk images of container engines
- `system-clutter`: package manager caches, app caches, logs, temporary files and the Trash
- `cleanup-suggestions`: risk rating, reasons, preselection, selection and exclusions
- `cleanup-execution`: confirmation, safety checks, removal, result and history

### Modified Capabilities

None.

## Impact

- New Swift package `Packages/KehrwocheKit`, new app target generated with XcodeGen from `project.yml`.
- Uses tools that are already installed on the user's Mac, when present: `simctl`, `git`, `podman`, `docker`, `lsof`.
- Needs Full Disk Access for the Trash; everything else works without it.
