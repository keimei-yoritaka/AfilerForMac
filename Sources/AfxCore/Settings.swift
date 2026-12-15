import Foundation

/// 一覧のサイズ欄の出し方
public enum SizeStyle: String, Sendable, CaseIterable {
    /// 1.5M のように単位を付ける
    case human
    /// 実際のバイト数を桁区切りで出す
    case raw

    public var label: String { self == .human ? "KB / MB で表示" : "バイト数で表示" }
}

/// 画面の明るさ。
///
/// **macOS 本体の設定とは別に決められる。** ファイラは長時間開きっぱなしにするので、
/// 「システムはライトのままだが、この窓だけ暗くしたい」が普通にある。
public enum AppearanceMode: String, Sendable, CaseIterable {
    /// macOS 本体の設定に従う
    case system
    case light
    case dark

    public var label: String {
        switch self {
        case .system: "システムに合わせる"
        case .light: "ライト"
        case .dark: "ダーク"
        }
    }
}

/// 一覧の背景の塗り方。
public enum RowStyle: String, Sendable, CaseIterable {
    /// 全部同じ色
    case plain
    /// 1 行おきに色合いを変える（Marta のような縞）
    case striped

    public var label: String { self == .plain ? "一色" : "1 行おき" }
}

/// `settings.conf`（`キー = 値` の UTF-8 テキスト）
public final class Settings {

    public let fileURL: URL

    /// `E` で開くエディタ。アプリケーションのパス。
    public var editorPath: String { didSet { if editorPath != oldValue { save() } } }
    public var sizeStyle: SizeStyle { didSet { if sizeStyle != oldValue { save() } } }
    /// 起動時に隠しファイルを表示するか
    public var showHidden: Bool { didSet { if showHidden != oldValue { save() } } }
    /// `Q` で終了するときに確認するか
    public var confirmOnQuit: Bool { didSet { if confirmOnQuit != oldValue { save() } } }
    /// 画面の明るさ。macOS 本体とは別に決められる
    public var appearance: AppearanceMode { didSet { if appearance != oldValue { save() } } }
    /// 一覧の背景を 1 行おきに変えるか
    public var rowStyle: RowStyle { didSet { if rowStyle != oldValue { save() } } }
    /// ファイル名の前に種別のアイコンを出すか
    public var showIcons: Bool { didSet { if showIcons != oldValue { save() } } }

    public init(fileURL: URL) {
        self.fileURL = fileURL
        // 既定値
        var editor = Settings.defaultEditorPath
        var style = SizeStyle.human
        var hidden = false
        var confirm = false
        var mode = AppearanceMode.system
        var rows = RowStyle.plain
        var icons = true

        if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
            for rawLine in text.components(separatedBy: .newlines) {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                if line.isEmpty || line.hasPrefix("#") { continue }
                guard let equals = line.firstIndex(of: "=") else { continue }
                let key = line[line.startIndex..<equals].trimmingCharacters(in: .whitespaces)
                let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
                switch key {
                case "editor": editor = (value as NSString).expandingTildeInPath
                case "sizeStyle": style = SizeStyle(rawValue: value) ?? .human
                case "showHidden": hidden = (value == "true")
                case "confirmOnQuit": confirm = (value == "true")
                case "appearance": mode = AppearanceMode(rawValue: value) ?? .system
                case "rowStyle": rows = RowStyle(rawValue: value) ?? .plain
                case "showIcons": icons = (value != "false")
                default: break
                }
            }
        }
        editorPath = editor
        sizeStyle = style
        showHidden = hidden
        confirmOnQuit = confirm
        appearance = mode
        rowStyle = rows
        showIcons = icons

        // 初回は既定値をそのまま書き出しておく。何が設定できるのかがファイルを見れば分かる。
        if !FileManager.default.fileExists(atPath: fileURL.path) { save() }
    }

    public func save() {
        let text = """
            # AfxMac の設定。アプリの Z キーからも変更できます。
            editor = \(editorPath)
            sizeStyle = \(sizeStyle.rawValue)
            showHidden = \(showHidden)
            confirmOnQuit = \(confirmOnQuit)
            # 画面の明るさ: system（macOS 本体に従う）/ light / dark
            appearance = \(appearance.rawValue)
            # 一覧の背景: plain（一色）/ striped（1 行おきに色合いを変える）
            rowStyle = \(rowStyle.rawValue)
            # ファイル名の前に種別のアイコンを出す
            showIcons = \(showIcons)

            """
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    /// 標準のテキストエディタ。見つからなければ空にしておき、関連付けに任せる。
    public static var defaultEditorPath: String {
        let candidates = [
            "/System/Applications/TextEdit.app",
            "/Applications/TextEdit.app",
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0) } ?? ""
    }
}
