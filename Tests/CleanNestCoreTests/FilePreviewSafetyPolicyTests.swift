import Foundation
import XCTest
@testable import CleanNestCore

final class FilePreviewSafetyPolicyTests: XCTestCase {
    func testNonDownloadedICloudPlaceholdersAreStrictlySkippedBeforePreviewOrThumbnail() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-Preview-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let imageURL = tempDir.appendingPathComponent("vacation.png")

        // 1. Ubiquitous item with .notDownloaded status -> skipped
        let notDownloaded = FilePreviewSafetyPolicy.evaluate(
            url: imageURL,
            probe: .init(
                isUbiquitousItem: true,
                ubiquitousDownloadingStatus: .notDownloaded,
                hasLocalDataOnDisk: true
            )
        )
        XCTAssertEqual(notDownloaded, .skippedCloudPlaceholder)

        // 2. Ubiquitous item with stale .downloaded (not .current) status -> skipped
        let staleDownloaded = FilePreviewSafetyPolicy.evaluate(
            url: imageURL,
            probe: .init(
                isUbiquitousItem: true,
                ubiquitousDownloadingStatus: .downloaded,
                hasLocalDataOnDisk: true
            )
        )
        XCTAssertEqual(staleDownloaded, .skippedCloudPlaceholder)

        // 3. Ubiquitous item with nil status (fail-closed) -> skipped
        let unknownCloud = FilePreviewSafetyPolicy.evaluate(
            url: imageURL,
            probe: .init(
                isUbiquitousItem: true,
                ubiquitousDownloadingStatus: nil,
                hasLocalDataOnDisk: true
            )
        )
        XCTAssertEqual(unknownCloud, .skippedCloudPlaceholder)

        // 4. APFS SF_DATALESS file -> skipped
        let dataless = FilePreviewSafetyPolicy.evaluate(
            url: imageURL,
            probe: .init(
                isUbiquitousItem: false,
                ubiquitousDownloadingStatus: nil,
                hasLocalDataOnDisk: false
            )
        )
        XCTAssertEqual(dataless, .skippedCloudPlaceholder)

        // 5. Real `.icloud` stub file on disk -> skipped without opening
        let stubURL = tempDir.appendingPathComponent(".Screenshot 2026-11-29.png.icloud")
        try Data("stub".utf8).write(to: stubURL)
        XCTAssertEqual(FilePreviewSafetyPolicy.evaluate(url: stubURL), .skippedCloudPlaceholder)
        XCTAssertFalse(FilePreviewSafetyPolicy.supportsRichThumbnail(for: stubURL))

        // 6. Downloaded & current ubiquitous item with local blocks -> allowed
        let currentCloud = FilePreviewSafetyPolicy.evaluate(
            url: imageURL,
            probe: .init(
                isUbiquitousItem: true,
                ubiquitousDownloadingStatus: .current,
                hasLocalDataOnDisk: true
            )
        )
        XCTAssertEqual(currentCloud, .allowed(imageURL.standardizedFileURL))
    }

    func testLocalFileEligibilityAndRichThumbnailTypeFiltering() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-PreviewLocal-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pngURL = tempDir.appendingPathComponent("capture.png")
        let movURL = tempDir.appendingPathComponent("clip.mov")
        let pdfURL = tempDir.appendingPathComponent("invoice.pdf")
        let zipURL = tempDir.appendingPathComponent("archive.zip")
        let linkURL = tempDir.appendingPathComponent("link.png")
        let missingURL = tempDir.appendingPathComponent("missing.png")

        try Data("png".utf8).write(to: pngURL)
        try Data("mov".utf8).write(to: movURL)
        try Data("pdf".utf8).write(to: pdfURL)
        try Data("zip".utf8).write(to: zipURL)
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: pngURL)

        XCTAssertEqual(FilePreviewSafetyPolicy.evaluate(url: pngURL), .allowed(pngURL.standardizedFileURL))
        XCTAssertEqual(FilePreviewSafetyPolicy.evaluate(url: movURL), .allowed(movURL.standardizedFileURL))
        XCTAssertEqual(FilePreviewSafetyPolicy.evaluate(url: pdfURL), .allowed(pdfURL.standardizedFileURL))
        XCTAssertEqual(FilePreviewSafetyPolicy.evaluate(url: zipURL), .allowed(zipURL.standardizedFileURL))
        XCTAssertEqual(FilePreviewSafetyPolicy.evaluate(url: linkURL), .skippedSymbolicLink)
        XCTAssertEqual(FilePreviewSafetyPolicy.evaluate(url: tempDir), .skippedDirectory)
        XCTAssertEqual(FilePreviewSafetyPolicy.evaluate(url: missingURL), .skippedMissing)

        XCTAssertTrue(FilePreviewSafetyPolicy.supportsRichThumbnail(for: pngURL))
        XCTAssertTrue(FilePreviewSafetyPolicy.supportsRichThumbnail(for: movURL))
        XCTAssertTrue(FilePreviewSafetyPolicy.supportsRichThumbnail(for: pdfURL))
        XCTAssertFalse(FilePreviewSafetyPolicy.supportsRichThumbnail(for: zipURL))
    }
}
