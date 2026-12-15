import Foundation

/// すべての操作の識別子。キー入力と実行を分離するための中間表現。
///
/// キー → CommandID → 実行 の三段構えにしておくことで、
/// 全キー再割り当て・メニューファイル・マクロが同じ土台に乗る。
/// raw value は docs/keymap.md の表記と一致させること。
public enum CommandID: String, Sendable, CaseIterable {
    // カーソル
    case cursorUp = "cursor.up"
    case cursorDown = "cursor.down"
    case cursorPageUp = "cursor.pageUp"
    case cursorPageDown = "cursor.pageDown"
    case cursorTop = "cursor.top"
    case cursorBottom = "cursor.bottom"

    // 移動・実行
    case navParent = "nav.parent"
    case historyBack = "history.back"
    case historyForward = "history.forward"
    case execDefault = "exec.default"
    case execAlternate = "exec.alternate"
    case execAssociated = "exec.associated"

    // 窓
    case paneSwitch = "pane.switch"
    case paneMoveLeft = "pane.moveLeft"
    case paneMoveRight = "pane.moveRight"
    case paneMaximize = "pane.maximize"
    case paneEqualize = "pane.equalize"
    case paneColumns1 = "pane.columns1"
    case paneColumns2 = "pane.columns2"
    case paneColumns3 = "pane.columns3"
    case paneReloadBoth = "pane.reloadBoth"
    case messageMaximize = "message.maximize"
    case messageRestore = "message.restore"

    // ジャンプ
    case jumpRegistered = "jump.registered"
    case jumpInput = "jump.input"
    case jumpInputOpposite = "jump.inputOpposite"
    case jumpDesktop = "jump.desktop"
    case jumpDownloads = "jump.downloads"
    case jumpDocuments = "jump.documents"
    case jumpVolume = "jump.volume"
    case jumpHistory = "jump.history"
    /// `;` — いまの場所を Favorites に足す／外す（一覧は `J` で見る）
    case favoriteToggle = "favorite.toggle"
    case jumpRoot = "jump.root"
    case jumpFirstChar = "jump.firstChar"
    case jumpMenuOpposite = "jump.menuOpposite"

    // 検索・絞り込み
    case findIncremental = "find.incremental"
    case findSubtree = "find.subtree"
    case findGrep = "find.grep"
    case maskMenu = "mask.menu"
    case maskInput = "mask.input"
    case webSearch = "web.search"

    // マーク
    case markToggleDown = "mark.toggleDown"
    case markToggleUp = "mark.toggleUp"
    case markInvertFiles = "mark.invertFiles"
    case markInvertAll = "mark.invertAll"
    case markClearAll = "mark.clearAll"
    case markWildcardMenu = "mark.wildcardMenu"
    case markWildcardInput = "mark.wildcardInput"

    // 逆窓同期
    case syncPushToOpposite = "sync.pushToOpposite"
    case syncPullFromOpposite = "sync.pullFromOpposite"

    // ファイル操作
    case dirMake = "dir.make"
    case moveToNewDir = "move.toNewDir"
    case copyToOpposite = "copy.toOpposite"
    /// いまのフォルダの中で複製する（`report_copy.txt`）
    case copyDuplicate = "copy.duplicate"
    case copyToChosen = "copy.toChosen"
    case copyToCursorDir = "copy.toCursorDir"
    case copyToParent = "copy.toParent"
    case copyToChosenSingle = "copy.toChosenSingle"
    case copyToRegistered = "copy.toRegistered"
    case copyToHistory = "copy.toHistory"
    case moveToOpposite = "move.toOpposite"
    case moveToChosen = "move.toChosen"
    case moveToCursorDir = "move.toCursorDir"
    case moveToParent = "move.toParent"
    case moveToChosenSingle = "move.toChosenSingle"
    case moveToRegistered = "move.toRegistered"
    case moveToHistory = "move.toHistory"
    case deleteTrash = "delete.trash"
    case deletePermanent = "delete.permanent"
    case trashOpen = "trash.open"
    case rename = "rename"
    case renameCopy = "rename.copy"
    case renameBatch = "rename.batch"

    // ソート
    case sortSize = "sort.size"
    case sortExt = "sort.ext"
    case sortTime = "sort.time"
    case sortName = "sort.name"
    case sortAttr = "sort.attr"
    case sortNameNumeric = "sort.nameNumeric"
    case sortToggleDirection = "sort.toggleDirection"
    // 1 キーショートカット（方向まで含めて確定する）
    case sortTimeAsc = "sort.timeAsc"
    case sortTimeDesc = "sort.timeDesc"
    case sortNameAsc = "sort.nameAsc"
    case sortExtAsc = "sort.extAsc"

    // 表示
    case windowFullscreenToggle = "window.fullscreenToggle"
    case windowTranslucent = "window.translucent"
    case windowOpaque = "window.opaque"
    case windowMoreTranslucent = "window.moreTranslucent"
    case windowLessTranslucent = "window.lessTranslucent"
    case splitterMove = "splitter.move"
    case messageScroll = "message.scroll"
    case fontLarger = "font.larger"
    case fontSmaller = "font.smaller"
    case viewHiddenToggle = "view.hiddenToggle"

    // 書庫
    case packToOpposite = "pack.toOpposite"
    case packIndividual = "pack.individual"
    case packToSelf = "pack.toSelf"
    case packWithMethod = "pack.withMethod"
    case unpackToOpposite = "unpack.toOpposite"
    case unpackToSelf = "unpack.toSelf"
    case unpackFlat = "unpack.flat"
    case navExitVirtual = "nav.exitVirtual"

    // 窓の状態
    case panePush = "pane.push"
    case panePop = "pane.pop"
    case sessionSave = "session.save"
    case sessionRestore = "session.restore"
    case sessionList = "session.list"

    // 情報・パス
    case sizeOnDisk = "size.onDisk"
    case sizeLogical = "size.logical"
    case infoInspector = "info.inspector"
    case pathCopyFull = "path.copyFull"
    case pathCopyDir = "path.copyDir"
    case pathCopyName = "path.copyName"
    case pathCopyMenu = "path.copyMenu"

    // 比較・小物
    case compareMarkDiff = "compare.markDiff"
    case toolsSplitJoin = "tools.splitJoin"

    // 拡張・カスタマイズ
    case editorOpen = "editor.open"
    case editorNew = "editor.new"
    case editorPlain = "editor.plain"
    case launcherApps = "launcher.apps"
    case launcherTerminal = "launcher.terminal"
    case launcherCliTools = "launcher.cliTools"
    case launcherTest = "launcher.test"
    case settings = "settings"
    case settingsSizeUnitToggle = "settings.sizeUnitToggle"
    case settingsTextConfig = "settings.textConfig"
    case settingsAppearanceCycle = "settings.appearanceCycle"
    case settingsRowStyleToggle = "settings.rowStyleToggle"

    // クリップボード
    case clipboardCopy = "clipboard.copy"
    case clipboardPaste = "clipboard.paste"
    case clipboardPasteMove = "clipboard.pasteMove"

    // 情報・ツール・コンテキストメニュー
    case menuContext = "menu.context"
    case menuDropToOpposite = "menu.dropToOpposite"
    case infoApp = "info.app"
    case infoSystem = "info.system"
    case toolActivityMonitor = "tool.activityMonitor"
    case toolSystemSettings = "tool.systemSettings"

    // アプリ
    case appQuit = "app.quit"
    case appQuitWithoutSave = "app.quitWithoutSave"
    case appNewWindow = "app.newWindow"
    case help = "help"
    case helpFunctionKeys = "help.functionKeys"
    case helpForKey = "help.forKey"
    case modeCancel = "mode.cancel"

    /// 昔の名前。`keymap.conf` に書いてあっても読めるようにしておく。
    ///
    /// **raw value は利用者の設定ファイルに書かれる名前**なので、
    /// 変えるときは古い名前も受け続けないと、既にあるファイルが黙って壊れる。
    static let aliases: [String: CommandID] = [
        // `;` は「ブックマーク（別の一覧）」だったが、Favorites に統合した
        "jump.bookmark": .favoriteToggle,
    ]

    /// 設定ファイルの文字列から引く。今の名前でも昔の名前でも読める。
    public static func named(_ text: String) -> CommandID? {
        CommandID(rawValue: text) ?? aliases[text]
    }
}
