import AppKit
import AfxCore
import AfxCommand

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static private(set) var shared: AppDelegate?

    private var controllers: [MainWindowController] = []
    /// `s-Q`（設定を保存せず終了）のときだけ false にする
    private var savesSessionOnQuit = true
    /// `keymap.conf` の読めなかった行。最初の窓のメッセージ窓に出す。
    private(set) var userKeymapIssues: [String] = []
    /// いま効いているキー割り当て。メニューの窓も同じものを見る
    private(set) var keyMap = DefaultKeyMap.make()
    private lazy var stores = AppStores()

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        MainMenu.install(appName: "AfxMac")
        Palette.store = stores.theme
        // 最初の窓が描かれる前に当てる。あとから変えると一瞬ちらつく
        applyAppearance()
        loadUserKeymap()
        openNewWindow()
        // スナップショットを撮るときは前面に出さない。
        // 出すと**ターミナルで打っている文字がこちらに流れ込み**、
        // 検索欄が開いたり別のコマンドが走ったりして、撮れた絵が汚れる
        if ProcessInfo.processInfo.environment["AFXMAC_SNAPSHOT"] == nil {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// 終了時に、最初の窓の状態を覚えておく（次の起動でそこから始める）
    func applicationWillTerminate(_ notification: Notification) {
        guard savesSessionOnQuit, let controller = controllers.first else { return }
        stores.sessions.rememberLast(controller.currentWindowState())
    }

    /// `s-Q` から呼ぶ。今回の状態は残さない。
    func quitWithoutSavingSession() {
        savesSessionOnQuit = false
        NSApp.terminate(nil)
    }

    func openNewWindow() {
        // 開発用: 開き始めるフォルダを差し替える。見た目を確かめるときに使う
        //   AFXMAC_START_DIR=/usr/bin AFXMAC_SNAPSHOT=/tmp/a.png ./AfxMacApp
        let home = ProcessInfo.processInfo.environment["AFXMAC_START_DIR"]
            .map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            ?? FileManager.default.homeDirectoryForCurrentUser
        // 前回の状態に戻すのは最初の 1 枚だけ。2 枚目以降はホームから始める。
        let controller = MainWindowController(
            leftURL: home, rightURL: home, keyMap: keyMap, stores: stores,
            restoresLastSession: controllers.isEmpty)
        controllers.append(controller)
        controller.showWindow(nil)
    }

    func windowClosed(_ controller: MainWindowController) {
        controllers.removeAll { $0 === controller }
    }

    /// 設定の「画面の明るさ」を当てる。
    ///
    /// `NSApp.appearance` を差し替えると、**macOS 本体の設定に関係なく**この app だけが
    /// その見た目になる。`nil` に戻すと本体に従う。
    /// 一覧もヘッダも色はすべて semantic color（`textColor` `controlAccentColor` など）で
    /// 描いているので、切り替えるだけで自前描画の側も一緒に付いてくる。
    func applyAppearance() {
        NSApp.appearance = Self.appearance(for: stores.settings.appearance)
    }

    static func appearance(for mode: AppearanceMode) -> NSAppearance? {
        switch mode {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    /// 一覧の背景（一色 / 1 行おき）を開いている窓すべてに当てる。
    /// 設定画面で押した瞬間に見えるようにするため、窓の側から呼べる形にしてある。
    func applyRowStyle() {
        for controller in controllers { controller.applyRowStyle(stores.settings.rowStyle) }
    }

    var themeStore: ThemeStore { stores.theme }

    /// 配色を変えたときに、開いている窓を全部描き直す
    func applyTheme() {
        for controller in controllers { controller.applyTheme() }
    }

    func applyShowIcons() {
        for controller in controllers { controller.applyShowIcons(stores.settings.showIcons) }
    }

    /// `~/Library/Application Support/AfxMac/keymap.conf` があれば既定に上書きマージする
    private func loadUserKeymap() {
        let url = AppPaths.supportDirectory.appendingPathComponent("keymap.conf")
        // 初回は雛形を置く。中身は全部コメントなので挙動は変わらない。
        KeymapTemplate.createIfNeeded(at: url)
        guard let source = try? String(contentsOf: url, encoding: .utf8) else { return }
        let result = KeymapParser.parse(source)
        keyMap.merge(result.keyMap)
        userKeymapIssues = result.issues.map { "keymap.conf \($0)" }
        for issue in userKeymapIssues {
            FileHandle.standardError.write(Data("\(issue)\n".utf8))
        }
    }
}

enum AppPaths {
    /// 設定の置き場所。
    ///
    /// `AFXMAC_SUPPORT_DIR` で差し替えられる。**開発用**で、
    /// 自分の設定を汚さずに別の設定で起動して見た目を確かめるために使う。
    ///
    ///     AFXMAC_SUPPORT_DIR=/tmp/afxconf AFXMAC_SNAPSHOT=/tmp/a.png ./AfxMacApp
    static var supportDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["AFXMAC_SUPPORT_DIR"],
           !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("AfxMac", isDirectory: true)
    }
}
