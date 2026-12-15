import Foundation
@testable import AfxFileOps

/// テスト用の一時ディレクトリ。
struct Sandbox {
    let root: URL

    init() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxFileOpsTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    func dir(_ path: String) throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    func file(_ path: String, contents: String = "x") throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }

    func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)
    }

    func read(_ path: String) -> String? {
        try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func names(in path: String) -> [String] {
        let url = path.isEmpty ? root : root.appendingPathComponent(path)
        let list = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        return list.sorted()
    }
}

/// 衝突には常に同じ答えを返す、テスト用の UI。
final class StubUI: FileOperationUI, @unchecked Sendable {
    private let response: ConflictResponse
    private(set) var conflictCount = 0
    private(set) var lastProgress: OperationProgress?

    init(_ choice: ConflictChoice = .skip, applyToAll: Bool = false) {
        response = ConflictResponse(choice: choice, applyToAll: applyToAll)
    }

    func report(progress: OperationProgress) async { lastProgress = progress }

    func resolveConflict(source: URL, destination: URL) async -> ConflictResponse {
        conflictCount += 1
        return response
    }
}
