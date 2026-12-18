import Darwin
import Foundation

public struct GUILaunchArgumentRejection: Equatable, Sendable {
    public enum MatchKind: String, Equatable, Sendable {
        case cliVerb
        case cliFlag
    }

    public let matchedToken: String
    public let matchKind: MatchKind
    public let exitCode: Int32
    public let stderrMessage: String

    public init(
        matchedToken: String,
        matchKind: MatchKind,
        exitCode: Int32 = GUILaunchArgumentGuard.usageExitCode,
        stderrMessage: String
    ) {
        self.matchedToken = matchedToken
        self.matchKind = matchKind
        self.exitCode = exitCode
        self.stderrMessage = stderrMessage
    }
}

public enum GUILaunchArgumentDecision: Equatable, Sendable {
    case allow
    case reject(GUILaunchArgumentRejection)
}

/// Pure, side-effect-free pre-AppKit guard that rejects accidental CLI invocations
/// against the GUI executable (`CleanNest.app/Contents/MacOS/CleanNest`) before
/// SwiftUI/NSApplication initializes the GUI run loop.
public enum GUILaunchArgumentGuard {
    public static let usageExitCode: Int32 = EX_USAGE
    public static let cliExecutablePath = "/Applications/CleanNest.app/Contents/Helpers/cleannest"

    public static let cliVerbs: Set<String> = CleanNestCLIParser.supportedVerbs

    public static let cliFlags: Set<String> = [
        "--help",
        "-h",
        "--version",
        "-v",
        "--json",
        "--fast"
    ]

    public static let knownGUIFlags: Set<String> = [
        "--menubar-only"
    ]

    public static func evaluate(arguments: [String]) -> GUILaunchArgumentDecision {
        guard arguments.count > 1 else {
            return .allow
        }

        let rawArgs = Array(arguments.dropFirst())
        var hasKnownGUIFlag = false
        var firstCLIFlagMatch: (index: Int, token: String)?
        var firstPositionalArgument: (index: Int, token: String)?
        var optionsTerminated = false

        var index = 0
        while index < rawArgs.count {
            let arg = rawArgs[index]

            if optionsTerminated {
                index += 1
                continue
            }

            if arg == "--" {
                optionsTerminated = true
                index += 1
                continue
            }

            // macOS LaunchServices process serial number marker takes no value.
            if arg.hasPrefix("-psn_") {
                index += 1
                continue
            }

            // Known GUI boolean flags take no value and indicate an intentional GUI launch.
            if knownGUIFlags.contains(arg) {
                hasKnownGUIFlag = true
                index += 1
                continue
            }

            if cliFlags.contains(arg) {
                if firstCLIFlagMatch == nil {
                    firstCLIFlagMatch = (index, arg)
                }
                index += 1
                continue
            }

            // Unknown double-dash options (--*) skip only themselves so CLI verbs placed
            // after unknown flags (e.g. `--dry-run scan`, `--quiet status`) are still rejected.
            if arg.hasPrefix("--") {
                index += 1
                continue
            }

            // AppKit/Cocoa NSUserDefaults arguments (-AppleLanguages <val>, -AppleLocale <val>,
            // -NSDocumentRevisionsDebugMode <val>, -NS* <val>) use single-dash keys that may
            // carry a following non-flag value; consume that value so it is never mistaken for
            // a positional CLI verb.
            if arg.hasPrefix("-") && arg.count > 1 {
                if !arg.contains("="),
                   index + 1 < rawArgs.count,
                   !rawArgs[index + 1].hasPrefix("-") {
                    index += 2
                } else {
                    index += 1
                }
                continue
            }

            if firstPositionalArgument == nil {
                firstPositionalArgument = (index, arg)
            }
            index += 1
        }

        let verbMatch: (index: Int, token: String)?
        if !hasKnownGUIFlag,
           let positional = firstPositionalArgument,
           cliVerbs.contains(positional.token) {
            verbMatch = positional
        } else {
            verbMatch = nil
        }

        switch (verbMatch, firstCLIFlagMatch) {
        case let (verb?, flag?):
            if verb.index <= flag.index {
                return .reject(makeRejection(token: verb.token, kind: .cliVerb))
            }
            return .reject(makeRejection(token: flag.token, kind: .cliFlag))
        case let (verb?, nil):
            return .reject(makeRejection(token: verb.token, kind: .cliVerb))
        case let (nil, flag?):
            return .reject(makeRejection(token: flag.token, kind: .cliFlag))
        case (nil, nil):
            return .allow
        }
    }

    public static func stderrMessage(for matchedToken: String) -> String {
        """
        Error: CleanNest.app/Contents/MacOS/CleanNest is the GUI application binary and does not accept CLI argument '\(matchedToken)'.
        Use the read-only CLI binary instead:
          \(cliExecutablePath)
        Examples:
          \(cliExecutablePath) status --json
          \(cliExecutablePath) --help
        """ + "\n"
    }

    private static func makeRejection(
        token: String,
        kind: GUILaunchArgumentRejection.MatchKind
    ) -> GUILaunchArgumentRejection {
        GUILaunchArgumentRejection(
            matchedToken: token,
            matchKind: kind,
            exitCode: usageExitCode,
            stderrMessage: stderrMessage(for: token)
        )
    }
}
