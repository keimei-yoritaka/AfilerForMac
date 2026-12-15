import Foundation

public enum UniqueName {
    /// 既存と衝突しない名前を作る。Finder と同じく「名前 2.txt」「名前 3.txt」と増やす。
    public static func make(for url: URL) -> URL {
        guard FileManager.default.fileExists(atPath: url.path) else { return url }

        let directory = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent

        var index = 2
        while index < 10_000 {
            let name = ext.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(ext)"
            let candidate = directory.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
        // ここまで来ることはまずないが、最後の手段
        return directory.appendingPathComponent("\(stem) \(UUID().uuidString)")
    }
}
