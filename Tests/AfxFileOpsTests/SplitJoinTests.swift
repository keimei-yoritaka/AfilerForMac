import Foundation
import Testing
@testable import AfxFileOps

@Suite("ファイルの分割と結合")
struct SplitJoinTests {

    private func sandbox() throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxSplit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 中身が入れ替わっていないと分かるよう、位置ごとに違うバイトを入れる
    private func makeData(_ size: Int) -> Data {
        Data((0..<size).map { UInt8($0 % 251) })
    }

    @Test("割り切れるサイズで分ける")
    func splitEvenly() throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let source = box.appendingPathComponent("big.bin")
        try makeData(3000).write(to: source)

        let parts = try FileSplitter.split(source, chunkSize: 1000, into: box)
        #expect(parts.map(\.lastPathComponent) == ["big.bin.001", "big.bin.002", "big.bin.003"])
        for part in parts {
            #expect(try Data(contentsOf: part).count == 1000)
        }
    }

    @Test("割り切れないときは最後が半端になる")
    func splitWithRemainder() throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let source = box.appendingPathComponent("big.bin")
        try makeData(2500).write(to: source)

        let parts = try FileSplitter.split(source, chunkSize: 1000, into: box)
        #expect(parts.count == 3)
        #expect(try Data(contentsOf: parts[2]).count == 500)
    }

    @Test("分割して結合すると元に戻る")
    func roundTrip() throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let source = box.appendingPathComponent("big.bin")
        let original = makeData(12_345)
        try original.write(to: source)

        let parts = try FileSplitter.split(source, chunkSize: 4096, into: box)
        #expect(parts.count == 4)

        // 元を消してから結合する（上書き扱いにならないように）
        try FileManager.default.removeItem(at: source)
        let joined = try FileSplitter.join(from: parts[0], into: box)

        #expect(joined.lastPathComponent == "big.bin")
        #expect(try Data(contentsOf: joined) == original, "中身が変わっている")
    }

    @Test("拡張子つきの名前でも戻る")
    func keepsFullName() throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let source = box.appendingPathComponent("報告書 v2.tar.gz")
        try makeData(500).write(to: source)

        let parts = try FileSplitter.split(source, chunkSize: 200, into: box)
        #expect(parts[0].lastPathComponent == "報告書 v2.tar.gz.001")

        try FileManager.default.removeItem(at: source)
        let joined = try FileSplitter.join(from: parts[0], into: box)
        #expect(joined.lastPathComponent == "報告書 v2.tar.gz")
    }

    @Test("連番でないファイルを渡したら断る")
    func rejectsNonNumbered() throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let file = box.appendingPathComponent("plain.txt")
        try Data("x".utf8).write(to: file)

        #expect(throws: FileSplitter.Failure.self) {
            try FileSplitter.join(from: file, into: box)
        }
    }

    @Test("結合先が既にあるなら上書きしない")
    func doesNotOverwrite() throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let source = box.appendingPathComponent("big.bin")
        try makeData(300).write(to: source)
        let parts = try FileSplitter.split(source, chunkSize: 100, into: box)

        // 元を残したまま結合しようとする
        #expect(throws: FileSplitter.Failure.self) {
            try FileSplitter.join(from: parts[0], into: box)
        }
    }

    @Test("途中の連番が欠けていたらそこで止める")
    func stopsAtGap() throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let source = box.appendingPathComponent("big.bin")
        try makeData(300).write(to: source)
        let parts = try FileSplitter.split(source, chunkSize: 100, into: box)
        try FileManager.default.removeItem(at: source)
        try FileManager.default.removeItem(at: parts[1])   // .002 を消す

        let joined = try FileSplitter.join(from: parts[0], into: box)
        // .001 だけで作られる（欠けた先は繋がない）
        #expect(try Data(contentsOf: joined).count == 100)
    }

    @Test("分割サイズが 0 以下なら断る")
    func rejectsBadChunkSize() throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let source = box.appendingPathComponent("big.bin")
        try makeData(100).write(to: source)
        #expect(throws: FileSplitter.Failure.self) {
            try FileSplitter.split(source, chunkSize: 0, into: box)
        }
    }
}
