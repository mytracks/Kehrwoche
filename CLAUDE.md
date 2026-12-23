# Kehrwoche

macOS app (SwiftUI) that finds and removes the disk clutter of app development with Xcode and Claude Code. Product, platform and safety rules are in `openspec/config.yaml` and are binding.

## Way of working

- Changes go through OpenSpec: propose, apply, archive. No feature code without a change under `openspec/changes/`. The current requirements are in `openspec/specs/`.
- Everything in the repository is English. The conversation with the developer is in German.

## Commands

- `xcodegen generate` creates the Xcode project from `project.yml`.
- `swift test --package-path Packages/KehrwocheKit` runs the tests.
- `swift run --package-path Packages/KehrwocheKit -c release kehrwoche-scan` prints a scan of this Mac. It is read-only.
- `scripts/make-fixture.sh <folder>` creates a synthetic home; a debug build uses it with `KEHRWOCHE_FIXTURE=<folder>`.
- `openspec validate --all --strict` checks specs and changes.

## Never remove real data

Tests, debugging and UI checks must not remove real user data. Try out removals only with a fixture home. `PathGuard` is the only way to delete files; do not add another one.
