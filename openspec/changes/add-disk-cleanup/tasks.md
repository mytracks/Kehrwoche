# Tasks

## 1. Project setup

- [ ] 1.1 Create `project.yml`, app target, package `KehrwocheKit`, `.gitignore` and `CLAUDE.md`; verify `xcodegen generate`, `xcodebuild build` and `swift build` succeed

## 2. Foundation of the package

- [x] 2.1 Implement the finding model, settings and selection totals including caps; verify with unit tests for preselection and capped totals
- [x] 2.2 Implement `CommandRunner` with time limit and tool search; verify with tests for output, exit status, time limit and large output
- [x] 2.3 Implement the size calculation; verify with tests for sparse files, hard links, symbolic links and cancellation
- [x] 2.4 Implement the index of open files; verify with tests for parsing and prefix search
- [x] 2.5 Implement volumes grouped by APFS container and the check for Full Disk Access; verify with tests for grouping

## 3. Detectors

- [x] 3.1 Xcode data; verify with fixture tests for missing projects, unmounted volumes, shared caches, superseded device support and archives
- [x] 3.2 Simulators and runtimes; verify with recorded `simctl` output
- [x] 3.3 Project folders with search roots, markers and Git veto; verify with tests on temporary Git repositories
- [x] 3.4 Claude Code sessions, worktrees and old versions; verify with fixture tests for clean, dirty, detached and locked worktrees
- [x] 3.5 Podman and Docker; verify with recorded output, including remote and stopped engines
- [x] 3.6 Package manager caches, app caches, logs, temporary files and Trash; verify with fixture tests

## 4. Engines

- [x] 4.1 Scan engine with events, overlap, exclusions, use, sizes and cancellation; verify with tests for overlap, exclusions and failing detectors
- [x] 4.2 Read-only command line tool `kehrwoche-scan`; verify by comparing its result on this Mac with `du` for samples
- [x] 4.3 Path guard; verify with tests for every refusal named in the spec
- [x] 4.4 Cleanup engine with order, Trash rule, stop, result and history; verify with tests on fixtures and a fake runner

## 5. App

- [ ] 5.1 Window with sidebar, overview, volumes and progress; verify by running the app
- [ ] 5.2 Category view with selection, reasons, reveal and exclusion; verify by running the app
- [ ] 5.3 Confirmation, progress and result of a removal; verify in the app with a fixture home
- [ ] 5.4 Settings for project folders, periods, minimum size and exclusions; verify by running the app
- [ ] 5.5 German and English texts; verify that the catalog has no missing translations
- [ ] 5.6 App icon; verify in the built app

## 6. Integration

- [ ] 6.1 README with purpose, safety rules, build and limits; verify that the documented commands run as written
- [ ] 6.2 Verify all tests, a release build and `openspec validate --all --strict`
- [ ] 6.3 Verify a complete run in the app: scan of real data without removal, and removal on a fixture home

## Workflow follow-up

- Archive the change and check the resulting specs.
