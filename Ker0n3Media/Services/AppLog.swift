import Foundation

@MainActor
final class AppLog: ObservableObject {
    static let shared = AppLog()
    @Published private(set) var lines: [String] = []
    private let maxLines = 800

    func log(_ message: String, file: String = #fileID, function: String = #function) {
        let ts = Self.ts.string(from: Date())
        let short = (file.split(separator: "/").last ?? Substring(file)).replacingOccurrences(of: ".swift", with: "")
        let line = "[\(ts)] [\(short)] \(message)"
        lines.append(line)
        if lines.count > maxLines { lines.removeFirst(lines.count - maxLines) }
        print(line)
    }

    func clear() { lines.removeAll() }

    func exportText() -> String {
        let header = "Ker0n3 Media iOS log\nFecha: \(Date())\n---\n"
        return header + lines.joined(separator: "\n")
    }

    private static let ts: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}

func appLog(_ message: String, file: String = #fileID, function: String = #function) {
    Task { @MainActor in AppLog.shared.log(message, file: file, function: function) }
}
