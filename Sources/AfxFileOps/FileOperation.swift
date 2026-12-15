import Foundation

public enum FileOpKind: Sendable, Hashable {
    case copy, move

    public var label: String { self == .copy ? "コピー" : "移動" }
}

public struct FileOpRequest: Sendable {
    public let kind: FileOpKind
    public let sources: [URL]
    public let destinationDirectory: URL
    /// 先頭（運ぶもの自身）に付ける名前。`nil` なら元の名前のまま。
    ///
    /// **リネームしてコピー**（`s-R`）で使う。フォルダなら中身も丸ごと運ぶが、
    /// 名前が変わるのは先頭だけで、配下のファイル・フォルダは元の名前のまま。
    /// 運ぶものが 1 つのときだけ意味を持つ。
    public let rootName: String?

    public init(kind: FileOpKind, sources: [URL], destinationDirectory: URL,
                rootName: String? = nil) {
        self.kind = kind
        self.sources = sources
        self.destinationDirectory = destinationDirectory
        self.rootName = sources.count == 1 ? rootName : nil
    }
}

/// 同名ファイルがあったときの選択肢
public enum ConflictChoice: Sendable, Hashable {
    case overwrite
    /// 「名前 2.txt」のように別名で残す
    case keepBoth
    case skip
    case cancel
}

/// 衝突ダイアログの答え。`applyToAll` が立っていれば以降は尋ねずに同じ判断を使う。
public struct ConflictResponse: Sendable, Hashable {
    public let choice: ConflictChoice
    public let applyToAll: Bool

    public init(choice: ConflictChoice, applyToAll: Bool = false) {
        self.choice = choice
        self.applyToAll = applyToAll
    }
}

public struct OperationProgress: Sendable {
    public let completed: Int
    public let total: Int
    public let currentName: String

    public var fraction: Double { total > 0 ? Double(completed) / Double(total) : 0 }
}

public struct OperationFailure: Sendable, Hashable {
    public let url: URL
    public let message: String
}

public struct OperationSummary: Sendable {
    public var succeeded = 0
    public var skipped = 0
    public var failures: [OperationFailure] = []
    public var cancelled = false

    public var hasProblem: Bool { !failures.isEmpty || cancelled }

    public func describe(_ kind: FileOpKind) -> String {
        var parts = ["\(kind.label): \(succeeded) 件完了"]
        if skipped > 0 { parts.append("スキップ \(skipped) 件") }
        if !failures.isEmpty { parts.append("失敗 \(failures.count) 件") }
        if cancelled { parts.append("中断しました") }
        return parts.joined(separator: " / ")
    }
}

/// 実行側から UI へ問い合わせるための口。
///
/// メソッドを `async` にしてあるので、**実装側は `@MainActor` のままでよい**。
/// runner 自身は nonisolated なのでバックグラウンドで回り、
/// 問い合わせのときだけメインスレッドへ跳ぶ。
public protocol FileOperationUI: AnyObject, Sendable {
    func report(progress: OperationProgress) async
    func resolveConflict(source: URL, destination: URL) async -> ConflictResponse
}
