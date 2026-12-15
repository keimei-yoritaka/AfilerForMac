import AfxArchive
import AfxCore
import Foundation

/// 書庫の中身を一覧として扱えるように橋渡しする。
///
/// 一度読んだ書庫の目録は覚えておく。階層を降りるたびに `tar -tvf` を
/// 走らせ直すと目に見えて遅くなるため。
@MainActor
final class ArchiveBrowser {

    private var cache: [URL: [ArchiveItem]] = [:]

    func items(of archive: URL) async throws -> [ArchiveItem] {
        if let cached = cache[archive] { return cached }
        let items = try await ArchiveTool.list(archive)
        cache[archive] = items
        return items
    }

    func forget(_ archive: URL) { cache.removeValue(forKey: archive) }

    /// その階層に見えるものを `FileEntry` に変換する。
    ///
    /// `url` は書庫の中を指す**実在しないパス**になる。表示と、書庫からの取り出しに使うだけで、
    /// 実ファイル操作には渡さない（呼ぶ側が `isInArchive` で弾く）。
    func entries(at context: ArchiveContext, from items: [ArchiveItem]) -> [FileEntry] {
        ArchiveListing.children(of: context.internalPath, in: items).map { item in
            FileEntry(
                isParent: false,
                url: context.archiveURL.appendingPathComponent(item.path),
                name: item.name.precomposedStringWithCanonicalMapping,
                isDirectory: item.isDirectory,
                isSymlink: false,
                isHidden: item.name.hasPrefix("."),
                isPackage: false,
                size: item.size,
                allocatedSize: item.size,
                modificationDate: item.modificationDate ?? .distantPast)
        }
    }

    /// 書庫の中の相対パスに戻す
    func internalPath(of entry: FileEntry, in context: ArchiveContext) -> String {
        let prefix = context.archiveURL.path + "/"
        guard entry.url.path.hasPrefix(prefix) else { return entry.name }
        return String(entry.url.path.dropFirst(prefix.count))
    }
}
