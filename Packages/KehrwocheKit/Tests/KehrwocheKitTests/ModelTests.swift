import Foundation
import Testing
@testable import KehrwocheKit

struct ModelTests {
    @Test func preselectsOnlySafeUnusedFindings() {
        let settings = ScanSettings()
        func isPreselected(_ finding: Finding) -> Bool { finding.isPreselected(settings: settings, now: TestHome.now) }
        #expect(isPreselected(makeFinding()))
        #expect(isPreselected(makeFinding(daysAgo: nil)))
        #expect(!isPreselected(makeFinding(daysAgo: 1)))
        #expect(!isPreselected(makeFinding(risk: .review)))
        #expect(!isPreselected(makeFinding(risk: .caution)))
        #expect(!isPreselected(makeFinding(blocker: .running)))
        #expect(!isPreselected(makeFinding(size: .pending)))
    }

    @Test func temporaryKindsUseTheShorterPeriod() {
        let settings = ScanSettings()
        #expect(makeFinding(kind: .claudeSession, daysAgo: 4).isPreselected(settings: settings, now: TestHome.now))
        #expect(!makeFinding(kind: .claudeSession, daysAgo: 2).isPreselected(settings: settings, now: TestHome.now))
    }

    @Test func totalOfAPoolIsCapped() {
        let pool = SizePool(id: "images", cap: 11)
        let images = (0..<5).map { makeFinding("\($0)", size: .upTo(4, pool: pool)) }
        #expect(SizeTotal(images) == SizeTotal(bytes: 11, isUpperBound: true))
        #expect(SizeTotal(images.prefix(2)) == SizeTotal(bytes: 8, isUpperBound: true))
        #expect(SizeTotal(images + [makeFinding("file", size: .exact(5))]).bytes == 16)
        #expect(SizeTotal([makeFinding()]) == SizeTotal(bytes: 100, isUpperBound: false))
    }

    @Test func waysOfRemoval() {
        let archive = makeFinding(kind: .archive, risk: .caution, removal: .files([]))
        #expect(archive.isAlwaysTrashed && !archive.isAlwaysPermanent)
        let volume = makeFinding(kind: .containerVolume, risk: .caution)
        #expect(!volume.isAlwaysTrashed && volume.isAlwaysPermanent)
        #expect(makeFinding(kind: .trash, removal: .files([])).isAlwaysPermanent)
    }

    @Test func parsesByteSizes() {
        #expect(ByteSize.parse("4.18GB") == 4_180_000_000)
        #expect(ByteSize.parse("9.588kB") == 9588)
        #expect(ByteSize.parse("0B") == 0)
        #expect(ByteSize.parse("1GiB") == 1_073_741_824)
        #expect(ByteSize.parse("N/A") == nil)
    }
}
