import KehrwocheKit
import SwiftUI

// Turns the typed values of the package into localized texts.

extension FindingCategory {
    var name: String {
        switch self {
        case .xcode: String(localized: "Xcode")
        case .simulators: String(localized: "Simulators")
        case .projects: String(localized: "Projects")
        case .claudeCode: String(localized: "Claude Code")
        case .containers: String(localized: "Containers")
        case .packageManagers: String(localized: "Package Managers")
        case .system: String(localized: "Caches and Trash")
        }
    }

    var summary: String {
        switch self {
        case .xcode: String(localized: "Derived data, device support files and archives")
        case .simulators: String(localized: "Simulators and their runtimes")
        case .projects: String(localized: "Build products and dependencies in your project folders")
        case .claudeCode: String(localized: "Session files, worktrees and old versions")
        case .containers: String(localized: "Images, containers and volumes of Podman and Docker")
        case .packageManagers: String(localized: "Downloads that are fetched again when needed")
        case .system: String(localized: "Leftovers of apps, temporary files and the Trash")
        }
    }

    var symbol: String {
        switch self {
        case .xcode: "hammer"
        case .simulators: "iphone"
        case .projects: "folder"
        case .claudeCode: "sparkles"
        case .containers: "shippingbox"
        case .packageManagers: "arrow.down.circle"
        case .system: "trash"
        }
    }

    var color: Color {
        switch self {
        case .xcode: .blue
        case .simulators: .indigo
        case .projects: .teal
        case .claudeCode: .orange
        case .containers: .cyan
        case .packageManagers: .brown
        case .system: .gray
        }
    }
}

extension FindingKind {
    var name: String {
        switch self {
        case .derivedData, .projectDerivedData: String(localized: "Derived data")
        case .xcodeSharedCache: String(localized: "Xcode cache")
        case .previews: String(localized: "SwiftUI previews")
        case .documentationCache: String(localized: "Documentation cache")
        case .deviceSupport: String(localized: "Device support files")
        case .archive: String(localized: "Archive")
        case .simulator: String(localized: "Simulator")
        case .simulatorRuntime: String(localized: "Simulator runtime")
        case .simulatorTestSet: String(localized: "Test simulators")
        case .simulatorCache: String(localized: "Simulator cache")
        case .buildFolder: String(localized: "Build folder")
        case .swiftBuildFolder: String(localized: "Swift package build folder")
        case .nodeModules: String(localized: "Node.js packages")
        case .webBuildCache: String(localized: "Web build cache")
        case .cocoaPods: String(localized: "CocoaPods")
        case .rustTarget: String(localized: "Rust build folder")
        case .gradleFolder: String(localized: "Gradle cache")
        case .pythonEnvironment: String(localized: "Python environment")
        case .claudeSession: String(localized: "Session files")
        case .claudeWorktree: String(localized: "Worktree")
        case .claudeVersion: String(localized: "Old version")
        case .untaggedImages: String(localized: "Images without a name")
        case .image: String(localized: "Image")
        case .container: String(localized: "Container")
        case .containerBuildCache: String(localized: "Build cache")
        case .containerVolume: String(localized: "Volume")
        case .machineDisk: String(localized: "Disk image of the virtual machine")
        case .packageCache: String(localized: "Download cache")
        case .appCache: String(localized: "App cache")
        case .logs: String(localized: "Logs")
        case .temporaryFiles: String(localized: "Temporary files")
        case .trash: String(localized: "Trash")
        }
    }
}

extension Risk {
    var name: String {
        switch self {
        case .safe: String(localized: "Safe")
        case .review: String(localized: "Please Check")
        case .caution: String(localized: "Caution")
        }
    }

    var explanation: String {
        switch self {
        case .safe: String(localized: "Is created or downloaded again when needed.")
        case .review: String(localized: "Can be restored with some effort, or may still be wanted.")
        case .caution: String(localized: "May hold data that cannot be restored.")
        }
    }

    var symbol: String {
        switch self {
        case .safe: "checkmark.circle.fill"
        case .review: "questionmark.circle.fill"
        case .caution: "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .safe: .green
        case .review: .orange
        case .caution: .red
        }
    }
}

extension Reason {
    func text(home: String) -> String {
        switch self {
        case .regenerated: String(localized: "Is created again by the next build.")
        case .downloadedAgain: String(localized: "Is downloaded again when needed.")
        case .dependenciesInstalledAgain: String(localized: "Must be installed again before the next build.")
        case .projectMissing(let path): String(localized: "The project \(path.abbreviated(home: home)) no longer exists.")
        case .volumeNotMounted(let path): String(localized: "The project \(path.abbreviated(home: home)) is on a volume that is not connected.")
        case .superseded(let version): String(localized: "Replaced by version \(version).")
        case .copiedFromDeviceAgain: String(localized: "Is copied again when you connect a device with this version.")
        case .containsDebugSymbols: String(localized: "Contains the symbols needed to read crash reports of this build. They cannot be restored.")
        case .systemVersion(let version): "\(version)."
        case .runtimeMissing: String(localized: "Cannot be started, because its runtime is missing.")
        case .containsSimulatorData: String(localized: "Installed apps and their data in this simulator are lost.")
        case .simulatorsBecomeUnavailable(let count): String(localized: "\(count) simulators can no longer be started without it.")
        case .leftoverTestSimulators: String(localized: "Copies that Xcode creates for tests and playgrounds.")
        case .containsReleaseProducts: String(localized: "Contains archives, disk images or installers.")
        case .recognizedOnlyByGitIgnore: String(localized: "Is ignored by Git, but its contents were not recognized.")
        case .mayHoldLocalWork: String(localized: "May also contain things you installed yourself.")
        case .sessionTemporaryFiles: String(localized: "Working files of a session. A continued session would miss them.")
        case .contents(let names): String(localized: "Contains \(names.joined(separator: ", ")).")
        case .noUnfinishedWork: String(localized: "Has no uncommitted changes.")
        case .branchIsKept(let branch): String(localized: "The branch \(branch) is kept.")
        case .commitIsKept: String(localized: "The commit is kept in another branch.")
        case .unusedByContainers: String(localized: "Is not used by any container.")
        case .imageCount(let count): String(localized: "\(count) images, usually left over from earlier builds.")
        case .builtLocally: String(localized: "Was built on this Mac and must be built again.")
        case .containerStopped(let image): String(localized: "Stopped container of the image \(image).")
        case .volumeHoldsData: String(localized: "Holds data of containers that is lost for good.")
        case .unusedSpaceInDiskImage(let allocated, let used):
            String(localized: "Occupies \(allocated.byteText), but holds only \(used.byteText). No data is lost.")
        case .appCreatesCacheAgain: String(localized: "The app creates its cache again.")
        case .notChangedRecently: String(localized: "Is no longer needed after a while.")
        case .itemCount(let count): String(localized: "\(count) items.")
        case .deletedPermanently: String(localized: "Is always deleted permanently.")
        }
    }
}

extension Blocker {
    var text: String {
        switch self {
        case .inUse(let process): String(localized: "In use by \(process)")
        case .running: String(localized: "Is running")
        case .locked: String(localized: "Locked in Git")
        case .uncommittedChanges: String(localized: "Has uncommitted changes")
        case .commitWithoutBranch: String(localized: "Its commit is in no branch and would be lost")
        }
    }
}

extension SkipReason {
    var text: String {
        switch self {
        case .alreadyGone: String(localized: "Was already gone")
        case .replaced: String(localized: "Was replaced since the analysis")
        case .symbolicLink: String(localized: "Is now a link to another place")
        case .mountPoint: String(localized: "Is another volume")
        case .foreignOwner: String(localized: "Belongs to another user")
        case .outsideSearchedFolder: String(localized: "Is no longer in the place where it was found")
        case .protectedLocation: String(localized: "Is a protected place")
        case .inUse(let process):
            process.isEmpty ? String(localized: "Is in use") : String(localized: "In use by \(process)")
        case .uncommittedChanges: String(localized: "Has uncommitted changes")
        case .openFilesUnknown: String(localized: "Could not check whether it is in use")
        }
    }
}

extension CleanupOutcome {
    var text: String {
        switch self {
        case .deleted: String(localized: "Deleted")
        case .movedToTrash: String(localized: "Moved to the Trash")
        case .skipped(let reason): String(localized: "Skipped: \(reason.text)")
        case .failed(let message): String(localized: "Failed: \(message)")
        case .notProcessed: String(localized: "Not processed")
        }
    }
}

extension ScanIssue {
    var text: String {
        let name = switch source {
        case .openFiles: String(localized: "Open files")
        case .xcode: String(localized: "Xcode")
        case .simulators: String(localized: "Simulators")
        case .projects: String(localized: "Projects")
        case .claudeCode: String(localized: "Claude Code")
        case .podman: "Podman"
        case .docker: "Docker"
        case .packageManagers: String(localized: "Package Managers")
        case .system: String(localized: "Caches and Trash")
        case .trash: String(localized: "Trash")
        }
        return switch problem {
        case .notRunning: String(localized: "\(name) is not running and was not analyzed.")
        case .remoteEngine: String(localized: "\(name) uses an engine on another computer and was not analyzed.")
        case .accessDenied: String(localized: "\(name) cannot be read without Full Disk Access.")
        case .failed(let message) where source == .openFiles:
            String(localized: "It is not known which files are in use. Therefore nothing is preselected. (\(message))")
        case .failed(let message): String(localized: "\(name) could not be analyzed: \(message)")
        }
    }
}

extension Int64 {
    var byteText: String { formatted(.byteCount(style: .file)) }
}

extension SizeTotal {
    var text: String { isUpperBound ? String(localized: "up to \(bytes.byteText)") : bytes.byteText }
}

extension Finding {
    var sizeText: String { SizeTotal([self]).text }
    func reasonText(home: String) -> String { reasons.map { $0.text(home: home) }.joined(separator: " ") }
}

extension String {
    /// Shortens the home folder like the Finder and Terminal do.
    func abbreviated(home: String) -> String {
        hasPrefix(home + "/") ? "~" + dropFirst(home.count) : self
    }
}
