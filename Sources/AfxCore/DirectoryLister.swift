import Foundation

/// ディレクトリ列挙。I/O のみを担当し、状態を持たない。
public enum DirectoryLister {
    static let resourceKeys: [URLResourceKey] = [
        .nameKey, .isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey, .isPackageKey,
        .fileSizeKey, .totalFileAllocatedSizeKey, .contentModificationDateKey,
    ]

    private static let resourceKeySet = Set(resourceKeys)

    public static func list(at directory: URL, showHidden: Bool) throws -> [FileEntry] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: resourceKeys,
            options: []
        )

        var out: [FileEntry] = []
        out.reserveCapacity(urls.count)
        for url in urls {
            guard let entry = makeEntry(url) else { continue }
            if !showHidden && entry.isHidden { continue }
            out.append(entry)
        }
        return out
    }

    static func makeEntry(_ url: URL) -> FileEntry? {
        // 個々のファイルで失敗しても一覧全体を落とさない（壊れた symlink 等）
        let values = try? url.resourceValues(forKeys: resourceKeySet)

        // macOS は HFS+ 由来の NFD と NFC が混在するため、表示・比較の前に必ず正規化する。
        let rawName = values?.name ?? url.lastPathComponent
        let name = rawName.precomposedStringWithCanonicalMapping

        return FileEntry(
            isParent: false,
            url: url,
            name: name,
            isDirectory: values?.isDirectory ?? false,
            isSymlink: values?.isSymbolicLink ?? false,
            isHidden: values?.isHidden ?? name.hasPrefix("."),
            isPackage: values?.isPackage ?? false,
            size: Int64(values?.fileSize ?? 0),
            allocatedSize: Int64(values?.totalFileAllocatedSize ?? 0),
            modificationDate: values?.contentModificationDate ?? .distantPast
        )
    }
}
