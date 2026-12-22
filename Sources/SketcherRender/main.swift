import Foundation
import SketcherCore

// `sketcher-render`: see `RenderCommand` for what it does and `RenderCommand.usage` for the flags.

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    let command = try RenderCommand.parse(arguments)
    let png = try command.render()
    if command.output == "-" {
        FileHandle.standardOutput.write(png)
    } else {
        try png.write(to: URL(filePath: command.output), options: .atomic)
        print(command.output)
    }
} catch let failure as RenderCommand.Failure {
    let isHelp = failure.description == RenderCommand.usage
    FileHandle.standardError.write(Data((failure.description + "\n").utf8))
    exit(isHelp ? 0 : 1)
} catch {
    FileHandle.standardError.write(Data("sketcher-render: \(error.localizedDescription)\n".utf8))
    exit(1)
}
