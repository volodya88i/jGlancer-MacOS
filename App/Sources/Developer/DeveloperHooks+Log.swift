import Foundation

extension DeveloperHooks {
    /// A check's line on standard error and, with `-JGLogFile <file>`, added to that file (an app launched by `open`
    /// has no standard error to read).
    static func log(_ line: String) {
        let data = Data((line + "\n").utf8)
        FileHandle.standardError.write(data)
        guard let path = defaults.string(forKey: "JGLogFile") else { return }
        let url = URL(fileURLWithPath: path)
        if let file = try? FileHandle(forWritingTo: url) {
            file.seekToEndOfFile()
            file.write(data)
            try? file.close()
        } else {
            try? data.write(to: url)
        }
    }
}
