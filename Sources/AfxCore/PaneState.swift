import Foundation

/// 片側の窓の「見え方」をまるごと写し取ったもの。
///
/// プッシュ／ポップ（`'` / `s-'`）、両窓の状態保存（`4`〜`9`）、
/// 終了時の記憶と復元で共通に使う。JSON にしてファイルへ残せるよう Codable にしてある。
public struct PaneState: Codable, Sendable, Equatable {
    public var path: String
    /// カーソルが乗っていたものの名前。消えていたら先頭に戻す。
    public var cursorName: String?
    public var sortKey: String
    public var sortAscending: Bool
    public var directoriesFirst: Bool
    public var columns: Int
    public var fontSize: Double
    public var showHidden: Bool
    /// ファイルマスク。素通しなら空。
    public var maskPatterns: [String]

    public init(
        path: String, cursorName: String?, sortKey: String, sortAscending: Bool,
        directoriesFirst: Bool, columns: Int, fontSize: Double,
        showHidden: Bool, maskPatterns: [String]
    ) {
        self.path = path
        self.cursorName = cursorName
        self.sortKey = sortKey
        self.sortAscending = sortAscending
        self.directoriesFirst = directoriesFirst
        self.columns = columns
        self.fontSize = fontSize
        self.showHidden = showHidden
        self.maskPatterns = maskPatterns
    }

    /// 一覧に出すときの短い説明
    public var summary: String {
        var text = path
        if !maskPatterns.isEmpty { text += "  [\(maskPatterns.joined(separator: ";"))]" }
        if showHidden { text += "  +hidden" }
        if columns > 1 { text += "  \(columns)列" }
        return text
    }
}

/// 両窓ぶんの状態
public struct WindowState: Codable, Sendable, Equatable {
    public var left: PaneState
    public var right: PaneState
    /// 0 = 左, 1 = 右
    public var activeSide: Int
    public var savedAt: Date

    public init(left: PaneState, right: PaneState, activeSide: Int, savedAt: Date = Date()) {
        self.left = left
        self.right = right
        self.activeSide = activeSide
        self.savedAt = savedAt
    }
}
