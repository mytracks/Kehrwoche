# Design

## Context

New project, see proposal.md for the motivation. Measurements on a real development Mac (460 GB SSD, 91 % full) shaped the approach:

- About 45 GB lay in `build`, `DerivedData`, `.build` and worktrees inside project folders, 25 GB in `/private/tmp/claude-<uid>`, 29 GB in the disk image of the Podman machine.
- 56 container images report far more than 100 GB if their sizes are added up, but occupy 11 GB together because they share layers.
- The disk image of the Podman machine occupied 30.3 GB on the host while 23.4 GB were used inside. The machine trims itself only once a week.
- `du` needs many minutes for the same folders, so size calculation dominates the scan time.
- `~/Library/Developer/CoreDevice/DeviceFS` looks like 12 GB of local data but is a mounted file system with the app data of paired iPhones and iPads.
- `build` folders contain release products (`.xcarchive`, DMG) next to intermediate files.

## Goals / Non-Goals

**Goals:**
- One data model for all sources, so that UI, selection and removal do not know single sources.
- Every rule that decides about deletion is testable without real user data.
- A usable result within a minute on a Mac with some hundred gigabytes of development data.

**Non-Goals:**
- Privileged helper, background agent, menu bar item.
- Exact prediction of the freed space for APFS clones and shared image layers.

## Decisions

### Package plus thin app
`Packages/KehrwocheKit` holds model, detectors, scan and cleanup engine. The app target holds SwiftUI and texts. A small read-only command line tool `kehrwoche-scan` in the package prints a scan and serves for checks against real data. The package returns enums (`FindingKind`, `Reason`, `Blocker`), the app maps them to localized texts. Alternative: localized strings from the package. Rejected, because tests would compare sentences and the package could not be localized with plain `swift test`.

### Findings carry their own removal
A `Finding` has an identifier, a kind, a risk, reasons, an optional blocker, a size and a `Removal`:
- `.files(targets)`: each target has its path, the root it was found in and the file identity (device and inode) at scan time.
- `.tool(ToolAction)`: a closed enum such as `deleteSimulator(udid)` or `removeWorktree(repository, path)`.

The enum is closed on purpose: a detector cannot inject an arbitrary command line. Only `ToolAction` knows how to build the argument array.

### Detectors and phases
A `Detector` returns findings without sizes. The engine runs detectors concurrently, then
1. drops excluded findings and findings inside another removable finding,
2. marks findings in use,
3. measures sizes with limited concurrency and takes the newest modification date in the tree as last use where the source has no better date,
4. drops findings below the minimum size and publishes each result.

Events go to the UI through an `AsyncStream`. Overlap can only be decided when all detectors of files are finished; until then a finding may be withdrawn, which the stream supports with a removal event.

### Size calculation with `fts`
`fts_open` with `FTS_PHYSICAL | FTS_XDEV` delivers `st_blocks`, link count and dates in one pass and does not follow links. `FileManager.enumerator` with resource values was considered and rejected as considerably slower. Hard links are counted once per finding.

### Items in use through one `lsof` call
One call `lsof -nP -u <uid>` takes about half a second and covers all findings; the paths are sorted for prefix search. The call is repeated before a removal. If it fails, nothing is preselected and file removals are refused. Alternative `proc_pidinfo` per process: more code for the same information.

### Git decides about project folders
Markers identify candidates; Git has a veto. `git ls-files` must return nothing for the folder, and a folder that is neither ignored nor clearly recognized is not offered. Calls run with `core.fsmonitor=false`, because a repository could otherwise configure a program that Git executes, and with `GIT_OPTIONAL_LOCKS=0`, so that scanning does not write to the index. Worktrees are removed with `git worktree remove` without `--force`, so Git checks again.

### Sizes of container images are capped
Image sizes are upper bounds with a shared cap per engine, taken from the reclaimable size in `system df`. The total of a selection is `min(sum, cap)`. Computing the exact share per layer would need one call per image.

### Disk image of the Podman machine
The difference between occupied blocks of the disk image and used space inside the machine is offered as its own finding, if the virtual disk supports discard. The action runs `fstrim` inside the machine. Actions have an order, so that trimming follows the removal of images.

### Way of removal
Default is permanent deletion, because the purpose is to free space and most findings are regenerated. Files with the rating caution always go to the Trash. The choice is remembered.

### Path guard
`PathGuard` checks each target immediately before removal (see spec cleanup-execution). It resolves the parent folder and compares it to the path at scan time, compares device and inode, and refuses a list of protected locations including all their ancestors, and everything below `~/Library/Developer/CoreDevice`. It is the only code path to `removeItem` and `trashItem`.

### Commands
`CommandRunner` starts processes with an absolute path, an argument array, a small fixed environment, and a time limit. Apps started from the Finder have no shell `PATH`, so tools are searched in known locations. `simctl` is called only if `xcode-select -p` succeeds, since `xcrun` would otherwise open an installation dialog.

### Test environment
`ScanEnvironment` bundles home folder, temporary folders, tool locations, date and runner. Tests and a debug mode of the app (`KEHRWOCHE_FIXTURE=<folder>`) use a synthetic home with a fake runner, so that removal can be tried out in the real UI.

## Risks / Trade-offs

- [A build folder contains something the user wants to keep] → release products and folders known only through `.gitignore` need a review; Trash is available.
- [A process opens a file between check and removal] → the check runs directly before each removal; the remaining window is accepted.
- [A paused Claude Code session loses its temporary files] → only sessions without changes for some days are preselected; macOS clears this folder as well.
- [Output formats of tools change] → fields are decoded as optional, a failure is reported as a source that could not be analyzed.
- [Docker is not available on the development machine] → its output is covered by fixtures only; README states this.
- [Freed space differs from the reported size because of local snapshots, clones and shared layers] → the result shows the measured change of available space next to the size of the removed findings.

## Migration Plan

First version, no migration.
