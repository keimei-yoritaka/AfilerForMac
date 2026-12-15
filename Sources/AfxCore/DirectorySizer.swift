import Foundation

/// サイズを測った結果。
public struct SizeTotals: Sendable, Equatable {
    /// ファイルの中身の大きさの合計
    public var logical: Int64 = 0
    /// ディスク上の占有の合計。リソースフォークやメタデータも含む
    public var onDisk: Int64 = 0
    public var files: Int = 0
    public var directories: Int = 0
    /// 途中で打ち切った（数字は不完全）
    public var cancelled = false

    public init() {}
}

/// 指定されたものの大きさを測る。ディレクトリは中まで数える。
///
/// 一覧に出ている `FileEntry.size` は列挙したときの値で、**ディレクトリは中を数えていない**。
/// `I` / `s-I` はそこを知りたい操作なので、ここで改めて歩いて数える。
///
/// ディスク上のサイズは `.totalFileAllocatedSizeKey`（`st_blocks` 相当に
/// リソースフォークとメタデータを足したもの）を使う。**論理サイズより小さくなることがある**
/// — APFS のクローン・圧縮・小さなファイルのインライン格納があるため。
/// 「必ずブロック単位に切り上がる」と思って比較してはいけない。
public enum DirectorySizer {

    /// - Parameter isCancelled: true を返したら数え終わっていなくても切り上げる。
    ///   巨大なツリーで固まらせないため、呼ぶ側が `Task.isCancelled` を渡す。
    public static func measure(
        _ urls: [URL],
        isCancelled: () -> Bool = { false }
    ) -> SizeTotals {
        var totals = SizeTotals()
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .fileSizeKey, .totalFileAllocatedSizeKey,
        ]

        func count(_ url: URL) {
            guard let values = try? url.resourceValues(forKeys: keys) else { return }
            if values.isDirectory == true {
                totals.directories += 1
                return
            }
            totals.files += 1
            totals.logical += Int64(values.fileSize ?? 0)
            totals.onDisk += Int64(values.totalFileAllocatedSize ?? 0)
        }

        for url in urls {
            if isCancelled() { totals.cancelled = true; break }

            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory
            guard isDirectory == true else {
                count(url)
                continue
            }

            // 起点のディレクトリ自身を 1 つ数えてから中へ入る。
            // 列挙子は起点そのものを返さないので、二重には数えられない。
            totals.directories += 1
            // シンボリックリンクは辿らない（列挙子の既定）。
            // 辿ると輪をつくって永久に歩き続けることがある。
            guard let walker = FileManager.default.enumerator(
                at: url, includingPropertiesForKeys: Array(keys)) else { continue }

            for case let child as URL in walker {
                if isCancelled() { totals.cancelled = true; break }
                count(child)
            }
            if totals.cancelled { break }
        }
        return totals
    }
}
