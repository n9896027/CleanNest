import CoreGraphics
import Foundation
import XCTest
import CleanNestCore

final class TreemapLayoutTests: XCTestCase {
    func testLayoutIsDeterministicBoundedAndNonOverlapping() {
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 400)
        let items = [
            TreemapItem(id: "a", weight: 50),
            TreemapItem(id: "b", weight: 30),
            TreemapItem(id: "c", weight: 20),
            TreemapItem(id: "ignored-zero", weight: 0),
            TreemapItem(id: "ignored-nan", weight: .nan)
        ]
        let first = TreemapLayout.layout(items: items, in: bounds)
        let second = TreemapLayout.layout(items: Array(items.reversed()), in: bounds)

        XCTAssertEqual(first, second)
        XCTAssertEqual(Set(first.map(\.id)), ["a", "b", "c"])
        XCTAssertEqual(first.reduce(0) { $0 + $1.rect.width * $1.rect.height }, bounds.width * bounds.height, accuracy: 0.01)
        for placement in first {
            XCTAssertTrue(bounds.contains(placement.rect))
            XCTAssertGreaterThan(placement.rect.width, 0)
            XCTAssertGreaterThan(placement.rect.height, 0)
        }
        for leftIndex in first.indices {
            for rightIndex in first.indices where rightIndex > leftIndex {
                let intersection = first[leftIndex].rect.intersection(first[rightIndex].rect)
                XCTAssertTrue(intersection.isNull || intersection.width == 0 || intersection.height == 0)
            }
        }
    }

    func testInvalidBoundsReturnNoPlacements() {
        let items = [TreemapItem(id: "a", weight: 1)]
        XCTAssertTrue(TreemapLayout.layout(items: items, in: .zero).isEmpty)
        XCTAssertTrue(TreemapLayout.layout(items: items, in: CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 10)).isEmpty)
    }

    func testTreemapStalenessBandClassification() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(TreemapStalenessBand.classify(modifiedAt: now.addingTimeInterval(-5 * 86_400), relativeTo: now), .activeRecent)
        XCTAssertEqual(TreemapStalenessBand.classify(modifiedAt: now.addingTimeInterval(-45 * 86_400), relativeTo: now), .moderate)
        XCTAssertEqual(TreemapStalenessBand.classify(modifiedAt: now.addingTimeInterval(-180 * 86_400), relativeTo: now), .stale)
        XCTAssertEqual(TreemapStalenessBand.classify(modifiedAt: now.addingTimeInterval(-400 * 86_400), relativeTo: now), .dormant)
        XCTAssertEqual(TreemapStalenessBand.classify(modifiedAt: nil, relativeTo: now), .unknown)

        // Falls back to dominant ageDistribution bucket when latestModificationDate is nil
        let evidence = DiskEvidenceEntry(
            id: "e1",
            name: "Archives",
            relativeHint: "~/Archives",
            allocatedBytes: 1_000,
            isDirectory: true,
            observedFileCount: 4,
            observedBytes: 1_000,
            scanWasLimited: false,
            latestModificationDate: nil,
            ageDistribution: DiskEvidenceAgeDistribution(recentBytes: 100, monthBytes: 50, quarterBytes: 200, olderBytes: 650),
            typeDistribution: [],
            category: .installerOrArchive,
            cleanupBoundary: .reviewable,
            minimumRisk: .medium,
            purpose: "Archives",
            likelyOwner: nil,
            provenance: "local",
            regeneration: "manual",
            growthBytes: nil
        )
        XCTAssertEqual(
            TreemapStalenessBand.classify(evidence: evidence, entryModifiedAt: now, relativeTo: now),
            .dormant
        )
        XCTAssertEqual(
            TreemapStalenessBand.classify(evidence: nil, entryModifiedAt: now.addingTimeInterval(-100 * 86_400), relativeTo: now),
            .stale
        )
    }

    func testDiskLargeFileFilteringAndSorting() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let files = [
            DiskEntry(name: "Docker.raw", url: URL(fileURLWithPath: "/Users/test/Docker.raw"), bytes: 2_000_000_000, isDirectory: false, modifiedAt: now.addingTimeInterval(-10 * 86_400)),
            DiskEntry(name: "OldBackup.zip", url: URL(fileURLWithPath: "/Users/test/Downloads/OldBackup.zip"), bytes: 400_000_000, isDirectory: false, modifiedAt: now.addingTimeInterval(-200 * 86_400)),
            DiskEntry(name: "AncientVideo.mov", url: URL(fileURLWithPath: "/Users/test/Movies/AncientVideo.mov"), bytes: 80_000_000, isDirectory: false, modifiedAt: now.addingTimeInterval(-420 * 86_400)),
            DiskEntry(name: "UnknownDate.dmg", url: URL(fileURLWithPath: "/Users/test/Downloads/UnknownDate.dmg"), bytes: 1_500_000_000, isDirectory: false, modifiedAt: nil),
            DiskEntry(name: "FolderNotAFile", url: URL(fileURLWithPath: "/Users/test/Folder"), bytes: 9_000_000_000, isDirectory: true, modifiedAt: now.addingTimeInterval(-500 * 86_400))
        ]

        // Directories excluded; largest first
        let all = DiskLargeFileFilter().apply(to: files, now: now)
        XCTAssertEqual(all.map(\.name), ["Docker.raw", "UnknownDate.dmg", "OldBackup.zip", "AncientVideo.mov"])

        // Size threshold >= 250 MB
        let big = DiskLargeFileFilter(sizeFilter: .atLeast250MB).apply(to: files, now: now)
        XCTAssertEqual(big.map(\.name), ["Docker.raw", "UnknownDate.dmg", "OldBackup.zip"])

        // Age threshold >= 90 days honestly excludes nil modifiedAt
        let old = DiskLargeFileFilter(ageFilter: .olderThan90Days).apply(to: files, now: now)
        XCTAssertEqual(old.map(\.name), ["OldBackup.zip", "AncientVideo.mov"])

        // Oldest-first sort places nil last
        let oldestFirst = DiskLargeFileFilter(sortOrder: .oldestFirst).apply(to: files, now: now)
        XCTAssertEqual(oldestFirst.map(\.name), ["AncientVideo.mov", "OldBackup.zip", "Docker.raw", "UnknownDate.dmg"])

        // Search by path or filename
        let downloadsOnly = DiskLargeFileFilter(searchText: "Downloads").apply(to: files, now: now)
        XCTAssertEqual(downloadsOnly.map(\.name), ["UnknownDate.dmg", "OldBackup.zip"])
    }

    func testDiskVolumeSnapshotPurgeableDisclosureFormatting() {
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let withPurgeable = DiskVolumeSnapshot(
            selectedRoot: root,
            volumeRoot: root,
            volumeName: "Macintosh HD",
            totalBytes: 1_000_000_000_000,
            availableBytes: 120_000_000_000,
            availableForImportantUsageBytes: 147_500_000_000,
            selectedRootIsVolumeRoot: true
        )
        let disclosure = withPurgeable.purgeableDisclosure
        XCTAssertNotNil(disclosure)
        XCTAssertEqual(disclosure?.purgeableDeltaBytes, 27_500_000_000)
        XCTAssertEqual(disclosure?.hasSignificantPurgeableDelta, true)
        XCTAssertEqual(disclosure?.formattedDelta, CleanNestFormatting.bytes(27_500_000_000))
        XCTAssertEqual(disclosure?.formattedImportantUsage, CleanNestFormatting.bytes(147_500_000_000))
        XCTAssertEqual(disclosure?.disclaimer, "系统另估可回收，不保证立即释放")

        let noImportant = DiskVolumeSnapshot(
            selectedRoot: root,
            volumeRoot: root,
            volumeName: "Macintosh HD",
            totalBytes: 1_000_000_000_000,
            availableBytes: 120_000_000_000,
            availableForImportantUsageBytes: nil,
            selectedRootIsVolumeRoot: true
        )
        XCTAssertNil(noImportant.purgeableDisclosure)

        let zeroDelta = DiskVolumeSnapshot(
            selectedRoot: root,
            volumeRoot: root,
            volumeName: "Macintosh HD",
            totalBytes: 1_000_000_000_000,
            availableBytes: 120_000_000_000,
            availableForImportantUsageBytes: 120_000_000_000,
            selectedRootIsVolumeRoot: true
        )
        XCTAssertEqual(zeroDelta.purgeableDisclosure?.purgeableDeltaBytes, 0)
        XCTAssertEqual(zeroDelta.purgeableDisclosure?.hasSignificantPurgeableDelta, false)
    }

    func testRenderableLayoutPreventsNullInsetRectsOnSkewedHomebrewDistribution() {
        // Mirrors QA-R3-01: /opt/homebrew (10.48 GB, 39 entries) in a 985x260 treemap container.
        // 5 dominant directories plus 34 tiny entries that previously yielded width/height < 3pt
        // and CGRect.null after insetBy(dx: 1.5, dy: 1.5).
        let bounds = CGRect(x: 0, y: 0, width: 985, height: 260)
        var items: [TreemapItem] = [
            TreemapItem(id: "Cellar", weight: 7_200_000_000),
            TreemapItem(id: "lib", weight: 1_500_000_000),
            TreemapItem(id: "Library", weight: 900_000_000),
            TreemapItem(id: ".git", weight: 520_000_000),
            TreemapItem(id: "var", weight: 320_000_000)
        ]
        for index in 0..<34 {
            // Mix of 4 KB to 1.6 MB entries
            let weight = Double(4_096 + index * 48_000)
            items.append(TreemapItem(id: "tiny-\(index)", weight: weight))
        }

        let renderable = TreemapLayout.renderableLayout(
            items: items,
            in: bounds,
            minimumTileExtent: TreemapRenderableLayout.defaultMinimumTileExtent,
            inset: TreemapRenderableLayout.defaultInset
        )

        XCTAssertGreaterThanOrEqual(renderable.visiblePlacements.count, 5)
        XCTAssertGreaterThan(renderable.hiddenCount, 0)
        XCTAssertGreaterThan(renderable.hiddenWeight, 0)

        for placement in renderable.visiblePlacements {
            XCTAssertTrue(
                TreemapLayout.isRenderable(
                    rect: placement.rect,
                    minimumExtent: TreemapRenderableLayout.defaultMinimumTileExtent,
                    inset: TreemapRenderableLayout.defaultInset
                ),
                "Placement \(placement.id) must meet minimum renderable threshold: \(placement.rect)"
            )
            let insetRect = placement.rect.insetBy(
                dx: TreemapRenderableLayout.defaultInset,
                dy: TreemapRenderableLayout.defaultInset
            )
            XCTAssertFalse(insetRect.isNull, "Inset rect must never be CGRect.null for \(placement.id)")
            XCTAssertTrue(insetRect.origin.x.isFinite && insetRect.origin.y.isFinite)
            XCTAssertGreaterThan(insetRect.width, 0)
            XCTAssertGreaterThan(insetRect.height, 0)
            XCTAssertTrue(bounds.contains(placement.rect))
        }

        if let aggregate = renderable.aggregatedPlacement {
            let insetRect = aggregate.rect.insetBy(
                dx: TreemapRenderableLayout.defaultInset,
                dy: TreemapRenderableLayout.defaultInset
            )
            XCTAssertFalse(insetRect.isNull)
            XCTAssertTrue(insetRect.origin.x.isFinite && insetRect.origin.y.isFinite)
            XCTAssertGreaterThan(insetRect.width, 0)
            XCTAssertGreaterThan(insetRect.height, 0)
            XCTAssertTrue(bounds.contains(aggregate.rect))
            XCTAssertLessThan(aggregate.rect.width, bounds.width)
        }
    }

    func testRenderableLayoutAggregatesSubThresholdItemsIntoOneBoundedTileWhenLargeEnough() throws {
        let bounds = CGRect(x: 0, y: 0, width: 985, height: 260)
        // Area = 256,100 pt^2. 500 small items of weight 1.2 out of 10,000 get ~30.7 pt^2 each,
        // so min(width, height) <= sqrt(30.7) = 5.54 pt < 6 pt for EVERY small item individually,
        // while their combined 6% share (~15,366 pt^2) forms one bounded aggregate tile well above 6pt.
        var items: [TreemapItem] = [
            TreemapItem(id: "dominant-a", weight: 6000),
            TreemapItem(id: "dominant-b", weight: 3400)
        ]
        for index in 0..<500 {
            items.append(TreemapItem(id: "small-\(index)", weight: 1.2))
        }

        let renderable = TreemapLayout.renderableLayout(items: items, in: bounds)
        XCTAssertEqual(renderable.visiblePlacements.map(\.id), ["dominant-a", "dominant-b"])
        XCTAssertEqual(renderable.hiddenCount, 500)
        XCTAssertEqual(renderable.hiddenWeight, 600.0, accuracy: 0.001)

        let aggregate = try XCTUnwrap(renderable.aggregatedPlacement)
        XCTAssertEqual(aggregate.id, TreemapRenderableLayout.defaultAggregateID)
        XCTAssertGreaterThanOrEqual(aggregate.rect.width, TreemapRenderableLayout.defaultMinimumTileExtent)
        XCTAssertGreaterThanOrEqual(aggregate.rect.height, TreemapRenderableLayout.defaultMinimumTileExtent)
        XCTAssertTrue(bounds.contains(aggregate.rect))
        let insetRect = aggregate.rect.insetBy(
            dx: TreemapRenderableLayout.defaultInset,
            dy: TreemapRenderableLayout.defaultInset
        )
        XCTAssertFalse(insetRect.isNull)
        XCTAssertGreaterThan(insetRect.width, 0)
        XCTAssertGreaterThan(insetRect.height, 0)

        // All rendered tiles (visible + aggregate) must be non-overlapping.
        let allTiles = renderable.visiblePlacements + [aggregate]
        for left in allTiles.indices {
            for right in allTiles.indices where right > left {
                let overlap = allTiles[left].rect.intersection(allTiles[right].rect)
                XCTAssertTrue(overlap.isNull || overlap.width <= 0.01 || overlap.height <= 0.01)
            }
        }
    }

    func testIsRenderableRejectsNullInfiniteZeroAndSubThresholdRects() {
        XCTAssertFalse(TreemapLayout.isRenderable(rect: .null))
        XCTAssertFalse(TreemapLayout.isRenderable(rect: .zero))
        XCTAssertFalse(TreemapLayout.isRenderable(rect: CGRect(x: 0, y: 0, width: 2.5, height: 100)))
        XCTAssertFalse(TreemapLayout.isRenderable(rect: CGRect(x: 0, y: 0, width: 100, height: 5.9)))
        XCTAssertFalse(TreemapLayout.isRenderable(rect: CGRect(x: CGFloat.infinity, y: 0, width: 50, height: 50)))
        XCTAssertTrue(TreemapLayout.isRenderable(rect: CGRect(x: 0, y: 0, width: 6.0, height: 6.0)))
    }
}
