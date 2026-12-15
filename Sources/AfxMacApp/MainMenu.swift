import AppKit

/// メインメニューをコードから最小構成で組む（docs/keymap.md §5.2）。
///
/// `c-` = Command ⌘ にしたため、⌘ 付きのキーはすべて AfxMac のコマンドとして使う。
/// メニュー項目にキーエクイバレントが残っていると先に横取りされてしまうので、
/// **標準項目を含めてキー割り当てをすべて空にする**。
/// 項目自体はメニューバーの体裁とアクセシビリティのために残す。
///
/// 注意: AppKit は標準アクション（`performMiniaturize:` など）を持つ項目に
/// ⌘M のような既定のキーを後から自分で入れてくる。宣言時に "" を渡すだけでは足りないので、
/// 組み立てた後に必ず `sanitize` を通す。
@MainActor
enum MainMenu {
    static func install(appName: String) {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "\(appName) について",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "\(appName) を隠す",
                        action: #selector(NSApplication.hide(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "ほかを隠す",
                        action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "すべてを表示",
                        action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "\(appName) を終了",
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // ウインドウメニューは置かない。
        // NSApp.windowsMenu に登録しなくても、AppKit が "performMiniaturize:" を持つ項目に
        // ⌘M を差し込んでくるため、⌘ 空間を確実に空けるにはメニューごと持たないのが一番早い。

        NSApp.mainMenu = mainMenu
        // ここまでのキーエクイバレントを全部剥がす
        sanitize(mainMenu)

        // **編集メニューだけは剥がしたあとに足す。**
        // ⌘A / ⌘C / ⌘V などは、テキスト欄にフォーカスがあるときは OS 標準として
        // 通す約束になっている（docs/keymap.md §1）。AppKit はこの手のキーを
        // **メニュー経由でしか配らない**ので、メニューが無いと入力欄で貼り付けもできない。
        mainMenu.addItem(makeEditMenu())
    }

    /// 編集メニュー。
    ///
    /// **どの項目にも target を持たせない**（nil ターゲット）。
    /// AppKit が「いまのファーストレスポンダがその動作に応えられるか」で
    /// 自動的に有効・無効を切り替えるので、
    /// **ファイル一覧にフォーカスがあるときは全部無効**になり、
    /// `⌘C` / `⌘V` は今までどおり AfxMac のクリップボード操作として働く。
    /// テキスト欄やメッセージ窓にフォーカスがあるときだけ有効になる。
    private static func makeEditMenu() -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "編集")
        menu.autoenablesItems = true

        func add(_ title: String, _ selector: Selector, _ key: String,
                 _ modifiers: NSEvent.ModifierFlags = [.command]) {
            let entry = NSMenuItem(title: title, action: selector, keyEquivalent: key)
            entry.keyEquivalentModifierMask = modifiers
            entry.target = nil          // ファーストレスポンダへ届ける
            menu.addItem(entry)
        }

        add("元に戻す", Selector(("undo:")), "z")
        add("やり直す", Selector(("redo:")), "z", [.command, .shift])
        menu.addItem(.separator())
        add("切り取り", #selector(NSText.cut(_:)), "x")
        add("コピー", #selector(NSText.copy(_:)), "c")
        add("ペースト", #selector(NSText.paste(_:)), "v")
        menu.addItem(.separator())
        add("すべてを選択", #selector(NSText.selectAll(_:)), "a")

        item.submenu = menu
        return item
    }

    /// AppKit が入れた既定のキーエクイバレントを剥がす。
    /// 剥がした内容は stderr に残して、退行に気付けるようにしておく。
    static func sanitize(_ menu: NSMenu) {
        for item in menu.items {
            if !item.keyEquivalent.isEmpty {
                FileHandle.standardError.write(Data(
                    "メニュー '\(item.title)' の既定キー '\(item.keyEquivalent)' を外しました\n".utf8))
                item.keyEquivalent = ""
                item.keyEquivalentModifierMask = []
            }
            if let submenu = item.submenu { sanitize(submenu) }
        }
    }
}
