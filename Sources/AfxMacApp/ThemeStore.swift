import AppKit
import AfxCore

/// 配色。`theme.conf` に書かれた色と、書かれていないところの既定色をまとめて出す。
///
/// **書かれていない色は semantic color のまま**返す。これが肝心で、
/// 全部を固定色にすると明るさの切り替えが壊れる（CLAUDE.md の決定事項 9）。
/// 指定したところだけが固定色になり、残りは今までどおり OS に追従する。
@MainActor
final class ThemeStore {

    private let fileURL: URL
    private(set) var theme: Theme

    /// 解決済みの `NSColor`。一覧は 1 描画で何十回も引くので覚えておく。
    /// 明るさが変わると別物になるので、明るさも鍵に含める。
    private var cache: [String: NSColor] = [:]

    init(fileURL: URL) {
        self.fileURL = fileURL
        if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
            theme = Theme.parse(text)
        } else {
            theme = Theme()
            save()   // 何が指定できるかが分かるよう、雛形を置く
        }
    }

    // MARK: - 引く

    /// いまの明るさ。
    ///
    /// **`NSAppearance.currentDrawing()` を無条件に信じてはいけない。**
    /// あれが意味を持つのは**描画の最中だけ**で、`draw(_:)` の外から呼ぶと
    /// アプリがダークでもライトを返すことがある。
    /// 実際それで、`draw(_:)` を通らない色（メッセージ窓の地は
    /// `NSTextView.backgroundColor` に代入する）だけが
    /// ライト側の指定を拾って「指定しても反映されない」ように見えていた。
    ///
    /// 描画中かどうかは `NSGraphicsContext.current` で分かるので、
    /// **描画中はそのビューの明るさ、それ以外はアプリ全体の明るさ**を見る。
    static var currentAppearance: Theme.Appearance {
        let appearance: NSAppearance = NSGraphicsContext.current != nil
            ? .currentDrawing()
            : (NSApp?.effectiveAppearance ?? .currentDrawing())
        return appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
    }

    func color(_ slot: ThemeSlot) -> NSColor {
        let appearance = Self.currentAppearance
        let key = "\(slot.rawValue)/\(appearance.rawValue)"
        if let cached = cache[key] { return cached }

        let resolved: NSColor
        if let custom = theme.color(slot, appearance) {
            resolved = NSColor(
                srgbRed: custom.red, green: custom.green, blue: custom.blue, alpha: custom.alpha)
        } else {
            resolved = Self.fallback(slot)
        }
        cache[key] = resolved
        return resolved
    }

    /// ダークのときの既定色。**Marta File Manager の配色から画素を採って決めた**
    /// （`Reference/MartaScreenShot.png`）。目分量ではなく実測値。
    ///
    /// ライトは macOS 標準のまま。ダークだけ差し替えるのは、
    /// 暗い画面で長時間見るのがファイラの主な使われ方だから。
    static let martaDark: [ThemeSlot: String] = [
        // 文字
        .textFile: "#D5D9DB",
        .textDirectory: "#D5D9DB",      // Marta もフォルダを色分けしない
        .textDimmed: "#9A9B9B",
        .textCursor: "#FFFFFF",
        .textPath: "#B7BBBF",
        .textColumnLabel: "#B7BBBF",
        .textStatus: "#B7BBBF",
        .textMessage: "#B7BBBF",
        // 地
        .bgList: "#2E3942",
        .bgListAlternate: "#323B46",
        .bgCursorActive: "#386FBF",
        // Marta は非アクティブ側にカーソル行を出さないので採れない。
        // 同じ配色の中から、控えめに見える仕切り線の色を当てた
        .bgCursorInactive: "#454D58",
        // Marta は左右のパス帯を塗り分けない（アクティブかどうかは選択色で示す）。
        // AfxMac はパス帯の下地で示す作りなので、選択色を薄く敷いて区別を残す
        .bgPathActive: "#386FBF4D",
        .bgPathInactive: "#323B46",
        .bgColumnLabel: "#323B46",
        .bgStatus: "#252C35",
        .bgMessage: "#252C35",
        // その他
        .lineSeparator: "#454D58",
        .accent: "#386FBF",
        // bg.marked は Marta の画面にマーク行が無く採れないので、標準のまま
    ]

    private static let martaDarkColors: [ThemeSlot: NSColor] = martaDark.compactMapValues {
        guard let c = ThemeColor(hex: $0) else { return nil }
        return NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha)
    }

    /// 指定が無いときの色。
    ///
    /// ダークは Marta 由来の既定色、ライトは macOS 標準（semantic color）。
    /// **semantic color から離れるのはここだけ**にとどめる。
    static func fallback(_ slot: ThemeSlot) -> NSColor {
        if currentAppearance == .dark, let marta = martaDarkColors[slot] { return marta }
        return semantic(slot)
    }

    /// macOS 標準の色。**ここは必ず semantic color**。
    static func semantic(_ slot: ThemeSlot) -> NSColor {
        switch slot {
        case .textFile: .textColor
        case .textDirectory: .textColor          // フォルダもファイルと同色（v3.5）
        case .textDimmed: .tertiaryLabelColor
        case .textCursor: .alternateSelectedControlTextColor
        case .textPath: .labelColor
        case .textColumnLabel: .secondaryLabelColor
        case .textStatus: .secondaryLabelColor
        case .textMessage: .textColor
        case .bgList: .textBackgroundColor
        case .bgListAlternate: NSColor.alternatingContentBackgroundColors.count > 1
            ? NSColor.alternatingContentBackgroundColors[1]
            : .controlBackgroundColor
        case .bgCursorActive: .selectedContentBackgroundColor
        case .bgCursorInactive: .unemphasizedSelectedContentBackgroundColor
        case .bgMarked: NSColor.systemGreen.withAlphaComponent(0.28)
        case .bgPathActive: NSColor.controlAccentColor.withAlphaComponent(0.20)
        case .bgPathInactive: NSColor.unemphasizedSelectedContentBackgroundColor
            .withAlphaComponent(0.5)
        case .bgColumnLabel: .windowBackgroundColor
        case .bgStatus: .windowBackgroundColor
        case .bgMessage: .textBackgroundColor
        case .lineSeparator: .separatorColor
        case .accent: .controlAccentColor
        }
    }

    /// 設定画面で色見本に出す値。指定が無ければ既定色を解決して見せる。
    func swatch(_ slot: ThemeSlot, _ appearance: Theme.Appearance) -> NSColor {
        if let custom = theme.color(slot, appearance) {
            return NSColor(
                srgbRed: custom.red, green: custom.green, blue: custom.blue, alpha: custom.alpha)
        }
        // 既定色は明るさによって違うので、その明るさで解決してから見せる
        let appkit: NSAppearance? = NSAppearance(
            named: appearance == .dark ? .darkAqua : .aqua)
        var resolved = Self.fallback(slot)
        appkit?.performAsCurrentDrawingAppearance {
            resolved = Self.fallback(slot).usingColorSpace(.sRGB) ?? Self.fallback(slot)
        }
        return resolved
    }

    /// 指定が入っているか（設定画面で「既定」かどうかを見せるのに使う）
    func isCustomized(_ slot: ThemeSlot, _ appearance: Theme.Appearance) -> Bool {
        theme.color(slot, appearance) != nil
    }

    // MARK: - 書く

    func set(_ color: NSColor?, for slot: ThemeSlot, _ appearance: Theme.Appearance) {
        if let color, let srgb = color.usingColorSpace(.sRGB) {
            theme.set(
                ThemeColor(red: Double(srgb.redComponent), green: Double(srgb.greenComponent),
                           blue: Double(srgb.blueComponent), alpha: Double(srgb.alphaComponent)),
                for: slot, appearance)
        } else {
            theme.set(nil, for: slot, appearance)
        }
        cache.removeAll()
        save()
    }

    /// 全部 OS 標準に戻す
    func resetAll() {
        theme = Theme()
        cache.removeAll()
        save()
    }

    func reload() {
        if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
            theme = Theme.parse(text)
            cache.removeAll()
        }
    }

    private func save() {
        let text = theme.serialized(header: Self.header)
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    static let header = """
        # AfxMac の配色。アプリの Z（設定）→「配色…」からも変えられます。
        #
        #   色は #RRGGBB か #RRGGBBAA（透明度つき）で書きます。#RGB の略記も使えます。
        #   [light] と [dark] は画面の明るさごとの指定です。
        #   書かなかった項目、または default と書いた項目は macOS 標準の色を使います
        #   （つまり明るさの切り替えに自動で追従します）。
        #
        #   ※ # がコメントになるのは行頭にあるときだけです
        #      （色の値そのものが # で始まるため）。
        #
        # 変更を反映するにはアプリを再起動してください（設定画面からならその場で反映）。
        """
}

/// 描画のたびに配線を辿らなくて済むようにした共有の入口。
///
/// ビュー（`AfxListView` など）はモデルを持つが設定は持たないので、
/// 色だけのためにイニシャライザへ配線を足すと広範囲に波及する。
@MainActor
enum Palette {
    static weak var store: ThemeStore?

    static func color(_ slot: ThemeSlot) -> NSColor {
        store?.color(slot) ?? ThemeStore.fallback(slot)
    }
}
