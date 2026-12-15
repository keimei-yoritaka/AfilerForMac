import Foundation

/// 置換マクロを展開するために必要な、そのときの窓の状態。
/// UI から値を詰めて渡すだけなので、展開そのものは単体でテストできる。
public struct MacroContext: Sendable {
    /// カーソル位置のファイル名（`$F`）
    public var cursorName: String
    /// 自窓のパス。末尾に `/` は付けない（`$P`）
    public var selfPath: String
    /// 逆窓のパス（`$O`）
    public var oppositePath: String
    public var leftPath: String
    public var rightPath: String
    /// マークしたファイル。無ければカーソル位置の 1 件（`$MS` / `$MF`）
    public var markedNames: [String]
    public var markedPaths: [String]
    /// 逆窓でマークしたファイルのフルパス（`$MO` / `$mO`）
    public var oppositeMarkedPaths: [String]
    /// 設定ディレクトリ（`$~`）
    public var supportPath: String

    public init(
        cursorName: String = "",
        selfPath: String = "",
        oppositePath: String = "",
        leftPath: String = "",
        rightPath: String = "",
        markedNames: [String] = [],
        markedPaths: [String] = [],
        oppositeMarkedPaths: [String] = [],
        supportPath: String = ""
    ) {
        self.cursorName = cursorName
        self.selfPath = selfPath
        self.oppositePath = oppositePath
        self.leftPath = leftPath
        self.rightPath = rightPath
        self.markedNames = markedNames
        self.markedPaths = markedPaths
        self.oppositeMarkedPaths = oppositeMarkedPaths
        self.supportPath = supportPath
    }
}
