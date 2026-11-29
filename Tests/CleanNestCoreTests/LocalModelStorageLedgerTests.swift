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
}
