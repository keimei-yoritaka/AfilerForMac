import Foundation

/// ファイルの分割と結合（あふw の `s-W`）。
///
/// 巨大なファイルも扱えるよう、全部をメモリに載せずに少しずつ読み書きする。
public enum FileSplitter {

    public struct Failure: Error, CustomStringConvertible {
        public let message: String
        public var description: String { message }
    }

    /// 一度に読み書きする量
    private static let bufferSize = 4 * 1024 * 1024

    /// よく使う分割サイズ
    public static let presets: [(label: String, bytes: Int64)] = [
        ("1 MB", 1 << 20),
        ("10 MB", 10 << 20),
        ("100 MB", 100 << 20),
        ("700 MB（CD）", 700 << 20),
        ("1 GB", 1 << 30),
        ("4 GB（FAT32 の上限手前）", 4_000_000_000),
    ]

    /// `name.ext` を `name.ext.001` `name.ext.002` … に分ける。
    /// - Returns: 作ったファイル
    @discardableResult
    public static func split(_ source: URL, chunkSize: Int64, into directory: URL) throws -> [URL] {
        guard chunkSize > 0 else { throw Failure(message: "分割サイズが不正です") }

        let handle = try FileHandle(forReadingFrom: source)
        defer { try? handle.close() }

        var outputs: [URL] = []
        var index = 1
        var written: Int64 = 0
        var current: FileHandle?

        func closeCurrent() {
            try? current?.close()
            current = nil
        }
        defer { closeCurrent() }

        while true {
            let wanted = min(Int64(bufferSize), chunkSize - written)
            let data = try handle.read(upToCount: Int(wanted)) ?? Data()
            if data.isEmpty { break }

            if current == nil {
                let url = directory.appendingPathComponent(
                    String(format: "%@.%03d", source.lastPathComponent, index))
                guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
                    throw Failure(message: "作成できません: \(url.lastPathComponent)")
                }
                current = try FileHandle(forWritingTo: url)
                outputs.append(url)
            }
            try current?.write(contentsOf: data)
            written += Int64(data.count)

            if written >= chunkSize {
                closeCurrent()
                written = 0
                index += 1
            }
        }

        guard !outputs.isEmpty else { throw Failure(message: "中身が空です") }
        return outputs
    }

    /// `name.ext.001` を渡すと、続きの連番をすべて繋いで `name.ext` に戻す。
    @discardableResult
    public static func join(from first: URL, into directory: URL) throws -> URL {
        let name = first.lastPathComponent
        guard let dot = name.lastIndex(of: "."),
              Int(name[name.index(after: dot)...]) != nil else {
            throw Failure(message: "『\(name)』は連番の 1 つ目ではありません（.001 などを選んでください）")
        }
        let baseName = String(name[name.startIndex..<dot])
        let sourceDirectory = first.deletingLastPathComponent()

        // 連番を欠けるまで集める。途中が抜けていたら結合しない。
        var parts: [URL] = []
        var index = 1
        while true {
            let url = sourceDirectory.appendingPathComponent(
                String(format: "%@.%03d", baseName, index))
            guard FileManager.default.fileExists(atPath: url.path) else { break }
            parts.append(url)
            index += 1
        }
        guard !parts.isEmpty else { throw Failure(message: "連番が見つかりません") }

        let destination = directory.appendingPathComponent(baseName)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw Failure(message: "『\(baseName)』は既にあります")
        }
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw Failure(message: "作成できません: \(baseName)")
        }

        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        for part in parts {
            let input = try FileHandle(forReadingFrom: part)
            defer { try? input.close() }
            while let data = try input.read(upToCount: bufferSize), !data.isEmpty {
                try output.write(contentsOf: data)
            }
        }
        return destination
    }
}
