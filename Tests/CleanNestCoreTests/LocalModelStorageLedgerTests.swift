import Foundation
import XCTest
@testable import CleanNestCore

final class LocalModelStorageLedgerTests: XCTestCase {
    private var temporaryHome: URL!

    override func setUpWithError() throws {
        temporaryHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestModelLedger-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryHome, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let temporaryHome {
            try? FileManager.default.removeItem(at: temporaryHome)
        }
    }

    func testOllamaSharedLayerAndOrphanBlobAccounting() throws {
        let sharedDigest = String(repeating: "a", count: 64)
        let adapterOneDigest = String(repeating: "b", count: 64)
        let adapterTwoDigest = String(repeating: "c", count: 64)
        let orphanDigest = String(repeating: "d", count: 64)

        let blobsRoot = temporaryHome.appendingPathComponent(".ollama/models/blobs", isDirectory: true)
        let manifestsRoot = temporaryHome.appendingPathComponent(
            ".ollama/models/manifests/registry.ollama.ai/library",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: blobsRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: manifestsRoot.appendingPathComponent("qwen2.5-coder", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: manifestsRoot.appendingPathComponent("custom-coder", isDirectory: true),
            withIntermediateDirectories: true
        )

        try Data(repeating: 0x11, count: 65_536).write(
            to: blobsRoot.appendingPathComponent("sha256-\(sharedDigest)")
        )
        try Data(repeating: 0x22, count: 16_384).write(
            to: blobsRoot.appendingPathComponent("sha256-\(adapterOneDigest)")
        )
        try Data(repeating: 0x33, count: 8_192).write(
            to: blobsRoot.appendingPathComponent("sha256-\(adapterTwoDigest)")
        )
        try Data(repeating: 0x44, count: 32_768).write(
            to: blobsRoot.appendingPathComponent("sha256-\(orphanDigest)-partial")
        )

        let manifestOne = """
        {
          "schemaVersion": 2,
          "config": { "digest": "sha256:\(adapterOneDigest)", "size": 16384 },
          "layers": [
            { "mediaType": "application/vnd.ollama.image.model", "digest": "sha256:\(sharedDigest)", "size": 65536 }
          ]
        }
        """
        let manifestTwo = """
        {
          "schemaVersion": 2,
          "config": { "digest": "sha256:\(adapterTwoDigest)", "size": 8192 },
          "layers": [
            { "mediaType": "application/vnd.ollama.image.model", "digest": "sha256:\(sharedDigest)", "size": 65536 }
          ]
        }
        """
        try Data(manifestOne.utf8).write(
            to: manifestsRoot.appendingPathComponent("qwen2.5-coder/7b-q4_k_m")
        )
        try Data(manifestTwo.utf8).write(
            to: manifestsRoot.appendingPathComponent("custom-coder/latest")
        )

        let snapshot = LocalModelStorageInspector().inspect(homeDirectory: temporaryHome)
        XCTAssertTrue(snapshot.ollamaGraphIsComplete)
        XCTAssertEqual(snapshot.entries.count, 2)
        XCTAssertEqual(snapshot.orphanBlobs.count, 1)
        XCTAssertEqual(snapshot.orphanBlobs.first?.isPartialDownload, true)

        let qwen = try XCTUnwrap(snapshot.entries.first { $0.ollamaTag == "qwen2.5-coder:7b-q4_k_m" })
        XCTAssertEqual(qwen.sharedLayerCount, 1)
        XCTAssertGreaterThan(qwen.sharedBytes, 0)
        XCTAssertGreaterThan(qwen.exclusiveBytes, 0)
        XCTAssertLessThan(qwen.exclusiveBytes, qwen.logicalBytes)
        XCTAssertEqual(qwen.quantization, "Q4_K_M")
        XCTAssertTrue(qwen.canRemoveWithOllamaCLI)

        // Shared base blob is counted only once in totalPhysicalBytes.
        let sumOfLogical = snapshot.entries.reduce(0) { $0 + $1.logicalBytes }
        XCTAssertLessThan(snapshot.totalPhysicalBytes - snapshot.orphanBlobBytes, sumOfLogical)
    }

    func testCorruptOllamaManifestFailsClosedForOrphanClassificationAndRemoval() throws {
        let blobDigest = String(repeating: "e", count: 64)
        let orphanDigest = String(repeating: "f", count: 64)
        let blobsRoot = temporaryHome.appendingPathComponent(".ollama/models/blobs", isDirectory: true)
        let manifestsRoot = temporaryHome.appendingPathComponent(
            ".ollama/models/manifests/registry.ollama.ai/library/llama3",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: blobsRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: manifestsRoot, withIntermediateDirectories: true)

        try Data(repeating: 0x01, count: 16_384).write(to: blobsRoot.appendingPathComponent("sha256-\(blobDigest)"))
        try Data(repeating: 0x02, count: 16_384).write(to: blobsRoot.appendingPathComponent("sha256-\(orphanDigest)"))

        let validManifest = """
        {"schemaVersion":2,"layers":[{"digest":"sha256:\(blobDigest)","size":16384}]}
        """
        try Data(validManifest.utf8).write(to: manifestsRoot.appendingPathComponent("8b"))
        try Data("{corrupt-json".utf8).write(to: manifestsRoot.appendingPathComponent("broken"))

        let snapshot = LocalModelStorageInspector().inspect(homeDirectory: temporaryHome)
        XCTAssertFalse(snapshot.ollamaGraphIsComplete)
        XCTAssertTrue(snapshot.orphanBlobs.isEmpty, "Orphan blobs must fail closed when any manifest fails to parse")
        let entry = try XCTUnwrap(snapshot.entries.first)
        XCTAssertFalse(entry.canRemoveWithOllamaCLI)
        XCTAssertTrue(entry.lockReasons.contains { $0.kind == .incompleteReferenceGraph })
    }

    func testRuntimeAndConfigReferenceLocksBlockRemoval() throws {
        let digest = String(repeating: "9", count: 64)
        let blobsRoot = temporaryHome.appendingPathComponent(".ollama/models/blobs", isDirectory: true)
        let manifestsRoot = temporaryHome.appendingPathComponent(
            ".ollama/models/manifests/registry.ollama.ai/library/deepseek-r1",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: blobsRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: manifestsRoot, withIntermediateDirectories: true)
        try Data(repeating: 0x55, count: 32_768).write(to: blobsRoot.appendingPathComponent("sha256-\(digest)"))
        let manifest = """
        {"schemaVersion":2,"layers":[{"digest":"sha256:\(digest)","size":32768}]}
        """
        try Data(manifest.utf8).write(to: manifestsRoot.appendingPathComponent("latest"))

        // LM Studio GGUF referenced by .lmstudio config
        let ggufDir = temporaryHome.appendingPathComponent(".lmstudio/models/lmstudio-community/Qwen2.5-7B-GGUF", isDirectory: true)
        try FileManager.default.createDirectory(at: ggufDir, withIntermediateDirectories: true)
        let ggufFile = ggufDir.appendingPathComponent("Qwen2.5-7B-Instruct-Q4_K_M.gguf")
        try Data(repeating: 0x66, count: 24_576).write(to: ggufFile)

        let configDir = temporaryHome.appendingPathComponent(".lmstudio", isDirectory: true)
        let configFile = configDir.appendingPathComponent("settings.json")
        try Data("""
        {"model_path": "\(ggufDir.path)"}
        """.utf8).write(to: configFile)

        let runningInstance = LocalModelRuntimeInstance(
            id: "ollama:11434",
            platform: .ollama,
            phase: .runningHealthy,
            modelIDs: ["deepseek-r1"],
            defaultModelID: "deepseek-r1",
            process: LocalModelProcessSnapshot(
                pid: 4242,
                commandName: "ollama",
                executablePath: "/usr/local/bin/ollama",
                residentMemoryBytes: 1_024_000,
                startedAt: Date()
            ),
            listeners: [LocalModelListener(host: "127.0.0.1", port: 11434)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.process, .listener, .platformAPI],
            diagnostic: "健康运行"
        )
        let runtimeSnapshot = LocalModelRuntimeSnapshot(instances: [runningInstance], diagnostic: "ok")

        let ledger = LocalModelStorageInspector().inspect(
            homeDirectory: temporaryHome,
            runtimeSnapshot: runtimeSnapshot
        )
        let ollamaEntry = try XCTUnwrap(ledger.entries.first { $0.source == .ollama })
        XCTAssertTrue(ollamaEntry.isLocked)
        XCTAssertFalse(ollamaEntry.canRemoveWithOllamaCLI)
        XCTAssertTrue(ollamaEntry.lockReasons.contains { $0.kind == .runningRuntime })

        let lmEntry = try XCTUnwrap(ledger.entries.first { $0.source == .lmStudio })
        XCTAssertEqual(lmEntry.quantization, "Q4_K_M")
        XCTAssertTrue(lmEntry.lockReasons.contains { $0.kind == .configurationReference })
    }

    func testHuggingFaceSymlinkSnapshotsDoNotDoubleCountBlobs() throws {
        let repoDir = temporaryHome.appendingPathComponent(
            ".cache/huggingface/hub/models--mlx-community--Qwen2.5-3B-4bit",
            isDirectory: true
        )
        let blobsDir = repoDir.appendingPathComponent("blobs", isDirectory: true)
        let snapDir = repoDir.appendingPathComponent("snapshots/abcdef1234567890abcdef1234567890", isDirectory: true)
        try FileManager.default.createDirectory(at: blobsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: snapDir, withIntermediateDirectories: true)

        let blobFile = blobsDir.appendingPathComponent("weightblob")
        try Data(repeating: 0x77, count: 65_536).write(to: blobFile)
        try FileManager.default.createSymbolicLink(
            at: snapDir.appendingPathComponent("model.safetensors"),
            withDestinationURL: blobFile
        )
        try Data("""
        {"model_type":"qwen2","quantization":{"bits":4}}
        """.utf8).write(to: snapDir.appendingPathComponent("config.json"))

        let ledger = LocalModelStorageInspector().inspect(homeDirectory: temporaryHome)
        XCTAssertEqual(ledger.entries.count, 1)
        let hf = try XCTUnwrap(ledger.entries.first)
        XCTAssertEqual(hf.source, .huggingFace)
        XCTAssertEqual(hf.displayName, "mlx-community/Qwen2.5-3B-4bit")
        XCTAssertEqual(hf.quantization, "4-bit")
        XCTAssertEqual(hf.logicalBytes, ledger.totalPhysicalBytes)
    }

    func testOllamaTagValidationRejectsInjectionAndTraversal() {
        XCTAssertTrue(LocalModelStorageInspector.isValidOllamaModelTag("qwen2.5-coder:7b"))
        XCTAssertTrue(LocalModelStorageInspector.isValidOllamaModelTag("hf.co/bartowski/Llama-3.2:Q4_K_M"))
        XCTAssertFalse(LocalModelStorageInspector.isValidOllamaModelTag("-rf"))
        XCTAssertFalse(LocalModelStorageInspector.isValidOllamaModelTag("--help"))
        XCTAssertFalse(LocalModelStorageInspector.isValidOllamaModelTag("../etc/passwd"))
        XCTAssertFalse(LocalModelStorageInspector.isValidOllamaModelTag("qwen 2.5:7b"))
        XCTAssertFalse(LocalModelStorageInspector.isValidOllamaModelTag(""))
    }

    func testLocalModelStorageQuerySearchFilterAndSort() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var entries: [LocalModelStorageEntry] = [
            LocalModelStorageEntry(
                id: "ollama:qwen:7b",
                source: .ollama,
                format: .ollamaManifest,
                displayName: "qwen2.5-coder:7b",
                ollamaTag: "qwen2.5-coder:7b",
                displayLocation: "~/.ollama/models/manifests/qwen",
                logicalBytes: 8_000,
                exclusiveBytes: 2_000,
                sharedBytes: 6_000,
                sharedLayerCount: 1,
                quantization: "Q4_K_M",
                modifiedAt: now.addingTimeInterval(-86_400 * 10)
            ),
            LocalModelStorageEntry(
                id: "hf:mlx-community--Llama-3.2",
                source: .huggingFace,
                format: .safetensors,
                displayName: "mlx-community/Llama-3.2-3B",
                huggingFaceRepoID: "mlx-community/Llama-3.2-3B",
                displayLocation: "~/.cache/huggingface/hub/models--mlx-community--Llama-3.2-3B",
                logicalBytes: 5_000,
                exclusiveBytes: 5_000,
                quantization: "4-bit",
                modifiedAt: now.addingTimeInterval(-86_400 * 2)
            ),
            LocalModelStorageEntry(
                id: "lmstudio:mistral",
                source: .lmStudio,
                format: .gguf,
                displayName: "Mistral-7B-Q8",
                displayLocation: "~/.lmstudio/models/Mistral-7B-Q8",
                logicalBytes: 7_000,
                exclusiveBytes: 7_000,
                quantization: "Q8_0",
                modifiedAt: nil
            )
        ]
        // Add 25 extra MLX entries to exceed the old 24-row cap
        for i in 0..<25 {
            entries.append(
                LocalModelStorageEntry(
                    id: "mlx:extra-\(i)",
                    source: .mlxDirectory,
                    format: .safetensors,
                    displayName: "MLX-Extra-\(i)",
                    displayLocation: "~/Models/MLX/MLX-Extra-\(i)",
                    logicalBytes: Int64(100 + i),
                    exclusiveBytes: Int64(100 + i),
                    modifiedAt: now.addingTimeInterval(-Double(i + 20) * 86_400)
                )
            )
        }

        // All entries preserved (no 24-row truncation in query)
        let allByExclusive = LocalModelStorageQuery(sortOrder: .exclusiveBytes).apply(to: entries)
        XCTAssertEqual(allByExclusive.count, 28)
        XCTAssertEqual(allByExclusive.first?.id, "lmstudio:mistral")

        // Logical size sort puts qwen (8,000 logical, 2,000 exclusive) first
        let byLogical = LocalModelStorageQuery(sortOrder: .logicalBytes).apply(to: entries)
        XCTAssertEqual(byLogical.first?.id, "ollama:qwen:7b")

        // Modified date sort puts newest first and nil last
        let byModified = LocalModelStorageQuery(sortOrder: .modifiedAt).apply(to: entries)
        XCTAssertEqual(byModified.first?.id, "hf:mlx-community--Llama-3.2")
        XCTAssertEqual(byModified.last?.id, "lmstudio:mistral")

        // Source filter
        let onlyHF = LocalModelStorageQuery(sourceFilter: .huggingFace).apply(to: entries)
        XCTAssertEqual(onlyHF.map(\.id), ["hf:mlx-community--Llama-3.2"])

        // Search by quantization and name
        let searchQuant = LocalModelStorageQuery(searchText: "Q4_K_M").apply(to: entries)
        XCTAssertEqual(searchQuant.map(\.id), ["ollama:qwen:7b"])
    }

    func testHuggingFaceRepoIDValidationAndOfflineDryRunParsing() {
        XCTAssertTrue(LocalModelStorageInspector.isValidHuggingFaceRepoID("mlx-community/Qwen2.5-3B-4bit"))
        XCTAssertTrue(LocalModelStorageInspector.isValidHuggingFaceRepoID("meta-llama/Llama-3.2-3B.Instruct"))
        XCTAssertEqual(
            LocalModelStorageInspector.huggingFaceCacheTarget(forRepoID: "mlx-community/Qwen2.5-3B-4bit"),
            "model/mlx-community/Qwen2.5-3B-4bit"
        )

        // Reject malformed, single-segment, option-injection, traversal, and whitespace IDs
        let rejected = [
            "",
            "gpt2",
            "-rf/model",
            "owner/-flag",
            "../etc/passwd",
            "owner/repo..bad",
            "owner/repo/extra",
            "owner/repo.",
            "owner/repo with space",
            "owner/repo;rm"
        ]
        for bad in rejected {
            XCTAssertFalse(LocalModelStorageInspector.isValidHuggingFaceRepoID(bad), "Should reject \(bad)")
            XCTAssertNil(LocalModelStorageInspector.huggingFaceCacheTarget(forRepoID: bad))
        }

        let preview = NativeDeveloperStorageInspector.parseHuggingFaceCacheRemovalDryRun(
            entryID: "hf:models--mlx-community--Qwen2.5-3B-4bit",
            repoID: "mlx-community/Qwen2.5-3B-4bit",
            executablePath: "/opt/homebrew/bin/hf",
            stdout: """
            Dry run: would delete 2 revisions from /Users/alice/.cache/huggingface/hub/models--mlx-community--Qwen2.5-3B-4bit
            Total space to free: 1.8 GB
            """,
            stderr: "",
            homeDirectoryPath: "/Users/alice"
        )
        XCTAssertNotNil(preview)
        XCTAssertEqual(preview?.targetArgument, "model/mlx-community/Qwen2.5-3B-4bit")
        XCTAssertEqual(preview?.commandDisplay, "HF_HUB_OFFLINE=1 hf cache rm model/mlx-community/Qwen2.5-3B-4bit --dry-run")
        XCTAssertTrue(preview?.rawOutput.contains("~/.cache/huggingface/hub") == true)
        XCTAssertFalse(preview?.rawOutput.contains("/Users/alice") == true)
        XCTAssertEqual(preview?.reportedReclaimableText, "1.8 GB")
        XCTAssertEqual(preview?.reportedRevisionsCount, 2)
        XCTAssertEqual(preview?.hasDeletableItems, true)

        let emptyPreview = NativeDeveloperStorageInspector.parseHuggingFaceCacheRemovalDryRun(
            entryID: "hf:empty",
            repoID: "mlx-community/Qwen2.5-3B-4bit",
            executablePath: "/opt/homebrew/bin/hf",
            stdout: "Nothing to delete.",
            stderr: ""
        )
        XCTAssertEqual(emptyPreview?.hasDeletableItems, false)

        XCTAssertNil(
            NativeDeveloperStorageInspector.parseHuggingFaceCacheRemovalDryRun(
                entryID: "hf:bad",
                repoID: "../escape/repo",
                executablePath: "/opt/homebrew/bin/hf",
                stdout: "Total: 1 GB",
                stderr: ""
            )
        )
    }

    func testOllamaPartialBlobEligibilityAndFailClosedTrashGating() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let staleDate = now.addingTimeInterval(-36 * 3_600)
        let recentDate = now.addingTimeInterval(-2 * 3_600)
        let digest = String(repeating: "c", count: 64)
        let recentDigest = String(repeating: "d", count: 64)
        let completeDigest = String(repeating: "e", count: 64)

        XCTAssertTrue(LocalModelStorageInspector.isStrictOllamaPartialBlobFileName("sha256-\(digest)-partial"))
        XCTAssertTrue(LocalModelStorageInspector.isStrictOllamaPartialBlobFileName("sha256-\(digest)-partial-0"))
        XCTAssertFalse(LocalModelStorageInspector.isStrictOllamaPartialBlobFileName("sha256-\(digest)"))
        XCTAssertFalse(LocalModelStorageInspector.isStrictOllamaPartialBlobFileName("sha256-short-partial"))
        XCTAssertFalse(LocalModelStorageInspector.isStrictOllamaPartialBlobFileName("../sha256-\(digest)-partial"))

        let blobsRoot = temporaryHome.appendingPathComponent(".ollama/models/blobs", isDirectory: true)
        let manifestsRoot = temporaryHome.appendingPathComponent(".ollama/models/manifests", isDirectory: true)
        let trashRoot = temporaryHome.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: blobsRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: manifestsRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trashRoot, withIntermediateDirectories: true)

        let staleURL = blobsRoot.appendingPathComponent("sha256-\(digest)-partial")
        let recentURL = blobsRoot.appendingPathComponent("sha256-\(recentDigest)-partial-1")
        let nonPartialURL = blobsRoot.appendingPathComponent("sha256-\(completeDigest)")
        try Data(repeating: 0xAA, count: 16_384).write(to: staleURL)
        try Data(repeating: 0xBB, count: 16_384).write(to: recentURL)
        try Data(repeating: 0xCC, count: 16_384).write(to: nonPartialURL)
        try FileManager.default.setAttributes([.modificationDate: staleDate], ofItemAtPath: staleURL.path)
        try FileManager.default.setAttributes([.modificationDate: recentDate], ofItemAtPath: recentURL.path)
        try FileManager.default.setAttributes([.modificationDate: staleDate], ofItemAtPath: nonPartialURL.path)

        let snapshot = LocalModelStorageInspector().inspect(homeDirectory: temporaryHome)
        XCTAssertTrue(snapshot.ollamaGraphIsComplete)
        let staleBlob = try XCTUnwrap(snapshot.orphanBlobs.first { $0.fileName == staleURL.lastPathComponent })
        let recentBlob = try XCTUnwrap(snapshot.orphanBlobs.first { $0.fileName == recentURL.lastPathComponent })
        let nonPartialBlob = try XCTUnwrap(snapshot.orphanBlobs.first { $0.fileName == nonPartialURL.lastPathComponent })

        XCTAssertEqual(
            LocalModelStorageInspector.evaluatePartialBlobEligibility(staleBlob, ollamaGraphIsComplete: true, now: now),
            .eligibleForTrash
        )
        XCTAssertEqual(
            LocalModelStorageInspector.evaluatePartialBlobEligibility(staleBlob, ollamaGraphIsComplete: false, now: now),
            .graphIncomplete
        )
        if case .tooRecent = LocalModelStorageInspector.evaluatePartialBlobEligibility(recentBlob, ollamaGraphIsComplete: true, now: now) {
            // expected
        } else {
            XCTFail("Recent partial blob (<24h) must not be eligible for trash")
        }
        XCTAssertEqual(
            LocalModelStorageInspector.evaluatePartialBlobEligibility(nonPartialBlob, ollamaGraphIsComplete: true, now: now),
            .notPartialDownload
        )

        // 1) Fail-closed when lsof probe is unavailable
        let unavailableService = TrashService(
            policy: SafePathPolicy(homeDirectory: temporaryHome),
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupActivityProbe: {
                AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: false, diagnostic: "lsof failed")
            },
            cleanupRecycler: { source in
                let dest = trashRoot.appendingPathComponent(source.lastPathComponent)
                try FileManager.default.moveItem(at: source, to: dest)
                return dest
            }
        )
        let unavailableOutcome = await unavailableService.trashOllamaPartialBlob(staleBlob, now: now)
        XCTAssertFalse(unavailableOutcome.succeeded)
        XCTAssertEqual(unavailableOutcome.failureKind, .activityProbeUnavailable)
        XCTAssertTrue(FileManager.default.fileExists(atPath: staleURL.path))

        // 2) Fail-closed when lsof reports file open by a running process
        let openService = TrashService(
            policy: SafePathPolicy(homeDirectory: temporaryHome),
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupActivityProbe: {
                AgentWorkspaceOpenFileProbe.Result(
                    records: [AgentWorkspaceOpenFile(processID: 999, commandName: "ollama", path: staleURL.resolvingSymlinksInPath().path)],
                    succeeded: true,
                    diagnostic: "ok"
                )
            },
            cleanupRecycler: { source in
                let dest = trashRoot.appendingPathComponent(source.lastPathComponent)
                try FileManager.default.moveItem(at: source, to: dest)
                return dest
            }
        )
        let openOutcome = await openService.trashOllamaPartialBlob(staleBlob, now: now)
        XCTAssertFalse(openOutcome.succeeded)
        XCTAssertEqual(openOutcome.failureKind, .activeFile)
        XCTAssertTrue(FileManager.default.fileExists(atPath: staleURL.path))

        // 3) Fail-closed on recent (<24h) partial blob and on identity drift
        let cleanService = TrashService(
            policy: SafePathPolicy(homeDirectory: temporaryHome),
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupActivityProbe: {
                AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "ok")
            },
            cleanupRecycler: { source in
                let dest = trashRoot.appendingPathComponent(source.lastPathComponent)
                try FileManager.default.moveItem(at: source, to: dest)
                return dest
            }
        )
        let recentOutcome = await cleanService.trashOllamaPartialBlob(recentBlob, now: now)
        XCTAssertFalse(recentOutcome.succeeded)
        XCTAssertTrue(FileManager.default.fileExists(atPath: recentURL.path))

        // 4) Succeeds for stale unused partial blob and supports ledger restore
        let candidate = CleanupCandidate(
            id: staleBlob.id,
            name: staleBlob.fileName,
            url: staleURL,
            kind: .appCache,
            allocatedBytes: staleBlob.allocatedBytes,
            modifiedAt: staleBlob.modifiedAt,
            isRecommended: false,
            detail: "partial",
            fileIdentity: staleBlob.fileIdentity
        )
        let ledgerRecord = CleanupExecutionRecord(candidates: [candidate], freeBytesBefore: 100_000, now: now)
        let successOutcome = await cleanService.trashOllamaPartialBlob(staleBlob, now: now)
        XCTAssertTrue(successOutcome.succeeded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staleURL.path))

        let completed = ledgerRecord.applying(
            outcomes: [successOutcome],
            trashDirectory: trashRoot,
            freeBytesAfter: 116_384,
            now: now
        )
        let completedItem = try XCTUnwrap(completed.items.first)
        XCTAssertEqual(completedItem.status, CleanupExecutionItemStatus.movedToTrash)
        let restoreService = CleanupRestoreService(homeDirectory: temporaryHome, trashDirectory: trashRoot)
        let restored = restoreService.restore(completedItem, now: now)
        XCTAssertEqual(restored.status, CleanupExecutionItemStatus.restored)
        XCTAssertTrue(FileManager.default.fileExists(atPath: staleURL.path))
    }

    func testPersistedLedgerRefreshesRunningRuntimeLocksAndKeepsConfiguredLocks() {
        let active = LocalModelStorageEntry(
            id: "ollama:deepseek-r1",
            source: .ollama,
            format: .ollamaManifest,
            displayName: "deepseek-r1",
            ollamaTag: "deepseek-r1",
            displayLocation: "~/.ollama/models/manifests/library/deepseek-r1",
            locationPath: nil,
            logicalBytes: 4_000,
            exclusiveBytes: 4_000,
            lockReasons: [
                LocalModelStorageLockReason(kind: .runningRuntime, detail: "stale"),
                LocalModelStorageLockReason(kind: .configuredInCleanNest, detail: "已在 CleanNest 本机 AI 模型短 ID 中配置")
            ]
        )
        let idle = LocalModelStorageEntry(
            id: "ollama:idle-model",
            source: .ollama,
            format: .ollamaManifest,
            displayName: "idle-model",
            ollamaTag: "idle-model",
            displayLocation: "~/.ollama/models/manifests/library/idle-model",
            locationPath: nil,
            logicalBytes: 2_000,
            exclusiveBytes: 2_000,
            lockReasons: [
                LocalModelStorageLockReason(kind: .runningRuntime, detail: "stale")
            ]
        )
        let stored = LocalModelStorageLedgerSnapshot(
            entries: [active, idle],
            totalPhysicalBytes: 6_000
        )
        let runtime = LocalModelRuntimeInstance(
            id: "ollama:11434",
            platform: .ollama,
            phase: .runningHealthy,
            modelIDs: ["deepseek-r1"],
            defaultModelID: "deepseek-r1",
            process: nil,
            listeners: [],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.platformAPI],
            diagnostic: "healthy"
        )
        let refreshed = stored.correlatingLiveRunningRuntimes(
            LocalModelRuntimeSnapshot(instances: [runtime], diagnostic: "ok"),
            homeDirectory: temporaryHome
        )

        let hot = refreshed.entries[0]
        XCTAssertTrue(hot.lockReasons.contains { $0.kind == .configuredInCleanNest })
        XCTAssertFalse(hot.lockReasons.contains { $0.detail == "stale" })
        XCTAssertTrue(hot.lockReasons.contains {
            $0.kind == .runningRuntime && $0.detail.contains("deepseek-r1")
        })
        XCTAssertEqual(hot.locationPath, nil)
        let cold = refreshed.entries[1]
        XCTAssertFalse(cold.lockReasons.contains { $0.kind == .runningRuntime })
        XCTAssertFalse(cold.isLocked)
        XCTAssertEqual(refreshed.totalPhysicalBytes, 6_000)
        XCTAssertEqual(refreshed.unlockedExclusiveBytes, 2_000)
    }

    func testIdleOllamaEntryBecomesLockedAndCannotBeRemovedWhileRunning() {
        let idle = ollamaEntry(tag: "deepseek-r1", locks: [], canRemove: true)
        XCTAssertTrue(idle.canRemoveWithOllamaCLI)
        let forced = idle.replacingLockReasons([
            LocalModelStorageLockReason(kind: .configuredInCleanNest, detail: "configured")
        ])
        XCTAssertTrue(forced.isLocked)
        XCTAssertFalse(forced.canRemoveWithOllamaCLI)

        let refreshed = LocalModelStorageLedgerSnapshot(
            entries: [idle],
            totalPhysicalBytes: 2_000
        ).correlatingLiveRunningRuntimes(
            ollamaRuntime(modelID: "deepseek-r1"),
            homeDirectory: temporaryHome
        )
        let locked = refreshed.entries[0]
        XCTAssertTrue(locked.lockReasons.contains { $0.kind == .runningRuntime })
        XCTAssertFalse(locked.canRemoveWithOllamaCLI)
    }

    func testRunningOllamaLockClearsAndRemovalIsAllowedAfterTheRuntimeStops() {
        let running = ollamaEntry(
            tag: "deepseek-r1",
            locks: [LocalModelStorageLockReason(kind: .runningRuntime, detail: "stale")],
            canRemove: false
        )
        let invalid = ollamaEntry(
            tag: "--help",
            locks: [LocalModelStorageLockReason(kind: .runningRuntime, detail: "stale")],
            canRemove: false
        )
        let stopped = LocalModelStorageLedgerSnapshot(
            entries: [running, invalid],
            totalPhysicalBytes: 4_000
        ).correlatingLiveRunningRuntimes(
            LocalModelRuntimeSnapshot(instances: [], diagnostic: "stopped"),
            homeDirectory: temporaryHome
        )
        XCTAssertFalse(stopped.entries[0].isLocked)
        XCTAssertTrue(stopped.entries[0].canRemoveWithOllamaCLI)
        XCTAssertFalse(stopped.entries[1].isLocked)
        XCTAssertFalse(stopped.entries[1].canRemoveWithOllamaCLI)

        let incomplete = LocalModelStorageLedgerSnapshot(
            entries: [running],
            ollamaGraphIsComplete: false,
            totalPhysicalBytes: 2_000
        ).correlatingLiveRunningRuntimes(
            LocalModelRuntimeSnapshot(instances: [], diagnostic: "stopped"),
            homeDirectory: temporaryHome
        )
        XCTAssertFalse(incomplete.entries[0].isLocked)
        XCTAssertFalse(incomplete.entries[0].canRemoveWithOllamaCLI)
    }

    private func ollamaEntry(
        tag: String?,
        locks: [LocalModelStorageLockReason],
        canRemove: Bool
    ) -> LocalModelStorageEntry {
        LocalModelStorageEntry(
            id: "ollama:\(tag ?? "untagged")",
            source: .ollama,
            format: .ollamaManifest,
            displayName: tag ?? "untagged",
            ollamaTag: tag,
            displayLocation: "~/.ollama/models/manifests/library/\(tag ?? "untagged")",
            locationPath: nil,
            logicalBytes: 2_000,
            exclusiveBytes: 2_000,
            lockReasons: locks,
            canRemoveWithOllamaCLI: canRemove
        )
    }

    private func ollamaRuntime(modelID: String) -> LocalModelRuntimeSnapshot {
        LocalModelRuntimeSnapshot(
            instances: [
                LocalModelRuntimeInstance(
                    id: "ollama:11434",
                    platform: .ollama,
                    phase: .runningHealthy,
                    modelIDs: [modelID],
                    defaultModelID: modelID,
                    process: nil,
                    listeners: [],
                    exposure: .localOnly,
                    localNetworkAddresses: [],
                    evidence: [.platformAPI],
                    diagnostic: "healthy"
                )
            ],
            diagnostic: "ok"
        )
    }
}
