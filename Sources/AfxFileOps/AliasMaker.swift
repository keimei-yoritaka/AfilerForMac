import Foundation

/// Finder のエイリアスを作る。
///
/// **シンボリックリンクではない。** シンボリックリンクは元を移動すると切れるが、
/// エイリアスは移動先を追いかける。Finder の「エイリアスを作成」と同じものを作りたいので、
/// ブックマークデータ（`.suitableForBookmarkFile`）を書き出す方式にしている。
public enum AliasMaker {

    public enum Failure: Error, CustomStringConvertible {
        case sourceMissing(URL)
        case cannotWrite(URL, String)

        public var description: String {
            switch self {
            case .sourceMissing(let url): "元が見つかりません: \(url.lastPathComponent)"
            case .cannotWrite(let url, let why): "\(url.lastPathComponent) を作れません: \(why)"
            }
        }
    }

    /// `destinationDirectory` に `source` のエイリアスを作る。
    /// 同名があれば `UniqueName` で避ける（既存を壊さない）。
    /// - Returns: 作ったエイリアスファイルの URL
    @discardableResult
    public static func make(for source: URL, in destinationDirectory: URL) throws -> URL {
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw Failure.sourceMissing(source)
        }
        var alias = destinationDirectory.appendingPathComponent(source.lastPathComponent)
        if FileManager.default.fileExists(atPath: alias.path) {
            alias = UniqueName.make(for: alias)
        }
        do {
            let bookmark = try source.bookmarkData(
                options: .suitableForBookmarkFile,
                includingResourceValuesForKeys: nil, relativeTo: nil)
            try URL.writeBookmarkData(bookmark, to: alias)
        } catch {
            throw Failure.cannotWrite(alias, error.localizedDescription)
        }
        return alias
    }

    /// エイリアスを辿った先。エイリアスでなければ nil。
    public static func resolve(_ alias: URL) -> URL? {
        try? URL(resolvingAliasFileAt: alias, options: [.withoutUI, .withoutMounting])
    }
}
