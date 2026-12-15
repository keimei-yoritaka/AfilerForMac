import Foundation

/// 書庫の中を見ているときの居場所。
///
/// 一覧の取得そのものは `AfxArchive` が担う。`AfxCore` は
/// 「いまどこを見ているか」という状態だけを持ち、書庫の形式には立ち入らない。
public struct ArchiveContext: Sendable, Equatable {
    public let archiveURL: URL
    /// 書庫の中での位置。ルートは空文字。
    public var internalPath: String

    public init(archiveURL: URL, internalPath: String = "") {
        self.archiveURL = archiveURL
        self.internalPath = internalPath
    }

    public var isAtRoot: Bool { internalPath.isEmpty }

    public var displayPath: String {
        internalPath.isEmpty ? archiveURL.path : archiveURL.path + "/" + internalPath
    }

    /// 一段上。ルートなら nil（書庫を抜けるという意味）。
    public var parent: ArchiveContext? {
        guard !isAtRoot else { return nil }
        let up = (internalPath as NSString).deletingLastPathComponent
        return ArchiveContext(archiveURL: archiveURL, internalPath: up == "." ? "" : up)
    }
}
