import Foundation

/// ドラッグ中に相手側が申し出ている操作。
///
/// AppKit の `NSDragOperation` のうち、この app が意味を持たせているものだけを写したもの。
/// 修飾キーと「コピーか移動か」の対応表は間違えても気づきにくいので、
/// AppKit から切り離してここでテストできるようにしてある。
public struct DropOperations: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// ⌥ を押している、または相手がコピーを許している
    public static let copy = DropOperations(rawValue: 1 << 0)
    /// 相手が「移動」を明示している
    public static let move = DropOperations(rawValue: 1 << 1)
    /// ⌘ を押している。**AppKit はこれを `.generic` にする**（`.move` ではない）
    public static let generic = DropOperations(rawValue: 1 << 2)
    /// ⌃ を押している。エイリアス作成は用意していない
    public static let link = DropOperations(rawValue: 1 << 3)
}

/// ドロップ 1 回分の実行計画。
public struct DropPlan: Sendable, Equatable {
    public let kind: FileOpKind
    public let destinationDirectory: URL
    public let sources: [URL]
    /// 落とせないので黙って外したもの（同じ場所・自分自身・自分の中・実在しない）
    public let ignored: [URL]

    public init(kind: FileOpKind, destinationDirectory: URL, sources: [URL], ignored: [URL]) {
        self.kind = kind
        self.destinationDirectory = destinationDirectory
        self.sources = sources
        self.ignored = ignored
    }

    public var request: FileOpRequest {
        FileOpRequest(kind: kind, sources: sources, destinationDirectory: destinationDirectory)
    }
}

/// ドロップされたものを、そのまま `FileOperationRunner` に渡せる形に整える。
///
/// キーボードの `C` / `M` と違い、ドラッグは**手が滑って起きる**。
/// 「同じ場所に落とした」「自分の上に落とした」を失敗として数えて
/// 赤いダイアログを出すのは大げさなので、ここで先に外してしまう。
/// 判定そのものは `FileOperationRunner.validate` を使い回して、
/// キーボード経由との食い違いが起きないようにしている。
public enum DropPlanner {

    public enum Rejection: Error, Sendable, Hashable {
        /// 落とせるものが 1 つも無い
        case empty
        /// 全部が同じ理由で外れた
        case rejected(FileOperationRunner.Rejection)

        public var message: String {
            switch self {
            case .empty: "対象がありません"
            case .rejected(let reason): reason.message
            }
        }
    }

    /// 相手が申し出ている操作から、コピーか移動かを決める。
    ///
    /// **既定は移動。** コピーは ⌘ か ⌥ を押している間だけ（ユーザ判断 2026-08-26）。
    /// エイリアス作成（⌃）は用意していないので nil を返して受け付けない。
    ///
    /// 修飾キーは「相手が許した集合」を絞る形で届く。**修飾キー無しのときは
    /// 相手の集合がそのまま来る**ので、`.generic`（⌘）だけが立っているのか、
    /// 何も押されずに全部立っているのかは **`.move` が一緒にあるかどうか**で見分ける。
    ///
    /// | 押しているキー | 届くマスク | 結論 |
    /// |---|---|---|
    /// | なし | 相手の集合そのまま（Finder なら全部） | 移動 |
    /// | ⌘ | `.generic` だけ | コピー |
    /// | ⌥ | `.copy` だけ | コピー |
    /// | ⌃ | `.link` だけ | 受け付けない |
    public static func kind(for operations: DropOperations) -> FileOpKind? {
        // ⌘ だけが立っている＝ ⌘ を押している
        if operations.contains(.generic), !operations.contains(.move) { return .copy }
        if operations.contains(.move) { return .move }
        // ⌥ を押している。macOS 共通の「強制コピー」なのでそのまま通す
        if operations.contains(.copy) { return .copy }
        return nil
    }

    public static func plan(
        kind: FileOpKind,
        sources: [URL],
        destinationDirectory: URL
    ) -> Result<DropPlan, Rejection> {
        let destination = destinationDirectory.standardizedFileURL
        var accepted: [URL] = []
        var ignored: [URL] = []
        var seen: Set<String> = []
        var firstReason: FileOperationRunner.Rejection?

        for raw in sources {
            let source = raw.standardizedFileURL
            // 同じものが 2 度来ることがある（マークとカーソルが重なっている等）
            guard seen.insert(source.path).inserted else { continue }

            // kind を渡す。**コピーは同じ場所でも通す**（`_copy` を付けて複製する）
            if let reason = FileOperationRunner.validate(
                source: source, destinationDirectory: destination, kind: kind) {
                ignored.append(source)
                if firstReason == nil { firstReason = reason }
                continue
            }
            accepted.append(source)
        }

        guard !accepted.isEmpty else {
            return .failure(firstReason.map(Rejection.rejected) ?? .empty)
        }
        return .success(DropPlan(
            kind: kind, destinationDirectory: destination,
            sources: accepted, ignored: ignored))
    }
}
