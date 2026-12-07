import Foundation
import XCTest
@testable import CleanNestCore

final class PrivacyPathDenylistTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-PrivacyDenylist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    func testDeniesDotEnvFamilyAndCaseVariants() {
        let deniedPaths = [
            "/Users/alice/project/.env",
            "/Users/alice/project/.env.local",
            "/Users/alice/project/.env.production",
            "/Users/alice/project/.envrc",
            "/Users/alice/project/.ENV",
            "/Users/alice/project/.Env.Staging",
            "/Users/alice/.env/config.json"
        ]
        for path in deniedPaths {
            XCTAssertTrue(
                PrivacyPathDenylist.isDenied(URL(fileURLWithPath: path)),
                "Expected denied for \(path)"
            )
        }
    }

    func testDeniesSecretDirectoriesAndCaseVariants() {
        let deniedPaths = [
            "/Users/alice/.secrets",
            "/Users/alice/.secrets/api.json",
            "/Users/alice/.SECRETS/key.pem",
            "/Users/alice/.ssh/id_ed25519",
            "/Users/alice/.SSH/config",
            "/Users/alice/.gnupg/secring.gpg",
            "/Users/alice/.GnuPG/private-keys-v1.d/key",
            "/Users/alice/.aws/credentials",
            "/Users/alice/.AWS/config"
        ]
        for path in deniedPaths {
            XCTAssertTrue(
                PrivacyPathDenylist.isDenied(URL(fileURLWithPath: path)),
                "Expected denied for \(path)"
            )
        }
    }

    func testDeniesVaultComponentsCaseInsensitively() {
        let deniedPaths = [
            "/Users/alice/Vault/notes.md",
            "/Users/alice/my-vault-data/index.db",
            "/Users/alice/Documents/PersonalVAULT/entry.txt",
            "/Users/alice/obsidian-vault"
        ]
        for path in deniedPaths {
            XCTAssertTrue(
                PrivacyPathDenylist.isDenied(URL(fileURLWithPath: path)),
                "Expected denied for \(path)"
            )
        }
    }

    func testDeniesSymlinksResolvingIntoDeniedPaths() throws {
        let sshDir = tempRoot.appendingPathComponent(".ssh", isDirectory: true)
        let vaultDir = tempRoot.appendingPathComponent("My-Vault-Data", isDirectory: true)
        try FileManager.default.createDirectory(at: sshDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: vaultDir, withIntermediateDirectories: true)

        let sshKey = sshDir.appendingPathComponent("id_rsa")
        let envFile = tempRoot.appendingPathComponent(".env.local")
        let vaultNote = vaultDir.appendingPathComponent("secret.md")
        try Data("placeholder".utf8).write(to: sshKey)
        try Data("placeholder".utf8).write(to: envFile)
        try Data("placeholder".utf8).write(to: vaultNote)

        let linkToSSH = tempRoot.appendingPathComponent("innocent-ssh.txt")
        let linkToEnv = tempRoot.appendingPathComponent("innocent-env.txt")
        let linkToVault = tempRoot.appendingPathComponent("innocent-vault.md")
        let danglingLinkToSecrets = tempRoot.appendingPathComponent("innocent-dangling.txt")

        try FileManager.default.createSymbolicLink(at: linkToSSH, withDestinationURL: sshKey)
        try FileManager.default.createSymbolicLink(at: linkToEnv, withDestinationURL: envFile)
        try FileManager.default.createSymbolicLink(at: linkToVault, withDestinationURL: vaultNote)
        try FileManager.default.createSymbolicLink(
            at: danglingLinkToSecrets,
            withDestinationURL: tempRoot.appendingPathComponent(".secrets/missing.txt")
        )

        XCTAssertTrue(PrivacyPathDenylist.isDenied(linkToSSH))
        XCTAssertTrue(PrivacyPathDenylist.isDenied(linkToEnv))
        XCTAssertTrue(PrivacyPathDenylist.isDenied(linkToVault))
        XCTAssertTrue(PrivacyPathDenylist.isDenied(danglingLinkToSecrets))
    }

    func testDeniesLexicallyDeniedSymlinkPointingToBenignTarget() throws {
        let benignFile = tempRoot.appendingPathComponent("readme.md")
        try Data("hello".utf8).write(to: benignFile)

        let envLink = tempRoot.appendingPathComponent(".env")
        try FileManager.default.createSymbolicLink(at: envLink, withDestinationURL: benignFile)

        XCTAssertTrue(PrivacyPathDenylist.isDenied(envLink))
    }

    func testDeniesSymlinkParentTraversalIntoDeniedDirectory() throws {
        // P1-1 regression: `/safe/link/../id_rsa` where `link -> <tmp>/.ssh/sub`
        // must NOT be lexically collapsed to `/safe/id_rsa`.
        let sshSubDir = tempRoot.appendingPathComponent(".ssh/sub", isDirectory: true)
        let safeDir = tempRoot.appendingPathComponent("safe", isDirectory: true)
        try FileManager.default.createDirectory(at: sshSubDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: safeDir, withIntermediateDirectories: true)

        let sshKey = tempRoot.appendingPathComponent(".ssh/id_rsa")
        try Data("placeholder".utf8).write(to: sshKey)

        let link = safeDir.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: sshSubDir)

        let traversalURL = URL(fileURLWithPath: "\(safeDir.path)/link/../id_rsa")
        XCTAssertTrue(PrivacyPathDenylist.isDenied(traversalURL))
    }

    func testDeniesBrokenIntermediateDirectorySymlinkAndMultiHopDanglingSymlinks() throws {
        // (b) Intermediate broken directory symlink `<broken-dir-link>/SKILL.md` -> `.secrets/nonexistent`
        let brokenDirLink = tempRoot.appendingPathComponent("broken-dir-link")
        try FileManager.default.createSymbolicLink(
            at: brokenDirLink,
            withDestinationURL: tempRoot.appendingPathComponent(".secrets/nonexistent")
        )
        let nestedUnderBroken = brokenDirLink.appendingPathComponent("SKILL.md")
        XCTAssertTrue(PrivacyPathDenylist.isDenied(nestedUnderBroken))

        // (c) Two-hop dangling symlink: `link1 -> link2 -> my-vault/missing`
        let link2 = tempRoot.appendingPathComponent("link2")
        let link1 = tempRoot.appendingPathComponent("link1")
        try FileManager.default.createSymbolicLink(
            at: link2,
            withDestinationURL: tempRoot.appendingPathComponent("my-vault/missing")
        )
        try FileManager.default.createSymbolicLink(at: link1, withDestinationURL: link2)
        XCTAssertTrue(PrivacyPathDenylist.isDenied(link1))
    }

    func testFailsClosedOnSymlinkCycle() throws {
        // (d) Symlink cycle (`a -> b`, `b -> a`) must fail closed and return `true`.
        let linkA = tempRoot.appendingPathComponent("cycle-a")
        let linkB = tempRoot.appendingPathComponent("cycle-b")
        try FileManager.default.createSymbolicLink(at: linkA, withDestinationURL: linkB)
        try FileManager.default.createSymbolicLink(at: linkB, withDestinationURL: linkA)

        XCTAssertTrue(PrivacyPathDenylist.isDenied(linkA))
        XCTAssertTrue(PrivacyPathDenylist.isDenied(linkA.appendingPathComponent("child.md")))
    }

    func testAllowsBenignPathsIncludingDotDirsAndVenv() throws {
        let benignPaths = [
            "/Users/alice/Documents/notes.md",
            "/Users/alice/.claude/CLAUDE.md",
            "/Users/alice/.codex/AGENTS.md",
            "/Users/alice/.gemini/GEMINI.md",
            "/Users/alice/.agents/skills/demo/SKILL.md",
            "/Users/alice/project/.venv/bin/python3",
            "/Users/alice/.rbenv/shims/ruby",
            "/Users/alice/Library/LaunchAgents/com.example.agent.plist",
            "/Users/alice/Workspace/env-helper/README.md"
        ]
        for path in benignPaths {
            XCTAssertFalse(
                PrivacyPathDenylist.isDenied(URL(fileURLWithPath: path)),
                "Expected allowed for \(path)"
            )
        }

        let benignTarget = tempRoot.appendingPathComponent("skill/SKILL.md")
        try FileManager.default.createDirectory(at: benignTarget.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("# skill\n".utf8).write(to: benignTarget)
        let benignLink = tempRoot.appendingPathComponent("linked-skill")
        try FileManager.default.createSymbolicLink(at: benignLink, withDestinationURL: benignTarget.deletingLastPathComponent())

        XCTAssertFalse(PrivacyPathDenylist.isDenied(benignLink.appendingPathComponent("SKILL.md")))
    }
}
