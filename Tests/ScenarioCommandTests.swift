import Foundation

@main
enum ScenarioCommandTests {
    @MainActor
    static func main() async throws {
        let path = CommandLine.arguments[1]
        var ready = false
        var lines = [String]()
        guard let commands = ScenarioCommands(path: path, ready: { ready = true }, receive: { lines.append($0) }),
              let file = FileHandle(forWritingAtPath: path) else { fatalError("Cannot watch the command file") }
        defer {
            try? file.close()
            withExtendedLifetime(commands) {}
        }
        func expect(_ wanted: [String]) async throws {
            for _ in 0..<500 {
                if ready, lines.count >= wanted.count { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            precondition(ready && lines == wanted, "Got \(lines) for \(wanted)")
        }

        // The file already exists before the registration callback runs. A command prefix can
        // itself be executable, so send it with another complete line and wait for that line.
        try file.write(contentsOf: Data("weft://open\nweft://action/newTab".utf8))
        try await expect(["weft://open"])
        let query = "weft://commandbar?query=查找"
        try file.write(contentsOf: Data("InSpace\n\n".utf8) + Data(query.utf8.dropLast()))
        let first = ["weft://open", "weft://action/newTabInSpace"]
        try await expect(first)
        try file.write(contentsOf: Data(query.utf8.suffix(1)) + Data("\nweft://dismiss\n".utf8))
        try await expect(first + [query, "weft://dismiss"])
        print("Scenario commands: initial write, fragments, UTF-8 and multiple commands passed")
    }
}
