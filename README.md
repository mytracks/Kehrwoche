# Kehrwoche

A macOS app that finds and removes the disk clutter of app development with Xcode and Claude Code.

*Kehrwoche* is the Swabian custom of taking turns to sweep the stairs. This app does it for your SSD.

![Findings in the category Xcode](docs/screenshot.png)

## Installation

Download the ZIP of the [latest release](https://github.com/mytracks/Kehrwoche/releases/latest), unpack it and move the app to your Applications folder. The app is signed and notarized by Apple. It requires macOS 15 or later and runs on Apple silicon and Intel.

Full Disk Access is needed only for the Trash. Everything else works without it.

## What it finds

| Category | Findings |
| --- | --- |
| Xcode | Derived data per project, shared caches, device support files, archives |
| Simulators | Simulators, runtimes, leftover test simulators |
| Projects | `build`, `DerivedData`, `.build`, `node_modules`, `Pods`, `target` and similar folders in your project folders |
| Claude Code | Temporary session files with the name of the session, worktrees without unfinished work, old versions |
| Containers | Unused images, containers and volumes of Podman and Docker, build cache, unused space in the disk image of the Podman machine |
| Package managers | Caches of Homebrew, Swift Package Manager, npm, CocoaPods, pip, Gradle, Cargo and others |
| Caches and Trash | Large app caches, logs, temporary files, Trash |

## How it decides

Every finding has a rating and a reason:

- **Safe**: is created or downloaded again when needed. Preselected if unused for 14 days (3 days for temporary files); both periods can be changed.
- **Please check**: can be restored with some effort, or may still be wanted. Never preselected.
- **Caution**: may hold data that cannot be restored, such as archives and container volumes. Never preselected.

## Safety

- The analysis is read-only. Nothing is removed without your selection and confirmation.
- Folders with files tracked by Git are never offered. Worktrees with uncommitted changes, or with commits that no branch contains, are blocked.
- Whatever a running process has open is blocked. This is checked again right before the removal.
- Right before its removal each folder is checked again: if it was replaced, is a link or another volume, or belongs to another user, it is skipped.
- Archives always go to the Trash. Simulators, worktrees and container data are removed by `simctl`, `git`, `podman` and `docker`, never by force.
- Conversations and settings of Claude Code, and the app data of paired iPhones below `~/Library/Developer/CoreDevice`, are never touched.
- No network access, no telemetry. All removals are logged in `~/Library/Application Support/Kehrwoche/history.log`.

The software comes without warranty, see [LICENSE](LICENSE). Keep a backup.

## Build

Requires macOS 15, a current Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
```

```bash
scripts/build-release.sh
```

The app is then in `build/release/Kehrwoche.app`. Set `SIGN_IDENTITY` to sign it with your own certificate. With credentials for Apple's notary service the script also notarizes the app and packs it into a ZIP; see the head of [the script](scripts/build-release.sh).

## Development

The logic is in the Swift package `Packages/KehrwocheKit`, the app only holds the user interface.

```bash
swift test --package-path Packages/KehrwocheKit
```

A read-only scan in the terminal:

```bash
swift run --package-path Packages/KehrwocheKit -c release kehrwoche-scan
```

To try out removals without touching real data, create a synthetic home and start a debug build with it:

```bash
xcodegen generate && xcodebuild -scheme Kehrwoche -configuration Debug -derivedDataPath build build
```

```bash
scripts/make-fixture.sh /tmp/kehrwoche-fixture
```

```bash
KEHRWOCHE_FIXTURE=/tmp/kehrwoche-fixture build/Build/Products/Debug/Kehrwoche.app/Contents/MacOS/Kehrwoche
```

The project is developed with [OpenSpec](https://github.com/Fission-AI/OpenSpec): requirements are in `openspec/specs`, changes in `openspec/changes`.

## Known limits

- Docker support was tested with recorded output only, not with a running Docker engine.
- The freed space can be smaller than the size of the removed items, for example because of local snapshots, APFS clones or shared image layers. The result shows the measured change as well.
- System-wide data that needs administrator rights is not cleaned.

## License

[MIT](LICENSE)
