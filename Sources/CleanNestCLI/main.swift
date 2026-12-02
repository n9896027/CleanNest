import Darwin
import Foundation
import CleanNestCore

@main
struct CleanNestCLIMain {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let result = await CleanNestCLIRunner.live().run(arguments: arguments)
        if !result.stdout.isEmpty {
            FileHandle.standardOutput.write(Data(result.stdout.utf8))
        }
        if !result.stderr.isEmpty {
            FileHandle.standardError.write(Data(result.stderr.utf8))
        }
        Darwin.exit(result.exitCode)
    }
}
