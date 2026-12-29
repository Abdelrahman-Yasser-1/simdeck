import Foundation
import SimDeckCommandLine

// simdeckctl: SimDeck's actions from Terminal. All the work is in SimDeckCommandLine.
let result = await SimDeckCLI.live().run(Array(CommandLine.arguments.dropFirst()))
if !result.stdout.isEmpty {
    FileHandle.standardOutput.write(Data(result.stdout.utf8))
}
if !result.stderr.isEmpty {
    FileHandle.standardError.write(Data(result.stderr.utf8))
}
exit(result.exitCode)
