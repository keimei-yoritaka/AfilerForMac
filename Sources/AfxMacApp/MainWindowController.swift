import AppKit
import AfxCore
import AfxCommand
import AfxArchive
import AfxFileOps
import Quartz

/// 2 画面 + メッセージ窓のメインウィンドウ。
/// キーディスパッチと CommandID の実行をここで束ねる。
@MainActor
final class MainWindowController: NSWindowController, AfxListViewDelegate,
                                 PaneHeaderViewDelegate, NSWindowDelegate {

    private enum Side: Int { case left = 0, right = 1 }

    private var panes: [PaneView] = []
    private var activeSide: Side = .left

    private let paneSplit = NSSplitView()
    private let outerSplit = NSSplitView()
    private let messageView = MessageTextView()
    private let messageScroll = NSScrollView()

    private let dispatcher: KeyDispatcher
    private let stores: AppStores
    private let inputBar = InputBar(frame: .zero)
    private let archives = ArchiveBrowser()
    /// 最初の窓だけ、前回終了時の状態に戻す
    private let restoresLastSession: Bool
    private var watchers: [DirectoryWatcher] = []
    private var watchedURLs: [URL?] = [nil, nil]
    /// 同時に 2 つのファイル操作を走らせない
    private var isOperationRunning = false

    private var activePane: PaneView { panes[activeSide.rawValue] }
    private var oppositePane: PaneView { panes[1 - activeSide.rawValue] }

    // MARK: - 生成

    init(leftURL: URL, rightURL: URL, keyMap: KeyMap, stores: AppStores,
         restoresLastSession: Bool = false) {
        dispatcher = KeyDispatcher(keyMap: keyMap, mode: .filer)
        self.stores = stores
        self.restoresLastSession = restoresLastSession

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "AfxMac"
        window.center()
        window.setFrameAutosaveName("AfxMacMainWindow")
        super.init(window: window)
        window.delegate = self

        buildLayout(leftURL: leftURL, rightURL: rightURL)
        for pane in panes {
            pane.model.sizeStyle = stores.settings.sizeStyle
            pane.model.showHidden = stores.settings.showHidden
            pane.model.rowStyle = stores.settings.rowStyle
            pane.model.showIcons = stores.settings.showIcons
            // 設定を当てると一覧が変わるので、ステータス行まで作り直す
            pane.refresh()
        }
        setActive(.left)

        // keymap.conf に読めない行があれば知らせる（ターミナルを見ていないと気づけないため）
        for issue in AppDelegate.shared?.userKeymapIssues ?? [] { log("⚠︎ \(issue)") }

        // 前回終了したときの状態に戻す。
        // 開発用に開始フォルダを指定しているときは、そちらを優先して復元しない
        if restoresLastSession,
           ProcessInfo.processInfo.environment["AFXMAC_START_DIR"] == nil,
           let last = stores.sessions.lastSession {
            apply(last)
        }
        log("AfxMac — F1 でキー一覧、J でジャンプ、F で検索、Q で終了")
        if let path = ProcessInfo.processInfo.environment["AFXMAC_SNAPSHOT"] {
            // AFXMAC_SNAPSHOT_SHEET=settings / jump ならその窓を開いてから撮る。
            // シートの中身は本窓の描画結果に写らないので、開けてから撮るしかない。
            switch ProcessInfo.processInfo.environment["AFXMAC_SNAPSHOT_SHEET"] {
            case "settings":
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self else { return }
                    Task { @MainActor in await self.openSettings() }
                }
            case "theme":
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self, let window = self.window,
                          let store = AppDelegate.shared?.themeStore else { return }
                    Task { @MainActor in
                        await ThemeSheet().run(
                            on: window, store: store,
                            startingAt: ThemeStore.currentAppearance)
                    }
                }
            case "jump":
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self else { return }
                    Task { @MainActor in
                        await self.jumpFromMenu(self.stores.places.places, title: "Favorites")
                    }
                }
            default:
                break
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.writeSnapshot(to: path)
                exit(0)
            }
        }
        checkFullDiskAccess()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func buildLayout(leftURL: URL, rightURL: URL) {
        panes = [PaneView(model: PaneModel(url: leftURL)), PaneView(model: PaneModel(url: rightURL))]
        for pane in panes {
            pane.listView.delegate = self
            pane.headerDelegate = self
        }

        // 外でファイルが増減したら自動で読み直す
        watchers = (0..<2).map { index in
            // 監視は自分より長生きしないので weak で持つ（自分 → watcher → 自分 の輪を作らない）
            DirectoryWatcher { [weak self] in
                MainActor.assumeIsolated { self?.directoryChanged(at: index) }
            }
        }

        paneSplit.isVertical = true
        paneSplit.dividerStyle = .thin
        for pane in panes { paneSplit.addArrangedSubview(pane) }

        messageView.isEditable = false
        // 選べるようにしておく（⌘A で全選択、⌘C でコピーできるように）。
        // 代わりにフォーカスが来るので、Esc で一覧に戻せるようにしておく
        messageView.isSelectable = true
        messageView.onEscape = { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self.activePane.listView)
        }
        messageView.drawsBackground = true
        messageView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        messageView.textContainerInset = NSSize(width: 4, height: 4)
        // 巻き取り領域に敷くテキスト窓の作法どおりの設定。
        // **これが無いと幅が 0 のままで、文字が 1 つも流し込まれない**
        // （画面に出す前に撮るスナップショットでメッセージ窓だけ空だった）
        messageView.minSize = NSSize(width: 0, height: 0)
        messageView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                     height: CGFloat.greatestFiniteMagnitude)
        messageView.isVerticallyResizable = true
        messageView.isHorizontallyResizable = false
        messageView.autoresizingMask = [.width]
        messageView.textContainer?.widthTracksTextView = true
        messageView.textContainer?.containerSize = NSSize(
            width: 0, height: CGFloat.greatestFiniteMagnitude)
        messageScroll.documentView = messageView
        messageScroll.hasVerticalScroller = true
        messageScroll.borderType = .noBorder
        // 巻き取り領域の地も塗る。塗らないとスクローラの帯だけ明るく残る
        messageScroll.drawsBackground = true

        outerSplit.isVertical = false
        outerSplit.dividerStyle = .thin
        outerSplit.addArrangedSubview(paneSplit)
        outerSplit.addArrangedSubview(messageScroll)

        // ファイル窓の下に入力欄を敷く。
        //
        // ここで NSStackView を使ってはいけない。縦向きのスタックは alignment が
        // .centerX 既定でサブビューを中央に寄せてしまい、.width にしても
        // 「サブビュー同士の幅を揃える」だけでスタックの幅までは広げてくれない。
        // 左右に余白が出るので、素の NSView に明示的な制約で敷く。
        // 入力欄は隠れているとき高さ 0（InputBar 側で切り替える）。
        let root = NSView()
        for view in [outerSplit, inputBar] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            outerSplit.topAnchor.constraint(equalTo: root.topAnchor),
            outerSplit.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            outerSplit.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            outerSplit.bottomAnchor.constraint(equalTo: inputBar.topAnchor),

            inputBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            inputBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            inputBar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        window?.contentView = root
        // 色の代入は窓ができてから（明るさが確定してから）まとめて行う
        applyTheme()

        // 初期配置: 上 78% がファイル窓
        DispatchQueue.main.async { [weak self] in
            guard let self, let height = self.window?.contentView?.bounds.height else { return }
            self.outerSplit.setPosition(height * 0.78, ofDividerAt: 0)
            self.equalizePanes()
        }
    }

    func windowWillClose(_ notification: Notification) {
        for watcher in watchers { watcher.stop() }
        AppDelegate.shared?.windowClosed(self)
    }

    /// 描画結果を PNG に落とす開発用の道具。
    ///
    ///     AFXMAC_SNAPSHOT=/tmp/afx.png ./build/AfxMac.app/Contents/MacOS/AfxMacApp
    ///
    /// 画面を直接見られない環境（CI や、画面収録の許可が無いターミナル）で
    /// 見た目の退行を確かめるために使う。通常の起動には影響しない。
    private func writeSnapshot(to path: String) {
        // シートが出ていればそちらを撮る（設定画面の見た目を確かめるため）
        guard let content = window?.attachedSheet?.contentView ?? window?.contentView else { return }
        content.window?.layoutIfNeeded()
        content.displayIfNeeded()
        guard let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { return }
        content.cacheDisplay(in: content.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: path))
        FileHandle.standardError.write(Data("snapshot: \(path)\n".utf8))
    }

    // MARK: - フォーカス

    private func setActive(_ side: Side) {
        activeSide = side
        for (index, pane) in panes.enumerated() {
            pane.isActivePane = index == side.rawValue
        }
        window?.makeFirstResponder(activePane.listView)
        window?.title = "AfxMac — \(activePane.model.url.lastPathComponent)"
    }

    func listViewDidRequestFocus(_ view: AfxListView) {
        if let index = panes.firstIndex(where: { $0.listView === view }),
           let side = Side(rawValue: index) {
            setActive(side)
        }
    }

    // MARK: - ダブルクリックと右クリック

    func listViewDidDoubleClick(_ view: AfxListView) {
        guard let index = panes.firstIndex(where: { $0.listView === view }),
              let side = Side(rawValue: index) else { return }
        setActive(side)
        // キーの `Enter` と同じ経路。フォルダなら入る、実行ファイルなら起動、
        // それ以外は関連付けで開く。書庫なら中を見る
        perform(.execDefault)
    }

    /// 右クリックした行を選び直す。
    ///
    /// **マークしていない行を押したらマークを解除してその行だけにする**（Finder と同じ）。
    /// こうしておくと、メニューの各項目は今までのコマンドをそのまま呼べる
    /// （対象は `model.targets` で決まる）。
    func listView(_ view: AfxListView, prepareContextMenuAt index: Int?) {
        guard let paneIndex = panes.firstIndex(where: { $0.listView === view }),
              let side = Side(rawValue: paneIndex) else { return }
        setActive(side)

        let model = panes[paneIndex].model
        guard let index, model.entries.indices.contains(index) else { return }
        model.setCursor(index)
        if !model.isMarked(model.entries[index]) { model.clearMarks() }
        panes[paneIndex].refresh()
    }

    func listViewContextMenu(_ view: AfxListView) -> NSMenu? {
        contextMenu()
    }

    // MARK: - パンくず

    func paneHeaderDidRequestFocus(_ view: PaneHeaderView) {
        if let index = panes.firstIndex(where: { $0.containsHeader(view) }),
           let side = Side(rawValue: index) {
            setActive(side)
        }
    }

    /// パンくずの区切りを押した。その階層へ飛ぶ。
    func paneHeader(_ view: PaneHeaderView, didChoose path: String) {
        guard let pane = panes.first(where: { $0.containsHeader(view) }) else { return }
        let destination = URL(fileURLWithPath: path)
        // いま居る場所を押しただけなら何もしない（履歴を無駄に積まない）
        guard pane.model.url.standardizedFileURL.path != destination.standardizedFileURL.path
        else { return }

        if pane.model.navigate(to: destination) {
            refreshAll()
            updateWatchers()
        } else {
            log("開けません: \(displayPath(destination))")
        }
    }

    // MARK: - マウスでのドラッグ & ドロップ

    private func pane(for view: AfxListView) -> PaneView? {
        panes.first { $0.listView === view }
    }

    /// 掴んだ行がマーク済みならマークした全部を、そうでなければその 1 件だけを運ぶ。
    /// キーボードの `targets`（マークが無ければカーソル）とは規則が違う。
    /// マウスは「掴んだもの」が見えているので、そちらを優先する方が驚きが少ない。
    func listView(_ view: AfxListView, dragSourcesAt index: Int) -> [URL] {
        guard let model = pane(for: view)?.model else { return [] }
        // 書庫の中の URL は実在しないので外へは出せない（取り出しは `C`）
        guard !model.isInArchive else { return [] }
        guard model.entries.indices.contains(index) else { return [] }
        let entry = model.entries[index]
        guard !entry.isParent else { return [] }

        if model.isMarked(entry) {
            return model.entries.filter { !$0.isParent && model.isMarked($0) }.map(\.url)
        }
        return [entry.url]
    }

    func listView(_ view: AfxListView, dropDestinationAt index: Int?) -> URL? {
        guard let model = pane(for: view)?.model else { return nil }
        // 書庫の中は読み取り専用
        guard !model.isInArchive else { return nil }
        if let index, model.entries.indices.contains(index) {
            let entry = model.entries[index]
            // `..` の url は親ディレクトリを指すので、そのまま落とし先にできる
            if entry.behavesAsDirectory { return entry.url }
        }
        return model.url
    }

    func listView(
        _ view: AfxListView, didDrop urls: [URL], as kind: FileOpKind, into directory: URL
    ) {
        // 落とした側の窓を操作対象にする。結果を見るのはそちらなので
        if let index = panes.firstIndex(where: { $0.listView === view }),
           let side = Side(rawValue: index) {
            setActive(side)
        }
        run { await self.performDrop(urls, kind: kind, into: directory) }
    }

    private func performDrop(_ urls: [URL], kind: FileOpKind, into directory: URL) async {
        guard let window else { return }

        let plan: DropPlan
        switch DropPlanner.plan(kind: kind, sources: urls, destinationDirectory: directory) {
        case .success(let made): plan = made
        case .failure(let rejection): log(rejection.message); return
        }

        // キーボードの `C` / `M` と同じ歯止め
        if plan.sources.count >= 20 {
            let ok = await Sheets.confirm(
                on: window,
                title: "\(plan.sources.count) 件を\(kind.label)します",
                message: "移動先: \(displayPath(directory))",
                confirmTitle: kind.label,
                isDestructive: false)
            guard ok else { log("中止しました"); return }
        }

        let coordinator = FileOperationCoordinator(window: window)
        let summary = await coordinator.run(plan.request)

        // 運び終えたものが乗っていた窓のマークだけ落とす。
        // Finder から落とされたときはどちらの窓のマークも触らない
        let origins = Set(plan.sources.map { $0.deletingLastPathComponent().standardizedFileURL.path })
        for pane in panes where origins.contains(pane.model.url.standardizedFileURL.path) {
            pane.model.clearMarks()
        }

        var text = summary.describe(kind) + "  → \(displayPath(directory))"
            + Self.duplicateNote(kind: kind, from: plan.sources, to: directory)
        if !plan.ignored.isEmpty { text += " / 対象外 \(plan.ignored.count) 件" }
        log(text)
        await reportFailures(summary, window: window)
    }

    // MARK: - キー入力

    func listView(_ view: AfxListView, handle event: NSEvent) -> Bool {
        // IME 変換中は一切横取りしない（docs/keymap.md §7 優先度 1）
        dispatcher.isIMEComposing = isIMEComposing
        // 入力欄にフォーカスがある間も横取りしない（優先度 2）
        dispatcher.isInputActive = isTextInputFocused

        guard let chord = KeyEventTranslator.chord(from: event) else { return false }

        switch dispatcher.dispatch(chord) {
        case .command(let id):
            perform(id, chord: chord)
            return true
        case .macro(let text):
            interactive { await self.execute(action: text) }
            return true
        case .prefixPending(let name):
            showPrefixHint(name)
            return true
        case .prefixCancelled:
            log("中断")
            return true
        case .passThrough, .unbound:
            return false
        }
    }

    /// いずれかの入力欄で IME 変換中か
    private var isIMEComposing: Bool {
        guard let client = window?.firstResponder as? NSTextInputClient else { return false }
        return client.hasMarkedText()
    }

    /// テキスト入力欄・検索欄にフォーカスがあるか（Phase 3 で検索欄を足したときに効く）
    private var isTextInputFocused: Bool {
        window?.firstResponder is NSTextInputClient
    }

    private func showPrefixHint(_ name: String) {
        let entries = dispatcher.keyMap.prefixListing(for: .filer, prefix: name)
        let hint = entries.compactMap { item -> String? in
            guard case .command(let id) = item.binding else { return nil }
            return "\(item.chord.token)=\(id.rawValue)"
        }.joined(separator: "  ")
        log("[\(name)] \(hint)")
    }

    // MARK: - コマンド実行

    private func perform(_ id: CommandID, chord: KeyChord? = nil) {
        let pane = activePane
        let model = pane.model

        switch id {
        // カーソル
        case .cursorUp: model.moveCursorWrapping(by: -1)
        case .cursorDown: model.moveCursorWrapping(by: 1)
        case .cursorPageUp: model.moveCursor(by: -pane.listView.pageCapacity)
        case .cursorPageDown: model.moveCursor(by: pane.listView.pageCapacity)
        case .cursorTop: model.moveCursorToTop()
        case .cursorBottom: model.moveCursorToBottom()

        // 移動・実行
        case .navParent:
            if model.isInArchive {
                interactive { await self.goUpInArchive() }
            } else if !model.goToParent() {
                log("これ以上、上の階層はありません")
            }
        case .historyBack:
            if !model.goBack() { log("戻る履歴がありません") }
        case .historyForward:
            if !model.goForward() { log("進む履歴がありません") }
        case .execDefault: execute(alternate: false)
        case .execAlternate: execute(alternate: true)
        case .execAssociated: openWithFinder()

        // ジャンプ
        case .jumpRegistered: interactive { await self.jumpFromMenu(self.stores.places.places, title: "Favorites") }
        case .jumpInput: interactive { await self.jumpByInput(toOpposite: false) }
        case .jumpInputOpposite: interactive { await self.jumpByInput(toOpposite: true) }
        case .jumpDesktop: jump(to: .desktopDirectory)
        case .jumpDownloads: jump(to: .downloadsDirectory)
        case .jumpDocuments: jump(to: .documentDirectory)
        case .jumpVolume: interactive { await self.jumpFromMenu(AppStores.volumePlaces(), title: "ボリューム") }
        case .jumpHistory: interactive { await self.jumpFromHistory() }
        case .favoriteToggle: toggleFavorite()
        case .jumpRoot: jumpToVolumeRoot()
        case .jumpFirstChar: jumpToFirstCharacter(chord)

        // 検索・絞り込み
        case .findIncremental: interactive { await self.incrementalSearch() }
        case .findSubtree: interactive { await self.searchSubtree(grep: false) }
        case .findGrep: interactive { await self.searchSubtree(grep: true) }
        case .maskMenu: interactive { await self.chooseMask() }
        case .maskInput: interactive { await self.inputMask() }
        case .markWildcardMenu: interactive { await self.chooseWildcard() }
        case .markWildcardInput: interactive { await self.inputWildcard() }
        case .webSearch: interactive { await self.webSearch() }
        case .viewHiddenToggle:
            model.showHidden.toggle()
            log(model.showHidden ? "隠しファイルを表示します" : "隠しファイルを隠します")

        // マーク
        case .markToggleDown: model.toggleMarkAtCursorAndMove(by: 1)
        case .markToggleUp: model.toggleMarkAtCursorAndMove(by: -1)
        case .markInvertFiles: model.invertMarks(includingDirectories: false)
        case .markInvertAll: model.invertMarks(includingDirectories: true)
        case .markClearAll: model.clearMarks()

        // 逆窓同期
        case .syncPushToOpposite:
            oppositePane.model.navigate(to: model.url)
            log("逆窓を \(displayPath(model.url)) に合わせました")
        case .syncPullFromOpposite:
            model.navigate(to: oppositePane.model.url)

        // ファイル操作
        case .dirMake: run { await self.makeDirectory() }
        case .moveToNewDir: run { await self.moveIntoNewDirectory() }
        case .copyToOpposite: run { await self.transfer(.copy, to: self.oppositePane.model.url) }
        case .copyDuplicate: run { await self.transfer(.copy, to: self.activePane.model.url) }
        case .moveToOpposite: run { await self.transfer(.move, to: self.oppositePane.model.url) }
        case .copyToCursorDir: run { await self.transferToCursorDirectory(.copy) }
        case .moveToCursorDir: run { await self.transferToCursorDirectory(.move) }
        case .copyToParent: run { await self.transfer(.copy, to: model.url.deletingLastPathComponent()) }
        case .moveToParent: run { await self.transfer(.move, to: model.url.deletingLastPathComponent()) }
        case .copyToChosen, .copyToChosenSingle: run { await self.transferToChosen(.copy) }
        case .moveToChosen, .moveToChosenSingle: run { await self.transferToChosen(.move) }
        case .copyToRegistered: run { await self.transferToPlace(.copy, self.stores.places.places, "登録フォルダへコピー") }
        case .moveToRegistered: run { await self.transferToPlace(.move, self.stores.places.places, "登録フォルダへ移動") }
        case .copyToHistory: run { await self.transferToPlace(.copy, self.historyPlaces(), "履歴へコピー") }
        case .moveToHistory: run { await self.transferToPlace(.move, self.historyPlaces(), "履歴へ移動") }
        case .deleteTrash: run { await self.delete(permanently: false) }
        case .deletePermanent: run { await self.delete(permanently: true) }
        case .trashOpen:
            NSWorkspace.shared.open(FileManager.default.urls(for: .trashDirectory, in: .userDomainMask)[0])
        case .rename: run { await self.renameCursorEntry(keepingOriginal: false) }
        case .renameCopy: run { await self.renameCursorEntry(keepingOriginal: true) }
        case .renameBatch: run { await self.renameBatch() }

        // §3.10 情報・パス
        case .sizeOnDisk: interactive { await self.reportSize(onDisk: true) }
        case .sizeLogical: interactive { await self.reportSize(onDisk: false) }
        case .infoInspector: interactive { await self.showInfo() }
        case .pathCopyFull: copyPath(style: .full)
        case .pathCopyDir: copyPath(style: .directory, removingDuplicates: true)
        case .pathCopyName: copyPath(style: .name)
        case .pathCopyMenu: interactive { await self.copyPathFromMenu() }

        // 書庫
        case .packToOpposite: run { await self.pack(to: self.oppositePane.model.url, individually: false) }
        case .packToSelf: run { await self.pack(to: model.url, individually: false) }
        case .packIndividual: run { await self.pack(to: self.oppositePane.model.url, individually: true) }
        case .packWithMethod: run { await self.pack(to: self.oppositePane.model.url, individually: false, chooseFormat: true) }
        case .unpackToOpposite: run { await self.unpack(to: self.oppositePane.model.url, makeDirectory: true) }
        case .unpackToSelf: run { await self.unpack(to: model.url, makeDirectory: true) }
        case .unpackFlat: run { await self.unpack(to: self.oppositePane.model.url, makeDirectory: false) }
        case .navExitVirtual:
            if model.isInArchive { model.leaveArchive() } else { log("書庫の中ではありません") }

        // 窓の状態
        case .panePush:
            model.pushState()
            log("いまの状態を積みました（s-' で戻る）")
        case .panePop:
            if !model.popState() { log("積んだ状態がありません") }
        case .sessionSave: saveSession(chord: chord)
        case .sessionRestore: restoreSession(chord: chord)
        case .sessionList: interactive { await self.listSessions() }

        // 比較・小物
        case .compareMarkDiff: markDifferences()
        case .toolsSplitJoin: interactive { await self.splitOrJoin() }

        // 拡張・カスタマイズ
        case .editorOpen: openInEditor(newFile: false)
        case .editorNew: interactive { await self.createAndEdit() }
        case .editorPlain: openInEditor(newFile: false, forcePlain: true)
        case .launcherApps: interactive { await self.openMenuFile("launcher.menu") }
        case .launcherCliTools: interactive { await self.openMenuFile("command.menu") }
        case .launcherTest: interactive { await self.openMenuFile("afxtest.menu") }
        case .launcherTerminal:
            NSWorkspace.shared.open(
                [model.url],
                withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                configuration: NSWorkspace.OpenConfiguration(),
                completionHandler: nil)
        case .settings: interactive { await self.openSettings() }
        case .settingsSizeUnitToggle:
            let next: SizeStyle = model.sizeStyle == .human ? .raw : .human
            for pane in panes { pane.model.sizeStyle = next }
            stores.settings.sizeStyle = next
            log("サイズ表示: \(next.label)")
        case .settingsTextConfig: interactive { await self.openConfigFile() }
        case .settingsAppearanceCycle: cycleAppearance()
        case .settingsRowStyleToggle: toggleRowStyle()

        // §3.2 逆窓ジャンプ
        case .jumpMenuOpposite:
            interactive { await self.jumpFromMenu(
                self.stores.places.places, title: "Favorites → 逆窓", toOpposite: true) }

        // §3.9 透過・セパレータ・メッセージ窓
        case .windowTranslucent: setWindowAlpha(0.85)
        case .windowOpaque: setWindowAlpha(1.0)
        case .windowMoreTranslucent: changeWindowAlpha(by: -0.05)
        case .windowLessTranslucent: changeWindowAlpha(by: +0.05)
        case .splitterMove: moveSplitter(chord)
        case .messageScroll: scrollMessages(chord)

        // §3.10 クリップボード
        case .clipboardCopy: copyToClipboard()
        case .clipboardPaste: run { await self.pasteFromClipboard(.copy) }
        case .clipboardPasteMove: run { await self.pasteFromClipboard(.move) }

        // §3.10 情報・ツール・コンテキストメニュー
        case .menuContext: showContextMenu()
        case .menuDropToOpposite: interactive { await self.dropToOpposite() }
        case .infoApp: showAppInfo()
        case .infoSystem: openSystemInfo()
        case .toolActivityMonitor: openApp("/System/Applications/Utilities/Activity Monitor.app")
        case .toolSystemSettings: openApp("/System/Applications/System Settings.app")

        // §3.14 ヘルプ
        case .helpFunctionKeys: showFunctionKeyHelp()
        case .helpForKey: showHelp(for: chord)

        // 窓
        case .paneSwitch: setActive(activeSide == .left ? .right : .left)
        // 矢印は向きどおりに移動し、その先に窓が無ければ何もしない
        case .paneMoveLeft: if activeSide == .right { setActive(.left) }
        case .paneMoveRight: if activeSide == .left { setActive(.right) }
        case .paneMaximize: maximizeActivePane()
        case .paneEqualize: equalizePanes()
        case .paneColumns1: setColumns(1)
        case .paneColumns2: setColumns(2)
        case .paneColumns3: setColumns(3)
        case .paneReloadBoth:
            for p in panes { p.model.reload() }
            log("両窓を再読み込みしました")
        case .messageMaximize: setMessageRatio(0.25)
        case .messageRestore: setMessageRatio(0.78)

        // ソート
        case .sortSize: applySort(.size)
        case .sortExt: applySort(.ext)
        case .sortTime: applySort(.time)
        case .sortName: applySort(.name)
        case .sortAttr: applySort(.attr)
        case .sortNameNumeric: applySort(.nameNumeric)
        case .sortToggleDirection: applySort(model.sortOrder.key, forceToggle: true)
        case .sortTimeAsc: applySort(.time, ascending: true)
        case .sortTimeDesc: applySort(.time, ascending: false)
        case .sortNameAsc: applySort(.nameNumeric, ascending: true)
        case .sortExtAsc: applySort(.ext, ascending: true)

        // 表示
        case .windowFullscreenToggle: window?.toggleFullScreen(nil)
        case .fontLarger: changeFontSize(by: 1)
        case .fontSmaller: changeFontSize(by: -1)

        // アプリ
        case .appQuit:
            if stores.settings.confirmOnQuit {
                interactive { await self.confirmQuit() }
            } else {
                NSApp.terminate(nil)
            }
        case .appQuitWithoutSave: AppDelegate.shared?.quitWithoutSavingSession()
        case .appNewWindow: AppDelegate.shared?.openNewWindow()
        case .help: showHelp()
        case .modeCancel: dispatcher.reset()
        }

        refreshAll()
    }

    private func refreshAll() {
        for pane in panes { pane.refresh() }
        updateWatchers()
        // プレビューを開いたままカーソルを動かせるように、中身を追随させる
        QuickLookPreview.refreshIfVisible()
        window?.title = "AfxMac — \(activePane.model.url.lastPathComponent)"
    }

    // MARK: - ジャンプ・検索（画面を書き換えない操作）

    /// 入力やメニューを伴う操作。ファイル操作と違い、終わっても再読み込みはしない。
    private func interactive(_ body: @escaping () async -> Void) {
        guard !isOperationRunning else { log("実行中の操作があります"); return }
        isOperationRunning = true
        Task { @MainActor in
            await body()
            isOperationRunning = false
            window?.makeFirstResponder(activePane.listView)
            refreshAll()
        }
    }

    private func jump(to directory: FileManager.SearchPathDirectory) {
        guard let url = FileManager.default.urls(for: directory, in: .userDomainMask).first else {
            log("見つかりません")
            return
        }
        activePane.model.navigate(to: url)
    }

    /// `\` — いま居るボリュームのルートへ。書庫の中なら書庫のルート（Phase 6）。
    private func jumpToVolumeRoot() {
        let model = activePane.model
        let root = (try? model.url.resourceValues(forKeys: [.volumeURLKey]).volume)
            ?? URL(fileURLWithPath: "/")
        activePane.model.navigate(to: root)
    }

    /// `^-[a-z0-9]` — その文字で始まるファイルへ。連打で次へ送る。
    private func jumpToFirstCharacter(_ chord: KeyChord?) {
        guard let chord, case .character(let character) = chord.key else { return }
        let model = activePane.model
        let target = String(character).lowercased()

        guard let index = model.findIndex(
            matching: { $0.name.lowercased().hasPrefix(target) },
            from: model.cursor + 1
        ) else {
            log("『\(target)』で始まるものはありません")
            return
        }
        model.setCursor(index)
    }

    /// - Parameter toOpposite: `a-J` / `a-G` から呼ばれたとき。既定の行き先が逆窓になる
    ///   （`s-Enter` で選ぶと、そこからさらに反対＝自窓へ行く）
    /// メニューの行に出す絵。実在しなければ種別の絵になる
    private static func menuIcon(for url: URL) -> NSImage {
        FileIconCache.shared.icon(forPath: url.path, side: AfxMenu.iconSide)
    }

    private func jumpFromMenu(_ places: [Place], title: String, toOpposite: Bool = false) async {
        guard let window, !places.isEmpty else { log("登録がありません"); return }
        let items = places.map {
            AfxMenu.Item(label: $0.label, detail: displayPath($0.url),
                         icon: Self.menuIcon(for: $0.url))
        }
        guard let selection = await AfxMenu().run(on: window, title: title, items: items) else { return }
        let destination = places[selection.index].url
        let wantsOpposite = selection.wantsOpposite != toOpposite
        let pane = wantsOpposite ? oppositePane : activePane
        if !pane.model.navigate(to: destination) {
            log("開けません: \(displayPath(destination))")
        }
    }

    private func jumpFromHistory() async {
        let places = historyPlaces()
        guard places.count > 1 else { log("履歴がありません"); return }
        await jumpFromMenu(places, title: "履歴")
    }

    /// 履歴を、頭文字キーを振ったメニュー項目に変換する
    private func historyPlaces() -> [Place] {
        activePane.model.visited.map { Place(label: displayPath($0), url: $0) }
    }

    private func jumpByInput(toOpposite: Bool) async {
        let pane = toOpposite ? oppositePane : activePane
        guard let text = await inputBar.run(
            prompt: toOpposite ? "JUMP(逆窓):" : "JUMP:",
            initial: displayPath(activePane.model.url)) else { return }

        let url = PlaceStore.expand(text)
        if !pane.model.navigate(to: url) {
            log("開けません: \(text)")
        }
    }

    /// `;` — いまの場所を Favorites（`J` の一覧）に足す／外す。
    ///
    /// **一覧は 1 つしかない。** 以前は `J`（places.conf）と `;`（bookmarks.conf）で
    /// 別々の一覧を持っていたが、「`;` で登録したのに `J` に出てこない」と迷うので統合した。
    ///
    /// 窓は出さない。`J` で行き、`;` で足す／外す、という 1 キー 1 仕事にしてある。
    private func toggleFavorite() {
        let current = activePane.model.url
        guard !activePane.model.isInArchive else {
            log("書庫の中は登録できません")
            return
        }
        let added = stores.places.toggle(current, label: current.lastPathComponent)
        let count = stores.places.places.count
        if added {
            let shortcut = MenuShortcut.character(at: count - 1).map { "（J → \($0)）" } ?? ""
            log("Favorites に追加しました: \(displayPath(current))\(shortcut)  — 全 \(count) 件")
        } else {
            log("Favorites から外しました: \(displayPath(current))  — 全 \(count) 件")
        }
    }

    private func incrementalSearch() async {
        let model = activePane.model
        let origin = model.cursor

        /// 先頭一致を優先し、無ければ部分一致で探す
        func locate(_ text: String, from start: Int) -> Int? {
            let needle = text.lowercased()
            guard !needle.isEmpty else { return nil }
            if let index = model.findIndex(
                matching: { $0.name.lowercased().hasPrefix(needle) }, from: start) { return index }
            return model.findIndex(
                matching: { $0.name.lowercased().contains(needle) }, from: start)
        }

        let result = await inputBar.run(
            prompt: "SEARCH:",
            onChange: { [weak self] text in
                guard let self else { return }
                if let index = locate(text, from: 0) { model.setCursor(index) }
                self.activePane.refresh()
            },
            onStep: { [weak self] delta in
                guard let self else { return }
                let start = delta > 0 ? model.cursor + 1 : model.cursor - 1 + model.entries.count
                if let index = locate(self.inputBar.text, from: start) { model.setCursor(index) }
                self.activePane.refresh()
            })

        if result == nil {
            model.setCursor(origin)   // 中止したら元の位置へ
            log("検索を中止しました")
        }
    }

    /// `s-F` / `c-s-F` — 配下を辿って探し、結果から飛ぶ
    private func searchSubtree(grep: Bool) async {
        guard let window else { return }
        let model = activePane.model
        let root = model.url

        guard let query = await inputBar.run(
            prompt: grep ? "GREP:" : "FIND:") , !query.isEmpty else { return }

        log("\(grep ? "内容" : "名前")で検索しています: \(query)  （\(displayPath(root)) 以下）")

        let showHidden = model.showHidden
        let mask = model.mask
        let hits = await Task.detached(priority: .userInitiated) {
            grep
                ? await FileSearcher.grep(root: root, query: query, mask: mask,
                                          ignoreCase: true, showHidden: showHidden)
                : await FileSearcher.findByName(root: root, pattern: query, showHidden: showHidden)
        }.value

        guard !hits.isEmpty else { log("見つかりませんでした: \(query)"); return }
        log("\(hits.count) 件見つかりました")

        let items = hits.map { hit -> AfxMenu.Item in
            if let line = hit.lineNumber {
                return AfxMenu.Item(label: "\(hit.relativePath):\(line)",
                                    detail: hit.lineText?.trimmingCharacters(in: .whitespaces) ?? "")
            }
            return AfxMenu.Item(label: hit.relativePath)
        }

        guard let selection = await AfxMenu().run(
            on: window, title: "\(hits.count) 件 — \(query)", items: items) else { return }

        let hit = hits[selection.index]
        let pane = selection.wantsOpposite ? oppositePane : activePane
        pane.model.navigate(to: hit.url.deletingLastPathComponent())
        if let index = pane.model.entries.firstIndex(where: { $0.name == hit.url.lastPathComponent }) {
            pane.model.setCursor(index)
        }
    }

    // MARK: - マスクとワイルドカードマーク

    private func chooseMask() async {
        guard let window else { return }
        let patterns = stores.patterns.patterns
        let items = patterns.map {
            AfxMenu.Item(label: $0.label, detail: $0.mask.displayText)
        }
        guard let selection = await AfxMenu().run(on: window, title: "ファイルマスク", items: items) else { return }
        activePane.model.mask = patterns[selection.index].mask
        log("マスク: \(activePane.model.mask.displayText)")
    }

    private func inputMask() async {
        guard let text = await inputBar.run(
            prompt: "MASK:", initial: activePane.model.mask.displayText) else { return }
        activePane.model.mask = FileMask.parse(text)
        log("マスク: \(activePane.model.mask.displayText)")
    }

    private func chooseWildcard() async {
        guard let window else { return }
        let patterns = stores.patterns.patterns
        let items = patterns.map {
            AfxMenu.Item(label: $0.label, detail: $0.mask.displayText)
        }
        guard let selection = await AfxMenu().run(on: window, title: "ワイルドカードマーク", items: items) else { return }
        let added = activePane.model.markMatching(patterns[selection.index].mask)
        log("\(added) 件マークしました（\(patterns[selection.index].mask.displayText)）")
    }

    private func inputWildcard() async {
        guard let text = await inputBar.run(prompt: "MARK:", initial: "*.") else { return }
        let added = activePane.model.markMatching(FileMask.parse(text))
        log("\(added) 件マークしました（\(text)）")
    }

    private func webSearch() async {
        let initial = activePane.model.cursorEntry.map { $0.isParent ? "" : $0.stem } ?? ""
        guard let query = await inputBar.run(prompt: "WEB:", initial: initial),
              !query.isEmpty else { return }
        var components = URLComponents(string: "https://www.google.com/search")!
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = components.url else { return }
        NSWorkspace.shared.open(url)
    }

    /// 登録フォルダ・履歴から出力先を選んでコピー / 移動する
    private func transferToPlace(_ kind: FileOpKind, _ places: [Place], _ title: String) async {
        guard let window, !places.isEmpty else { log("登録がありません"); return }
        let items = places.map {
            AfxMenu.Item(label: $0.label, detail: displayPath($0.url),
                         icon: Self.menuIcon(for: $0.url))
        }
        guard let selection = await AfxMenu().run(on: window, title: title, items: items) else { return }
        await transfer(kind, to: places[selection.index].url)
    }

    // MARK: - 窓の状態

    /// いまの両窓の状態
    func currentWindowState() -> WindowState {
        WindowState(
            left: panes[0].model.captureState(),
            right: panes[1].model.captureState(),
            activeSide: activeSide.rawValue)
    }

    private func apply(_ state: WindowState) {
        let leftReachable = panes[0].model.apply(state.left)
        let rightReachable = panes[1].model.apply(state.right)
        setActive(Side(rawValue: state.activeSide) ?? .left)
        // 一覧だけでなくパス帯とステータス行も作り直す
        refreshAll()

        if !leftReachable || !rightReachable {
            log("開けなくなっていた場所があります（そのままの位置で開きました）")
        }
    }

    /// 押された数字を取り出す（`4`〜`9`）
    private func slot(from chord: KeyChord?) -> Int? {
        guard let chord, case .character(let character) = chord.key,
              let digit = character.wholeNumberValue,
              SessionStore.slots.contains(digit) else { return nil }
        return digit
    }

    private func saveSession(chord: KeyChord?) {
        guard let slot = slot(from: chord) else { return }
        stores.sessions.save(currentWindowState(), to: slot)
        log("状態 \(slot) に保存しました")
    }

    private func restoreSession(chord: KeyChord?) {
        guard let slot = slot(from: chord) else { return }
        guard let state = stores.sessions.state(for: slot) else {
            log("状態 \(slot) は空です")
            return
        }
        apply(state)
        log("状態 \(slot) に戻しました")
    }

    private func listSessions() async {
        guard let window else { return }
        let saved = stores.sessions.savedSlots()
        guard !saved.isEmpty else { log("保存された状態はありません（4〜9 で保存）"); return }

        let formatter = DateFormatter()
        formatter.dateFormat = "yy/MM/dd HH:mm"
        formatter.locale = Locale(identifier: "en_US_POSIX")

        let items = saved.map { entry in
            AfxMenu.Item(label: "\(entry.slot)  \(displayPath(URL(fileURLWithPath: entry.state.left.path)))"
                    + "  |  \(displayPath(URL(fileURLWithPath: entry.state.right.path)))",
                detail: formatter.string(from: entry.state.savedAt))
        }
        guard let selection = await AfxMenu().run(
            on: window, title: "保存した状態（Enter で復帰）", items: items) else { return }
        apply(saved[selection.index].state)
        log("状態 \(saved[selection.index].slot) に戻しました")
    }

    // MARK: - 書庫

    /// 書庫に入る、または書庫の中で階層を移動する
    private func enterArchive(_ context: ArchiveContext, cursorOn name: String? = nil) async {
        let pane = activePane
        do {
            let items = try await archives.items(of: context.archiveURL)
            let entries = archives.entries(at: context, from: items)
            pane.model.showArchive(context, entries: entries, cursorOn: name)
        } catch {
            log("\(error)")
        }
    }

    /// 書庫の中で一段上がる。ルートなら書庫から抜けて、元のディレクトリの書庫にカーソルを戻す。
    /// `BS` と `..` の `Enter` の両方から呼ぶ。
    private func goUpInArchive() async {
        guard let context = activePane.model.archive else { return }
        guard let parent = context.parent else {
            activePane.model.leaveArchive()
            return
        }
        // 出てきたディレクトリにカーソルを合わせる
        let leaving = (context.internalPath as NSString).lastPathComponent
        await enterArchive(parent, cursorOn: leaving)
    }

    /// 書庫の中で `Enter` を押したとき
    private func openInsideArchive(_ entry: FileEntry) async {
        guard let context = activePane.model.archive else { return }

        if entry.isParent {
            await goUpInArchive()
            return
        }

        if entry.behavesAsDirectory {
            let path = archives.internalPath(of: entry, in: context)
            await enterArchive(ArchiveContext(archiveURL: context.archiveURL, internalPath: path))
            return
        }

        // 中のファイルは、いったん取り出してから関連付けで開く
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("AfxMacPeek-\(UUID().uuidString)")
        do {
            let path = archives.internalPath(of: entry, in: context)
            try await ArchiveTool.extract(context.archiveURL, items: [path], to: temporary)
            let extracted = temporary.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: extracted.path) else {
                log("取り出せませんでした: \(entry.name)")
                return
            }
            log("書庫から取り出して開きます: \(entry.name)")
            NSWorkspace.shared.open(extracted)
        } catch {
            log("\(error)")
        }
    }

    /// 書庫の中からマークしたものを取り出す（`C` が呼ばれたとき）
    private func extractSelection(to destination: URL) async {
        guard let context = activePane.model.archive else { return }
        let targets = activePane.model.targets
        guard !targets.isEmpty else { log("対象がありません"); return }

        let paths = targets.map { archives.internalPath(of: $0, in: context) }
        // いま見ている階層の分だけ内部パスを落とす。
        // そうしないと `書庫/src/sub` から取り出したものが `出力先/src/sub/…` になってしまう。
        let depth = context.internalPath.isEmpty
            ? 0 : context.internalPath.split(separator: "/").count

        await stageAndDeliver(to: destination, label: "取り出し") { staging in
            try await ArchiveTool.extract(
                context.archiveURL, items: paths, to: staging, stripComponents: depth)
        }
        activePane.model.clearMarks()
    }

    /// いったん出力先と**同じボリューム**の作業場所へ展開してから、
    /// Phase 2 のコピー処理に載せて運ぶ。
    ///
    /// こうすると衝突の確認・進捗・中止がそのまま効く。`tar` に直接書かせると
    /// 既存のファイルを黙って上書きしてしまう。
    /// 同じボリュームなので、運ぶところは名前の付け替えで済む。
    private func stageAndDeliver(
        to destination: URL, label: String,
        _ body: (URL) async throws -> Void
    ) async {
        guard let window else { return }
        let staging: URL
        do {
            staging = try FileManager.default.url(
                for: .itemReplacementDirectory, in: .userDomainMask,
                appropriateFor: destination, create: true)
        } catch {
            log("作業用の場所を作れません: \(error.localizedDescription)")
            return
        }
        defer { try? FileManager.default.removeItem(at: staging) }

        do {
            try await body(staging)
        } catch {
            log("\(error)")
            return
        }

        let produced = (try? FileManager.default.contentsOfDirectory(
            at: staging, includingPropertiesForKeys: nil)) ?? []
        guard !produced.isEmpty else { log("\(label): 何も取り出せませんでした"); return }

        let coordinator = FileOperationCoordinator(window: window)
        let summary = await coordinator.run(
            FileOpRequest(kind: .move, sources: produced, destinationDirectory: destination))
        log("\(label): \(summary.succeeded) 件 → \(displayPath(destination))"
            + (summary.skipped > 0 ? " / スキップ \(summary.skipped) 件" : ""))
        await reportFailures(summary, window: window)
    }

    private func pack(to destination: URL, individually: Bool, chooseFormat: Bool = false) async {
        guard !activePane.model.isInArchive else { log("書庫の中では圧縮できません"); return }
        let targets = activePane.model.targets
        guard !targets.isEmpty else { log("対象がありません"); return }
        guard let window else { return }

        let formats = ArchiveTool.availableFormats()
        var format = ArchiveFormat.zip

        if chooseFormat {
            let items = formats.map { AfxMenu.Item(label: $0.label, detail: ".\($0.fileExtension)") }
            guard let selection = await AfxMenu().run(
                on: window, title: "圧縮の形式", items: items) else { return }
            format = formats[selection.index]
        }

        do {
            if individually {
                for entry in targets {
                    let output = destination.appendingPathComponent(
                        "\(entry.stem).\(format.fileExtension)")
                    try await ArchiveTool.create([entry.url], format: format,
                                                 at: UniqueName.make(for: output))
                }
                log("個別に圧縮しました: \(targets.count) 件 → \(displayPath(destination))")
                return
            }

            // 名前は必ず聞く。黙ってカレントディレクトリ名を付けると、
            // 展開したときに「そのフォルダごと入っていた」ように見えて紛らわしい。
            let suggested = defaultArchiveName(for: targets, format: format)
            guard let typed = await Sheets.textInput(
                on: window, title: "圧縮",
                message: "\(targets.count) 件 → \(displayPath(destination))\n"
                    + "拡張子で形式が決まります（zip / tar / tar.gz / tar.bz2 / tar.xz"
                    + (ArchiveTool.locate("7zz") != nil ? " / 7z" : "") + "）",
                initial: suggested, confirmTitle: "圧縮", selectStemOnly: true)
            else { return }

            // 打ち込まれた拡張子で形式を決める
            if let detected = ArchiveFormat.from(fileName: typed) {
                format = detected
            } else {
                log("拡張子から形式が分からないので zip にします: \(typed)")
                format = .zip
            }
            let output = UniqueName.make(for: destination.appendingPathComponent(typed))
            try await ArchiveTool.create(targets.map(\.url), format: format, at: output)
            log("圧縮しました: \(output.lastPathComponent) → \(displayPath(destination))")
        } catch {
            log("\(error)")
        }
    }

    /// 圧縮ダイアログの既定の名前。
    ///
    /// **いまの並び順で一番上に来る対象**の名前を使う（拡張子は落とす）。
    /// カレントディレクトリ名を当てると、展開したときに
    /// 「そのフォルダごと入っていた」ように見えて紛らわしいため。
    /// `targets` は一覧の並び順のまま来るので、先頭がそのまま「一番上」になる。
    private func defaultArchiveName(for targets: [FileEntry], format: ArchiveFormat) -> String {
        guard let first = targets.first else { return "archive.\(format.fileExtension)" }
        return ArchiveFormat.suggestedName(
            topmost: first.name, isDirectory: first.behavesAsDirectory, format: format)
    }

    private func unpack(to destination: URL, makeDirectory: Bool) async {
        guard !activePane.model.isInArchive else { log("書庫の中では展開できません"); return }
        let targets = activePane.model.targets.filter { ArchiveFormat.isArchive($0.url) }
        guard !targets.isEmpty else { log("書庫がありません"); return }

        for entry in targets {
            let name = ArchiveFormat.baseName(of: entry.url)

            // `U` は必ず書庫名のディレクトリを作ってそこへ展開する（あふw 準拠）。
            // 包まずに出したいときは `c-s-U`。
            await stageAndDeliver(to: destination, label: "展開（\(entry.name)）") { staging in
                if makeDirectory {
                    let inner = staging.appendingPathComponent(name)
                    try FileManager.default.createDirectory(
                        at: inner, withIntermediateDirectories: true)
                    try await ArchiveTool.extract(entry.url, to: inner)
                } else {
                    try await ArchiveTool.extract(entry.url, to: staging)
                }
            }
        }
        activePane.model.clearMarks()
    }

    // MARK: - 比較・小物

    /// `W` — 逆窓と見比べて、持っていくべきものだけマークする
    // MARK: - §3.10 情報・パス

    /// `I` / `s-I` — 選んだものの大きさを測ってメッセージ行に出す。
    ///
    /// 一覧のサイズ欄はディレクトリの中を数えていない（列挙時の値をそのまま出している）。
    /// ここは「フォルダがどれだけ食っているか」を知りたい操作なので、改めて歩いて数える。
    private func reportSize(onDisk: Bool) async {
        let model = activePane.model
        let targets = model.targets
        guard !targets.isEmpty else { log("対象がありません"); return }

        // 書庫の中は目録の値しか無い。歩ける実体が無いのでそれをそのまま足す
        if model.isInArchive {
            let total = targets.reduce(Int64(0)) { $0 + $1.size }
            log("書庫の中: \(targets.count) 項目  \(ByteFormat.short(total)) "
                + "(\(ByteFormat.raw(total)) バイト)  ※展開後の大きさ")
            return
        }

        let hasDirectory = targets.contains { $0.behavesAsDirectory }
        if hasDirectory { log("サイズを調べています…") }

        let totals = await measureSize(of: targets.map(\.url))

        let headline = onDisk ? totals.onDisk : totals.logical
        let other = onDisk ? totals.logical : totals.onDisk
        let headlineLabel = onDisk ? "ディスク上" : "論理"
        let otherLabel = onDisk ? "論理" : "ディスク上"

        var text = "\(headlineLabel) \(ByteFormat.short(headline)) "
            + "(\(ByteFormat.raw(headline)) バイト)"
        text += "   \(otherLabel) \(ByteFormat.short(other))"
        text += "   ファイル \(totals.files)"
        if totals.directories > 0 { text += " / フォルダ \(totals.directories)" }
        if totals.cancelled { text += "   ※途中で打ち切りました" }
        log(text)
    }

    /// 数えるのは時間がかかることがあるので、メインスレッドから降ろす
    private func measureSize(of urls: [URL]) async -> SizeTotals {
        await Task.detached(priority: .userInitiated) {
            DirectorySizer.measure(urls) { Task.isCancelled }
        }.value
    }

    /// `c-s-I` — 情報を見る。
    ///
    /// Finder の ⌘I を呼び出すのではなく**自前で出す**。Finder を操作するには
    /// 「自動化」の許可（初回に確認ダイアログ）が要り、断られたら何も出せなくなるため。
    /// 自前なら論理サイズとディスク上のサイズを並べて出せるという利点もある。
    private func showInfo() async {
        guard let window else { return }
        let model = activePane.model
        let targets = model.targets
        guard !targets.isEmpty else { log("対象がありません"); return }

        if model.isInArchive {
            let lines = targets.map {
                "\($0.name)\n  \(ByteFormat.raw($0.size)) バイト"
            }
            await Sheets.report(
                on: window, title: "書庫の中の \(targets.count) 項目",
                message: lines.joined(separator: "\n"))
            return
        }

        if targets.contains(where: { $0.behavesAsDirectory }) { log("調べています…") }
        let totals = await measureSize(of: targets.map(\.url))

        if targets.count == 1, let entry = targets.first {
            await Sheets.report(
                on: window, title: entry.name, message: Self.describe(entry, totals: totals))
        } else {
            await Sheets.report(
                on: window, title: "\(targets.count) 項目を選択中",
                message: Self.describeTotals(totals))
        }
    }

    private static func describe(_ entry: FileEntry, totals: SizeTotals) -> String {
        let url = entry.url
        var lines: [String] = []

        lines.append("場所:  \(url.deletingLastPathComponent().path)")

        let values = try? url.resourceValues(
            forKeys: [.localizedTypeDescriptionKey, .creationDateKey,
                      .contentModificationDateKey, .tagNamesKey])
        if let type = values?.localizedTypeDescription { lines.append("種類:  \(type)") }

        lines.append("")
        lines.append("サイズ:      \(ByteFormat.short(totals.logical)) "
            + "(\(ByteFormat.raw(totals.logical)) バイト)")
        lines.append("ディスク上:  \(ByteFormat.short(totals.onDisk)) "
            + "(\(ByteFormat.raw(totals.onDisk)) バイト)")
        if entry.behavesAsDirectory {
            lines.append("内訳:        ファイル \(totals.files) / フォルダ \(totals.directories)")
        }
        if totals.cancelled { lines.append("※ 途中で打ち切ったため不完全です") }

        lines.append("")
        if let created = values?.creationDate {
            lines.append("作成日:  \(Self.longDateFormatter.string(from: created))")
        }
        lines.append("変更日:  \(Self.longDateFormatter.string(from: entry.modificationDate))")

        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) {
            let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue
            let owner = attributes[.ownerAccountName] as? String ?? "?"
            let group = attributes[.groupOwnerAccountName] as? String ?? "?"
            if let permissions {
                lines.append("アクセス権:  \(Self.permissionString(permissions))  \(owner) / \(group)")
            }
        }

        if let tags = values?.tagNames, !tags.isEmpty {
            lines.append("タグ:  \(tags.joined(separator: ", "))")
        }
        if entry.isSymlink,
           let target = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) {
            lines.append("リンク先:  \(target)")
        }
        return lines.joined(separator: "\n")
    }

    private static func describeTotals(_ totals: SizeTotals) -> String {
        var lines = [
            "サイズ:      \(ByteFormat.short(totals.logical)) "
                + "(\(ByteFormat.raw(totals.logical)) バイト)",
            "ディスク上:  \(ByteFormat.short(totals.onDisk)) "
                + "(\(ByteFormat.raw(totals.onDisk)) バイト)",
            "内訳:        ファイル \(totals.files) / フォルダ \(totals.directories)",
        ]
        if totals.cancelled { lines.append("※ 途中で打ち切ったため不完全です") }
        return lines.joined(separator: "\n")
    }

    /// `rw-r--r--` の形にする
    private static func permissionString(_ mode: Int) -> String {
        let flags = ["r", "w", "x"]
        var out = ""
        for shift in [6, 3, 0] {
            let bits = (mode >> shift) & 0b111
            for (index, flag) in flags.enumerated() {
                out += (bits & (0b100 >> index)) != 0 ? flag : "-"
            }
        }
        return out
    }

    private static let longDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    /// `N` / `s-N` / `c-s-N` — パスをクリップボードへ
    private func copyPath(
        style: PathStyle,
        separator: PathSeparator = .newline,
        quoted: Bool = false,
        removingDuplicates: Bool = false
    ) {
        let model = activePane.model
        let targets = model.targets
        guard !targets.isEmpty else { log("対象がありません"); return }

        let text = PathFormat.text(
            for: targets.map(\.url), style: style,
            separator: separator, quoted: quoted, removingDuplicates: removingDuplicates)
        guard !text.isEmpty else { log("コピーするものがありません"); return }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        // 何を入れたかは見せる。1 件なら中身、複数なら件数
        let lineCount = text.components(separatedBy: "\n").count
        if targets.count == 1 && lineCount == 1 {
            log("コピーしました: \(text)")
        } else {
            log("コピーしました: \(targets.count) 項目"
                + (model.isInArchive ? "（書庫の中のパスです）" : ""))
        }
    }

    /// `a--` — 形を選んでからパスをコピーする
    private func copyPathFromMenu() async {
        guard let window else { return }
        let targets = activePane.model.targets
        guard !targets.isEmpty else { log("対象がありません"); return }
        let urls = targets.map(\.url)

        /// 見本を出せるように、選択肢と組み立て方を一緒に持つ
        let choices: [(label: String, style: PathStyle, separator: PathSeparator,
                       quoted: Bool, dedupe: Bool)] = [
            ("フルパス", .full, .newline, false, false),
            ("フルパス（引用符つき）", .full, .newline, true, false),
            ("フルパス（空白区切り・引用符つき）", .full, .space, true, false),
            ("フルパス（カンマ区切り）", .full, .comma, false, false),
            ("ディレクトリのみ", .directory, .newline, false, true),
            ("ファイル名のみ", .name, .newline, false, false),
            ("拡張子を除いた名前", .stem, .newline, false, false),
            ("file:// の URL", .fileURL, .newline, false, false),
        ]

        let items = choices.map { choice in
            let sample = PathFormat.text(
                for: Array(urls.prefix(1)), style: choice.style,
                separator: choice.separator, quoted: choice.quoted,
                removingDuplicates: choice.dedupe)
            return AfxMenu.Item(label: choice.label, detail: sample)
        }

        guard let selection = await AfxMenu().run(
            on: window, title: "パスをコピー（\(targets.count) 項目）", items: items),
              choices.indices.contains(selection.index) else { return }

        let choice = choices[selection.index]
        copyPath(style: choice.style, separator: choice.separator,
                 quoted: choice.quoted, removingDuplicates: choice.dedupe)
    }

    private func markDifferences() {
        let model = activePane.model
        let result = DirectoryCompare.compare(model.entries, with: oppositePane.model.entries)

        model.clearMarks()
        var counts: [DirectoryCompare.Difference: Int] = [:]
        for (index, entry) in model.entries.enumerated() {
            guard let difference = result[entry.name] else { continue }
            counts[difference, default: 0] += 1
            if difference.needsAttention { model.toggleMark(at: index) }
        }
        log("比較: 相手に無い \(counts[.onlyHere] ?? 0) / 新しい \(counts[.newer] ?? 0)"
            + " / サイズ違い \(counts[.sizeDiffers] ?? 0) / 古い \(counts[.older] ?? 0)"
            + " / 同じ \(counts[.same] ?? 0)")
    }

    /// `s-W` — ファイルの分割と結合
    private func splitOrJoin() async {
        guard let window, let entry = activePane.model.cursorEntry, !entry.isParent else { return }
        guard !activePane.model.isInArchive else { log("書庫の中では使えません"); return }

        // .001 の上なら結合、それ以外は分割を勧める
        let looksLikePart = Int((entry.name as NSString).pathExtension) != nil
        let items = [
            AfxMenu.Item(label: "分割する", detail: entry.name),
            AfxMenu.Item(label: "結合する", detail: looksLikePart ? entry.name : "（.001 を選んでください）"),
        ]
        guard let selection = await AfxMenu().run(
            on: window, title: "ファイルの分割・結合", items: items,
            initialIndex: looksLikePart ? 1 : 0) else { return }

        let directory = activePane.model.url
        do {
            if selection.index == 0 {
                let sizes = FileSplitter.presets.map {
                    AfxMenu.Item(label: $0.label, detail: ByteFormat.raw($0.bytes) + " bytes")
                }
                guard let choice = await AfxMenu().run(
                    on: window, title: "分割サイズ", items: sizes) else { return }
                let parts = try FileSplitter.split(
                    entry.url, chunkSize: FileSplitter.presets[choice.index].bytes, into: directory)
                log("\(parts.count) 個に分割しました: \(parts.first?.lastPathComponent ?? "") …")
            } else {
                let joined = try FileSplitter.join(from: entry.url, into: directory)
                log("結合しました: \(joined.lastPathComponent)")
            }
            activePane.model.reload()
        } catch {
            log("\(error)")
        }
    }

    // MARK: - マクロ・内部命令・メニュー

    /// マクロ展開に渡す、いまの窓の状態
    private func macroContext(cursorName: String? = nil) -> MacroContext {
        let model = activePane.model
        return MacroContext(
            cursorName: cursorName ?? (model.cursorEntry.map { $0.isParent ? "" : $0.name } ?? ""),
            selfPath: model.url.path,
            oppositePath: oppositePane.model.url.path,
            leftPath: panes[0].model.url.path,
            rightPath: panes[1].model.url.path,
            markedNames: model.targets.map(\.name),
            markedPaths: model.targets.map(\.url.path),
            oppositeMarkedPaths: oppositePane.model.targets.map(\.url.path),
            supportPath: AppPaths.supportDirectory.path)
    }

    /// メニュー項目やキー割り当てに書かれた 1 行を実行する。
    /// 内部命令（`&…`）なら自分で処理し、それ以外は外部コマンドとして走らせる。
    private func execute(action: String) async {
        let internalCommand: InternalCommand?
        do {
            internalCommand = try InternalCommand.parse(action)
        } catch {
            log("\(error)")
            return
        }

        guard let internalCommand else {
            await runExternal(action, cursorName: nil, waitsForExit: true)
            return
        }

        switch internalCommand {
        case .nop:
            break

        case .menu(let path):
            guard let expanded = expand(path) else { return }
            await openMenuFile(expanded)

        case .sendKey(let token):
            guard let chord = try? KeyChord.parse(token) else {
                log("&SENDKEY: 読めないキー指定です: \(token)")
                return
            }
            if case .command(let id) = dispatcher.keyMap.binding(for: chord, in: .filer) {
                perform(id, chord: chord)
            } else {
                log("&SENDKEY: \(token) に割り当てがありません")
            }

        case .copyTo(let destination):
            await transferTo(destination, kind: .copy)
        case .moveTo(let destination):
            await transferTo(destination, kind: .move)
        case .copyToHistory:
            await transferToPlace(.copy, historyPlaces(), "履歴へコピー")
        case .moveToHistory:
            await transferToPlace(.move, historyPlaces(), "履歴へ移動")

        case .each(let switches, let command, let waitsForExit):
            await runEach(command, switches: switches, waitsForExit: waitsForExit)
        }
    }

    private func transferTo(_ destination: InternalCommand.Destination, kind: FileOpKind) async {
        switch destination {
        case .ask:
            await transferToChosen(kind)
        case .path(let raw):
            guard let expanded = expand(raw) else { return }
            await transfer(kind, to: URL(fileURLWithPath: expanded))
        }
    }

    /// マークした 1 件ずつにカーソルを合わせたつもりで順に実行する（`&EACH`）
    private func runEach(
        _ command: String, switches: InternalCommand.EachSwitches, waitsForExit: Bool
    ) async {
        let targets = activePane.model.targets
        guard !targets.isEmpty else { log("対象がありません"); return }

        for entry in targets {
            await runExternal(command, cursorName: entry.name, waitsForExit: waitsForExit)
        }
        log("&EACH: \(targets.count) 件に実行しました")

        // スイッチで指定された窓を読み直す
        if switches.contains(.selfPane) { activePane.model.reload() }
        if switches.contains(.opposite) { oppositePane.model.reload() }
        if switches.contains(.left) { panes[0].model.reload() }
        if switches.contains(.right) { panes[1].model.reload() }
    }

    private func runExternal(_ command: String, cursorName: String?, waitsForExit: Bool) async {
        guard let expanded = expand(command, cursorName: cursorName) else { return }
        let outcome = await CommandRunner.run(
            expanded, workingDirectory: activePane.model.url, waitsForExit: waitsForExit)

        let trimmed = outcome.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { log(trimmed) }
        if !outcome.succeeded {
            log("終了コード \(outcome.exitCode): \(expanded)")
        }
    }

    /// マクロを展開する。`$MO` でマークが無いなど、取り消された場合は nil。
    private func expand(_ template: String, cursorName: String? = nil) -> String? {
        do {
            return try MacroExpander.expand(template, in: macroContext(cursorName: cursorName))
        } catch {
            log("\(error)")
            return nil
        }
    }

    /// メニューファイルを開く。`←` `→` で隣のメニューへ渡り歩ける。
    private func openMenuFile(_ name: String) async {
        guard let window else { return }
        var current = name

        while true {
            guard let result = stores.menus.load(current) else {
                log("メニューが読めません: \(current)")
                return
            }
            for issue in result.issues { log("\(current) \(issue)") }

            let menu = result.menu
            guard !menu.items.isEmpty else { log("\(current) に項目がありません"); return }

            let items = menu.items.map { AfxMenu.Item(label: $0.label) }
            let hint = [menu.leftMenu.map { "← \($0)" }, menu.rightMenu.map { "→ \($0)" }]
                .compactMap { $0 }.joined(separator: "  ")
            let title = hint.isEmpty ? menu.title : "\(menu.title)   (\(hint))"

            guard let selection = await AfxMenu().run(on: window, title: title, items: items) else { return }

            switch selection.neighbour {
            case .left:
                guard let next = menu.leftMenu else { return }
                current = next
            case .right:
                guard let next = menu.rightMenu else { return }
                current = next
            case .none:
                await execute(action: menu.items[selection.index].action)
                return
            }
        }
    }

    // MARK: - エディタ

    private func editorURL() -> URL? {
        let path = stores.settings.editorPath
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    private func openInEditor(newFile: Bool, forcePlain: Bool = false) {
        guard let entry = activePane.model.cursorEntry, !entry.isParent else { return }
        let editor = forcePlain
            ? URL(fileURLWithPath: Settings.defaultEditorPath)
            : editorURL()

        guard let editor, FileManager.default.fileExists(atPath: editor.path) else {
            // 設定が無ければ関連付けに任せる
            NSWorkspace.shared.open(entry.url)
            return
        }
        NSWorkspace.shared.open(
            [entry.url], withApplicationAt: editor,
            configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }

    /// `s-E` — 新しいファイルを作ってエディタで開く
    private func createAndEdit() async {
        guard let window else { return }
        guard let name = await Sheets.textInput(
            on: window, title: "新規ファイルを作成",
            message: displayPath(activePane.model.url),
            confirmTitle: "作成") else { return }

        let url = activePane.model.url.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            log("『\(name)』は既にあります")
            return
        }
        do {
            try Data().write(to: url)
        } catch {
            log("作成できません: \(error.localizedDescription)")
            return
        }
        activePane.model.reload()
        if let index = activePane.model.entries.firstIndex(where: { $0.name == name }) {
            activePane.model.setCursor(index)
        }
        openInEditor(newFile: true)
    }

    private func confirmQuit() async {
        guard let window else { return }
        let ok = await Sheets.confirm(
            on: window, title: "AfxMac を終了しますか？", message: "",
            confirmTitle: "終了", isDestructive: false)
        if ok { NSApp.terminate(nil) }
    }

    // MARK: - 設定

    private func openSettings() async {
        guard let window else { return }
        await SettingsSheet().run(on: window, settings: stores.settings)
        // 変更を今の窓に反映する
        for pane in panes {
            pane.model.sizeStyle = stores.settings.sizeStyle
            pane.model.showHidden = stores.settings.showHidden
            pane.model.rowStyle = stores.settings.rowStyle
            pane.model.showIcons = stores.settings.showIcons
            pane.refresh()
        }
    }

    /// 一覧の背景の塗り方を今の窓に当てる（設定画面から押された瞬間に呼ばれる）
    func applyRowStyle(_ style: RowStyle) {
        for pane in panes {
            pane.model.rowStyle = style
            pane.refresh()
        }
    }

    /// `draw(_:)` を通らずに色を代入するときは、**窓の明るさを当ててから**引く。
    ///
    /// そうしないと `Palette.color(_:)` が間違った側（ライト / ダーク）の指定を拾う。
    private func withWindowAppearance(_ body: () -> Void) {
        let appearance = window?.effectiveAppearance ?? NSApp.effectiveAppearance
        appearance.performAsCurrentDrawingAppearance(body)
    }

    /// 配色を変えたあと、窓を丸ごと描き直す
    func applyTheme() {
        withWindowAppearance {
            messageView.backgroundColor = Palette.color(.bgMessage)
            messageView.textColor = Palette.color(.textMessage)
            messageScroll.backgroundColor = Palette.color(.bgMessage)
        }
        // 背景色を変えただけでは描き直されないことがあるので、明示的に印を付ける
        messageView.needsDisplay = true
        messageScroll.needsDisplay = true
        for pane in panes { pane.applyTheme() }
        window?.contentView?.needsDisplay = true
    }

    /// アイコンの有無を今の窓に当てる
    func applyShowIcons(_ shows: Bool) {
        for pane in panes {
            pane.model.showIcons = shows
            pane.refresh()
        }
    }

    // MARK: - §3.9 透過・セパレータ・メッセージ窓

    /// 透過の下限。これ以上薄くすると、薄くしすぎたことに気づいても戻す操作が見えなくなる。
    private static let minimumWindowAlpha: CGFloat = 0.3

    private func setWindowAlpha(_ value: CGFloat) {
        guard let window else { return }
        window.alphaValue = min(1.0, max(Self.minimumWindowAlpha, value))
        log(window.alphaValue >= 1.0
            ? "透過を解除しました"
            : "透過: \(Int(window.alphaValue * 100))%")
    }

    private func changeWindowAlpha(by delta: CGFloat) {
        guard let window else { return }
        setWindowAlpha(window.alphaValue + delta)
    }

    /// `c-a-矢印` — 窓の仕切りを動かす。
    /// 左右は 2 つのファイル窓の境目、上下はファイル窓とメッセージ窓の境目。
    private func moveSplitter(_ chord: KeyChord?) {
        guard case .named(let key)? = chord?.key else { return }
        let step: CGFloat = 24

        switch key {
        case .left, .right:
            let width = paneSplit.bounds.width
            guard width > 0 else { return }
            let current = panes[0].frame.width
            let next = current + (key == .right ? step : -step)
            paneSplit.setPosition(min(width - 80, max(80, next)), ofDividerAt: 0)
        case .up, .down:
            let height = outerSplit.bounds.height
            guard height > 0 else { return }
            let current = paneSplit.frame.height
            let next = current + (key == .down ? step : -step)
            outerSplit.setPosition(min(height - 40, max(80, next)), ofDividerAt: 0)
        default:
            return
        }
    }

    /// `s-矢印` — メッセージ窓をスクロールする。
    /// 一覧の側のカーソルは動かさない（長い出力を読みながら一覧を保つため）。
    private func scrollMessages(_ chord: KeyChord?) {
        guard case .named(let key)? = chord?.key else { return }
        let clip = messageScroll.contentView
        var origin = clip.bounds.origin
        let lineHeight: CGFloat = 14
        let documentHeight = messageScroll.documentView?.bounds.height ?? 0
        let documentWidth = messageScroll.documentView?.bounds.width ?? 0

        switch key {
        case .up: origin.y -= lineHeight * 3
        case .down: origin.y += lineHeight * 3
        case .left: origin.x -= lineHeight * 3
        case .right: origin.x += lineHeight * 3
        default: return
        }
        origin.y = min(max(0, documentHeight - clip.bounds.height), max(0, origin.y))
        origin.x = min(max(0, documentWidth - clip.bounds.width), max(0, origin.x))
        clip.scroll(to: origin)
        messageScroll.reflectScrolledClipView(clip)
    }

    // MARK: - §3.10 コンテキストメニュー・情報・ツール

    /// `-` — カーソル位置のものに対するメニュー（右クリックと同じものを出す）
    private func showContextMenu() {
        guard let menu = contextMenu() else { return }
        let listView = activePane.listView
        menu.popUp(positioning: nil,
                   at: NSPoint(x: listView.bounds.minX + 40, y: listView.bounds.minY + 40),
                   in: listView)
    }

    /// 右クリック（と `-`）で出すメニュー。
    ///
    /// **Finder のコンテキストメニューそのものは出せない** — あれは Finder が自分で
    /// 組み立てていて外から取り出す API が無く、Dropbox などが足す項目（Finder 拡張）は
    /// なおさら Finder 専用。ここでは**同じ並びを AfxMac の操作で組み直している**。
    /// 「共有」だけはシステムが組み立てたものをそのまま載せるので、中身は Finder と一致する。
    func contextMenu() -> NSMenu? {
        let model = activePane.model
        guard !model.isInArchive else { log("書庫の中では使えません"); return nil }
        let targets = model.targets
        guard !targets.isEmpty else { log("対象がありません"); return nil }
        let urls = targets.map(\.url)
        let single = targets.count == 1 ? targets.first : nil
        let name = single?.name ?? "\(targets.count) 項目"

        let menu = NSMenu()
        menu.autoenablesItems = false

        func add(_ title: String, _ id: CommandID) {
            let item = NSMenuItem(
                title: title, action: #selector(runContextCommand(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = id.rawValue
            menu.addItem(item)
        }

        add("開く", .execDefault)
        menu.addItem(openWithSubmenu(for: urls))
        if let single, !single.behavesAsDirectory {
            add("クイックルック", .execAlternate)
        }

        menu.addItem(.separator())
        add("情報を見る", .infoInspector)
        add("Finder で表示", .execAssociated)

        menu.addItem(.separator())
        if single != nil { add("名前を変更…", .rename) }
        add("複製", .copyDuplicate)
        add("ゴミ箱に入れる", .deleteTrash)

        menu.addItem(.separator())
        add("コピー", .clipboardCopy)
        let paste = NSMenuItem(
            title: "ペースト", action: #selector(runContextCommand(_:)), keyEquivalent: "")
        paste.target = self
        paste.representedObject = CommandID.clipboardPaste.rawValue
        paste.isEnabled = !FilePasteboard.read().isEmpty
        menu.addItem(paste)

        menu.addItem(.separator())
        add("「\(name)」を圧縮", .packToSelf)

        menu.addItem(.separator())
        add("逆窓へコピー", .copyToOpposite)
        add("逆窓へ移動", .moveToOpposite)

        menu.addItem(.separator())
        // システムが組み立てた「共有」をそのまま載せる（Finder と中身が一致する）
        menu.addItem(NSSharingServicePicker(items: urls).standardShareMenuItem)
        return menu
    }

    private func openWithSubmenu(for urls: [URL]) -> NSMenuItem {
        let submenu = NSMenu()
        for app in NSWorkspace.shared.urlsForApplications(toOpen: urls[0]).prefix(12) {
            let item = NSMenuItem(
                title: FileManager.default.displayName(atPath: app.path),
                action: #selector(openWithChosenApp(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = app
            let icon = NSWorkspace.shared.icon(forFile: app.path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            submenu.addItem(item)
        }
        if submenu.items.isEmpty {
            let none = NSMenuItem(title: "開けるアプリがありません", action: nil, keyEquivalent: "")
            none.isEnabled = false
            submenu.addItem(none)
        }
        let item = NSMenuItem(title: "このアプリケーションで開く", action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    /// メニューの項目は CommandID を持たせて、キーと同じ実行経路に流す。
    /// 二重に実装しないので、キー側を直せばメニューも直る。
    @objc private func runContextCommand(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let id = CommandID.named(raw) else { return }
        perform(id)
    }

    @objc private func openWithChosenApp(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? URL else { return }
        let urls = activePane.model.targets.map(\.url)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.open(
            urls, withApplicationAt: app,
            configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
                guard let error else { return }
                Task { @MainActor in self?.log("開けません: \(error.localizedDescription)") }
            }
    }

    // MARK: - §3.10 クリップボード

    /// `c-C` — 選んだものをクリップボードへ。
    ///
    /// **ファイルそのものとパスの文字列の両方**を載せるので、
    /// Finder に貼れば実体が、エディタに貼ればパスが貼られる（Finder の `⌘C` と同じ）。
    private func copyToClipboard() {
        let model = activePane.model
        // 書庫の中の URL は実在しないので載せられない
        guard !model.isInArchive else {
            log("書庫の中のものは載せられません（C で取り出せます）")
            return
        }
        let targets = model.targets
        guard !targets.isEmpty else { log("対象がありません"); return }

        let urls = targets.map(\.url)
        FilePasteboard.write(urls)
        if urls.count == 1, let only = urls.first {
            log("クリップボードへ: \(only.lastPathComponent)")
        } else {
            log("クリップボードへ: \(urls.count) 項目")
        }
    }

    /// `c-V` / `c-a-V` — クリップボードのファイルを自窓へ。
    ///
    /// 実行はドラッグ & ドロップと同じ経路に載せる（`DropPlanner` → `FileOperationRunner`）。
    /// 進捗・衝突の確認・中止・属性保持がそのまま効き、
    /// 「同じ場所に貼った」も失敗ではなく黙って外れる。
    private func pasteFromClipboard(_ kind: FileOpKind) async {
        let model = activePane.model
        guard !model.isInArchive else { log("書庫の中には貼り付けられません"); return }

        let urls = FilePasteboard.read()
        guard !urls.isEmpty else {
            log("クリップボードにファイルがありません")
            return
        }
        await performDrop(urls, kind: kind, into: model.url)
    }

    /// `s--` — 逆窓へ「落とした」ときと同じ選択肢を出す（コピー / 移動 / エイリアス作成）。
    /// マウスを使わずにドラッグ & ドロップ相当のことをするための入り口。
    private func dropToOpposite() async {
        guard let window else { return }
        let model = activePane.model
        guard !model.isInArchive else { log("書庫の中では使えません（C で取り出せます）"); return }
        let targets = model.targets
        guard !targets.isEmpty else { log("対象がありません"); return }
        let destination = oppositePane.model.url

        let items = [
            AfxMenu.Item(label: "コピー", detail: displayPath(destination)),
            AfxMenu.Item(label: "移動", detail: displayPath(destination)),
            AfxMenu.Item(label: "エイリアスを作成", detail: displayPath(destination)),
        ]
        guard let selection = await AfxMenu().run(
            on: window, title: "\(targets.count) 項目を逆窓へ", items: items) else { return }

        switch selection.index {
        case 0: await transfer(.copy, to: destination)
        case 1: await transfer(.move, to: destination)
        default: await makeAliases(of: targets.map(\.url), in: destination)
        }
    }

    private func makeAliases(of urls: [URL], in destination: URL) async {
        var made = 0
        var failures: [String] = []
        for url in urls {
            do {
                try AliasMaker.make(for: url, in: destination)
                made += 1
            } catch {
                failures.append("\(error)")
            }
        }
        activePane.model.clearMarks()
        var text = "エイリアス: \(made) 件 → \(displayPath(destination))"
        if !failures.isEmpty { text += " / 失敗 \(failures.count) 件" }
        log(text)
        for failure in failures.prefix(5) { log("  \(failure)") }
    }

    /// `/` — このアプリの状態を出す。設定がどこにあるか分からなくなったときの入り口でもある。
    private func showAppInfo() {
        let base = AppPaths.supportDirectory
        var lines = ["=== AfxMac ==="]
        lines.append("  設定の置き場所: \(base.path)")
        lines.append("  実行ファイル:   \(Bundle.main.bundlePath)")

        let map = dispatcher.keyMap
        lines.append("  キー割り当て:   \(map.listing(for: .filer).count) 個"
            + "（前置キー \(map.prefixNames(for: .filer).count) 個）")

        let issues = AppDelegate.shared?.userKeymapIssues ?? []
        lines.append(issues.isEmpty
            ? "  keymap.conf:    読み込み済み（問題なし）"
            : "  keymap.conf:    ⚠︎ 読めない行が \(issues.count) 個")
        for issue in issues.prefix(5) { lines.append("    \(issue)") }

        lines.append("  登録フォルダ:   \(stores.places.places.count) 個"

            + " / パターン: \(stores.patterns.patterns.count) 個")
        lines.append("  画面の明るさ:   \(stores.settings.appearance.label)"
            + " / 一覧の背景: \(stores.settings.rowStyle.label)")

        // 配色は「指定したのに効かない」が起きやすいので、
        // **いま実際に読めている値**を出す。ファイルを見るより確実
        let theme = stores.theme.theme
        let now = ThemeStore.currentAppearance
        var specified: [String] = []
        for slot in ThemeSlot.allCases {
            guard let color = theme.color(slot, now) else { continue }
            specified.append("\(slot.rawValue)=\(color.hex)")
        }
        lines.append("  配色（\(now.rawValue)）: "
            + (specified.isEmpty ? "指定なし（すべて既定）" : "\(specified.count) 個"))
        for entry in specified { lines.append("    \(entry)") }
        lines.append("  実行ファイルの日時: " + Self.buildStamp())
        lines.append("  フルディスクアクセス: "
            + (FullDiskAccess.isGranted ? "許可されています" : "⚠︎ 未許可"))
        log(lines.joined(separator: "\n"))
    }

    /// 実行ファイルの更新日時。**古いビルドを動かしていないか**を確かめるため。
    private static func buildStamp() -> String {
        let url = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        guard let date = try? url.resourceValues(
            forKeys: [.contentModificationDateKey]).contentModificationDate else { return "不明" }
        return longDateFormatter.string(from: date)
    }

    /// `s-/` — この Mac について。
    /// システム設定の「情報」を開く。開けない環境ではシステム情報.app に落とす。
    private func openSystemInfo() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension"),
           NSWorkspace.shared.open(url) {
            return
        }
        openApp("/System/Applications/Utilities/System Information.app")
    }

    private func openApp(_ path: String) {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else {
            log("見つかりません: \(path)")
            return
        }
        NSWorkspace.shared.openApplication(
            at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
                guard let error else { return }
                Task { @MainActor in self?.log("開けません: \(error.localizedDescription)") }
            }
    }

    // MARK: - §3.14 ヘルプ

    /// `s-F1` — ファンクションキーの割り当てだけを出す。
    /// F キーは外部ツール連携を書き込む場所なので、何を割り当てたか見失いやすい。
    private func showFunctionKeyHelp() {
        var lines = ["=== ファンクションキー ==="]
        for item in dispatcher.keyMap.listing(for: .filer) {
            guard case .named(let key) = item.chord.key,
                  key.token.hasPrefix("F"), key.token.count >= 2,
                  key.token.dropFirst().allSatisfy(\.isNumber) else { continue }
            lines.append("  \(item.chord.displayString.padding(toLength: 10, withPad: " ", startingAt: 0))"
                + describe(item.binding))
        }
        if lines.count == 1 { lines.append("  （割り当てはありません）") }
        lines.append("  keymap.conf に書けば増やせます（⌘⇧Z）")
        log(lines.joined(separator: "\n"))
    }

    /// `c-s-a-<キー>` — そのキーが何をするかを出す。
    ///
    /// あふw は「ヘルプを出して Enter でそのまま発行」まで面倒を見るが、
    /// ここは**調べるだけ**にしてある（発行するなら、そのキーをそのまま押せばよい）。
    private func showHelp(for chord: KeyChord?) {
        guard let chord else { return }
        // ⌘⇧⌥ を外した「素のキー」が何に割り当たっているかを見る
        let bare = KeyChord(chord.key, [])
        let map = dispatcher.keyMap
        var lines = ["=== \(bare.displayString) は何をするか ==="]

        var found = false
        for modifiers in Self.helpModifierSets {
            let candidate = KeyChord(chord.key, modifiers)
            guard let binding = map.binding(for: candidate, in: .filer) else { continue }
            found = true
            lines.append("  \(candidate.displayString.padding(toLength: 10, withPad: " ", startingAt: 0))"
                + describe(binding))
        }
        if !found { lines.append("  （このキーには何も割り当てられていません）") }
        log(lines.joined(separator: "\n"))
    }

    /// ヘルプで舐める修飾キーの組み合わせ。既定キーマップが実際に使っているものだけ。
    private static let helpModifierSets: [KeyChord.Modifiers] = [
        [], [.shift], [.option], [.control],
        [.command, .shift], [.command, .option],
        [.command, .shift, .option], [.command, .option, .control],
    ]

    private func describe(_ binding: Binding) -> String {
        switch binding {
        case .command(let id): id.rawValue
        case .prefix(let name): "→ 前置キー [\(name)]"
        case .macro(let text): text
        }
    }

    /// `c-a-.` — 一覧の背景を 一色 ⇔ 1 行おき で切り替える
    private func toggleRowStyle() {
        let next: RowStyle = stores.settings.rowStyle == .plain ? .striped : .plain
        stores.settings.rowStyle = next        // didSet が settings.conf に書く
        AppDelegate.shared?.applyRowStyle()
        log("一覧の背景: \(next.label)")
    }

    /// `c-a-Z` — 画面の明るさを システム → ライト → ダーク と回す。
    ///
    /// 設定画面（`Z`）を開かずに切り替えられるようにしてある。
    /// 昼と夜で変えるものなので、1 打で往復できた方がよい。
    private func cycleAppearance() {
        let all = AppearanceMode.allCases
        let current = stores.settings.appearance
        let index = all.firstIndex(of: current) ?? 0
        let next = all[(index + 1) % all.count]
        stores.settings.appearance = next     // didSet が settings.conf に書く
        AppDelegate.shared?.applyAppearance()
        log("画面の明るさ: \(next.label)")
    }

    /// `c-s-Z` — 設定ファイルをエディタで開く
    private func openConfigFile() async {
        guard let window else { return }
        let names = ["keymap.conf", "settings.conf", "theme.conf", "places.conf",
                     "patterns.conf", "launcher.menu", "command.menu", "afxtest.menu"]
        let base = AppPaths.supportDirectory
        let items = names.map {
            AfxMenu.Item(label: $0, detail: base.appendingPathComponent($0).path)
        }
        guard let selection = await AfxMenu().run(
            on: window, title: "設定ファイルを開く", items: items) else { return }

        let url = base.appendingPathComponent(names[selection.index])
        if !FileManager.default.fileExists(atPath: url.path) {
            try? Data().write(to: url)
        }
        if let editor = editorURL() {
            NSWorkspace.shared.open([url], withApplicationAt: editor,
                                    configuration: NSWorkspace.OpenConfiguration(),
                                    completionHandler: nil)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - ファイル操作

    /// 非同期のコマンドを 1 本ずつ走らせる。終わったら必ず両窓を読み直す。
    private func run(_ body: @escaping () async -> Void) {
        guard !isOperationRunning else {
            log("実行中の操作があります。終わるまでお待ちください")
            return
        }
        isOperationRunning = true
        Task { @MainActor in
            await body()
            isOperationRunning = false
            for pane in panes { pane.model.reload() }
            refreshAll()
        }
    }

    /// 操作対象。マークがあればそれ、無ければカーソル位置の 1 件。
    private func currentTargets() -> [URL] {
        activePane.model.targets.map(\.url)
    }

    private func transfer(_ kind: FileOpKind, to destination: URL) async {
        // 書庫の中からのコピーは「取り出し」。移動はできない。
        if activePane.model.isInArchive {
            guard kind == .copy else { log("書庫の中からは移動できません（C で取り出せます）"); return }
            await extractSelection(to: destination)
            return
        }
        let sources = currentTargets()
        guard !sources.isEmpty else { log("対象がありません"); return }
        guard let window else { return }

        // 削除ほどではないが、件数が多いときは一応確認する
        if sources.count >= 20 {
            let ok = await Sheets.confirm(
                on: window,
                title: "\(sources.count) 件を\(kind.label)します",
                message: "移動先: \(displayPath(destination))",
                confirmTitle: kind.label,
                isDestructive: false)
            guard ok else { log("中止しました"); return }
        }

        let coordinator = FileOperationCoordinator(window: window)
        let summary = await coordinator.run(
            FileOpRequest(kind: kind, sources: sources, destinationDirectory: destination))

        activePane.model.clearMarks()
        log(summary.describe(kind) + "  → \(displayPath(destination))"
            + Self.duplicateNote(kind: kind, from: sources, to: destination))
        await reportFailures(summary, window: window)
    }

    /// 同じ場所へのコピーは名前が変わるので、そのことを言う。
    /// 黙って `_copy` が増えると「なぜ名前が違う」と迷う。
    private static func duplicateNote(kind: FileOpKind, from sources: [URL], to destination: URL) -> String {
        guard kind == .copy,
              sources.contains(where: {
                  $0.deletingLastPathComponent().standardizedFileURL.path
                      == destination.standardizedFileURL.path
              }) else { return "" }
        return "（同じ場所なので \(CopyName.suffix) を付けて複製しました）"
    }

    private func transferToCursorDirectory(_ kind: FileOpKind) async {
        guard let entry = activePane.model.cursorEntry, entry.behavesAsDirectory, !entry.isParent else {
            log("カーソルをディレクトリに合わせてください")
            return
        }
        // カーソル上のディレクトリ自身は対象から外す
        let sources = currentTargets().filter { $0 != entry.url }
        guard !sources.isEmpty else { log("対象がありません"); return }
        guard let window else { return }

        let coordinator = FileOperationCoordinator(window: window)
        let summary = await coordinator.run(
            FileOpRequest(kind: kind, sources: sources, destinationDirectory: entry.url))
        activePane.model.clearMarks()
        log(summary.describe(kind) + "  → \(entry.name)/")
        await reportFailures(summary, window: window)
    }

    private func transferToChosen(_ kind: FileOpKind) async {
        guard let window else { return }
        guard let destination = await Sheets.chooseDirectory(
            on: window, prompt: kind.label, startAt: oppositePane.model.url) else { return }
        await transfer(kind, to: destination)
    }

    private func delete(permanently: Bool) async {
        guard !activePane.model.isInArchive else { log("書庫の中では削除できません"); return }
        let targets = currentTargets()
        guard !targets.isEmpty else { log("対象がありません"); return }
        guard let window else { return }

        let names = targets.prefix(10).map(\.lastPathComponent).joined(separator: "\n")
        let more = targets.count > 10 ? "\n… ほか \(targets.count - 10) 件" : ""

        let ok = await Sheets.confirm(
            on: window,
            title: permanently
                ? "\(targets.count) 件を完全に削除します"
                : "\(targets.count) 件をゴミ箱に入れます",
            message: permanently
                ? "ゴミ箱を経由せずに消すため、元に戻せません。\n\n\(names)\(more)"
                : "\(names)\(more)",
            confirmTitle: permanently ? "完全に削除" : "ゴミ箱に入れる",
            isDestructive: permanently)
        guard ok else { log("中止しました"); return }

        let summary = permanently
            ? Deleter.removePermanently(targets)
            : Deleter.moveToTrash(targets)

        activePane.model.clearMarks()
        log("\(permanently ? "完全削除" : "ゴミ箱へ"): \(summary.succeeded) 件"
            + (summary.failures.isEmpty ? "" : " / 失敗 \(summary.failures.count) 件"))
        await reportFailures(summary, window: window)
    }

    private func makeDirectory() async {
        guard !activePane.model.isInArchive else { log("書庫の中では作成できません"); return }
        guard let window else { return }
        guard let name = await Sheets.textInput(
            on: window, title: "ディレクトリを作成",
            message: displayPath(activePane.model.url),
            confirmTitle: "作成") else { return }

        let url = activePane.model.url.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            log("作成しました: \(name)")
            activePane.model.reload()
            if let index = activePane.model.entries.firstIndex(where: { $0.name == name }) {
                activePane.model.setCursor(index)
            }
        } catch {
            log("作成できません: \(error.localizedDescription)")
        }
    }

    /// マークしたファイルを、新しく作ったディレクトリへまとめて移動する（`s-K`）
    private func moveIntoNewDirectory() async {
        let sources = currentTargets()
        guard !sources.isEmpty else { log("対象がありません"); return }
        guard let window else { return }
        guard let name = await Sheets.textInput(
            on: window, title: "\(sources.count) 件をまとめるディレクトリ名",
            message: displayPath(activePane.model.url),
            confirmTitle: "作成して移動") else { return }

        let destination = activePane.model.url.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        } catch {
            log("作成できません: \(error.localizedDescription)")
            return
        }

        let coordinator = FileOperationCoordinator(window: window)
        let summary = await coordinator.run(
            FileOpRequest(kind: .move, sources: sources, destinationDirectory: destination))
        activePane.model.clearMarks()
        log(summary.describe(.move) + "  → \(name)/")
        await reportFailures(summary, window: window)
    }

    private func renameCursorEntry(keepingOriginal: Bool) async {
        guard !activePane.model.isInArchive else { log("書庫の中ではリネームできません"); return }
        guard let entry = activePane.model.cursorEntry, !entry.isParent else { return }
        guard let window else { return }

        guard let newName = await Sheets.textInput(
            on: window,
            title: keepingOriginal ? "リネームしてコピー" : "リネーム",
            message: entry.name,
            initial: entry.name,
            confirmTitle: keepingOriginal ? "コピー" : "変更",
            selectStemOnly: true) else { return }

        guard newName != entry.name else { return }
        guard !newName.contains("/") else { log("名前に / は使えません"); return }

        let destination = activePane.model.url.appendingPathComponent(newName)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            log("『\(newName)』は既にあります")
            return
        }

        if keepingOriginal {
            // コピー処理に載せる。`FileCopier.copyFile` はファイル 1 個用で、
            // フォルダに使うと空のフォルダだけ作って成功を返してしまう
            let coordinator = FileOperationCoordinator(window: window)
            let summary = await coordinator.run(FileOpRequest(
                kind: .copy, sources: [entry.url],
                destinationDirectory: activePane.model.url, rootName: newName))
            log("\(entry.name) → \(newName)  " + summary.describe(.copy))
            await reportFailures(summary, window: window)
        } else {
            do {
                try FileManager.default.moveItem(at: entry.url, to: destination)
                log("\(entry.name) → \(newName)")
            } catch {
                log("失敗しました: \(error)")
                return
            }
        }
        activePane.model.reload()
        if let index = activePane.model.entries.firstIndex(where: { $0.name == newName }) {
            activePane.model.setCursor(index)
        }
        activePane.refresh()
    }

    private func renameBatch() async {
        let targets = activePane.model.targets
        guard !targets.isEmpty else { log("対象がありません"); return }
        guard let window else { return }

        let existing = Set(activePane.model.entries.filter { !$0.isParent }.map(\.name))
        let sheet = BatchRenameSheet()
        guard let pairs = await sheet.run(
            on: window, names: targets.map(\.name), existingNames: existing) else { return }

        let summary = BatchRename.apply(pairs, in: activePane.model.url)
        activePane.model.clearMarks()
        log("一括リネーム: \(summary.succeeded) 件"
            + (summary.failures.isEmpty ? "" : " / 失敗 \(summary.failures.count) 件"))
        await reportFailures(summary, window: window)
    }

    private func reportFailures(_ summary: OperationSummary, window: NSWindow) async {
        guard !summary.failures.isEmpty else { return }
        let detail = summary.failures.prefix(10)
            .map { "・\($0.url.lastPathComponent): \($0.message)" }
            .joined(separator: "\n")
        for failure in summary.failures {
            log("失敗 \(failure.url.lastPathComponent): \(failure.message)")
        }
        await Sheets.report(
            on: window, title: "\(summary.failures.count) 件に失敗しました", message: detail)
    }

    /// ホーム配下を ~ に短縮した表示用パス
    private func displayPath(_ url: URL) -> String {
        let home = NSHomeDirectory()
        let path = url.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    // MARK: - ディレクトリ監視

    private func directoryChanged(at index: Int) {
        guard panes.indices.contains(index), !panes[index].model.isInArchive else { return }
        panes[index].model.reload()
        panes[index].refresh()
    }

    /// 表示中のディレクトリが変わったら監視対象を張り替える
    private func updateWatchers() {
        for (index, pane) in panes.enumerated() {
            // 書庫の中は監視しない（実ディレクトリではないため）
            guard !pane.model.isInArchive else { continue }
            let url = pane.model.url
            guard watchedURLs[index] != url else { continue }
            watchedURLs[index] = url
            watchers[index].watch(url)
        }
    }

    // MARK: - 個別動作

    private func execute(alternate: Bool) {
        guard let entry = activePane.model.cursorEntry else { return }

        // 書庫の中にいるときは、そちらの流儀で辿る
        if activePane.model.isInArchive {
            interactive { await self.openInsideArchive(entry) }
            return
        }

        // 書庫の上で Enter を押したら中に入る（あふw の仮想ディレクトリ）
        if !alternate, !entry.isParent, !entry.behavesAsDirectory,
           ArchiveFormat.isArchive(entry.url) {
            interactive {
                await self.enterArchive(ArchiveContext(archiveURL: entry.url))
            }
            return
        }

        if entry.behavesAsDirectory {
            // ".." のときは FileEntry.parent が親の URL を持っている
            if alternate {
                // s-Enter: 逆窓で開く
                oppositePane.model.navigate(to: entry.url)
                log("逆窓で開きました: \(entry.url.lastPathComponent)")
            } else {
                activePane.model.navigate(to: entry.url)
            }
            return
        }

        if alternate {
            // s-Enter: QuickLook で中身だけ覗く。もう一度押すと閉じる。
            QuickLookPreview.toggle()
            return
        }
        NSWorkspace.shared.open(entry.url)
    }

    private func openWithFinder() {
        guard let entry = activePane.model.cursorEntry, !entry.isParent else { return }
        NSWorkspace.shared.open(entry.url)
    }

    private func applySort(_ key: SortKey, ascending: Bool? = nil, forceToggle: Bool = false) {
        let model = activePane.model
        var order = model.sortOrder
        if let ascending {
            order.key = key
            order.ascending = ascending
        } else if forceToggle || order.key == key {
            // 同じ属性をもう一度選んだら昇順・降順を反転する
            order.key = key
            order.ascending.toggle()
        } else {
            order.key = key
            order.ascending = true
        }
        model.sortOrder = order
        log("ソート: \(order.label)")
    }

    private func setColumns(_ count: Int) {
        activePane.model.columns = count
        activePane.listView.scrollCursorIntoView()
        log("分割表示: \(count) 列")
    }

    private func changeFontSize(by delta: CGFloat) {
        let model = activePane.model
        model.fontSize = min(28, max(8, model.fontSize + delta))
        activePane.listView.scrollCursorIntoView()
    }

    private func maximizeActivePane() {
        let width = paneSplit.bounds.width
        paneSplit.setPosition(activeSide == .left ? width : 0, ofDividerAt: 0)
    }

    private func equalizePanes() {
        paneSplit.setPosition(paneSplit.bounds.width / 2, ofDividerAt: 0)
    }

    private func setMessageRatio(_ topRatio: CGFloat) {
        guard let height = window?.contentView?.bounds.height else { return }
        outerSplit.setPosition(height * topRatio, ofDividerAt: 0)
    }

    private func showHelp() {
        var lines = ["=== filer モード キー割り当て（Phase 1） ==="]
        for item in dispatcher.keyMap.listing(for: .filer) {
            let action: String
            switch item.binding {
            case .command(let id): action = id.rawValue
            case .prefix(let name): action = "→ 前置キー [\(name)]"
            case .macro(let text): action = text
            }
            lines.append("  \(item.chord.displayString.padding(toLength: 10, withPad: " ", startingAt: 0))\(action)")
        }
        lines.append("=== 前置キー [sort] ===")
        for item in dispatcher.keyMap.prefixListing(for: .filer, prefix: "sort") {
            if case .command(let id) = item.binding {
                lines.append("  S \(item.chord.token)  \(id.rawValue)")
            }
        }
        log(lines.joined(separator: "\n"))
    }

    // MARK: - フルディスクアクセス

    private func checkFullDiskAccess() {
        // スナップショットを撮るときは邪魔なので出さない（見たいのは後ろの画面）
        guard ProcessInfo.processInfo.environment["AFXMAC_SNAPSHOT"] == nil else { return }
        guard !FullDiskAccess.isGranted else { return }
        log("⚠︎ フルディスクアクセスが未許可です。~/Library などが読めません。")

        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            let alert = NSAlert()
            alert.messageText = "フルディスクアクセスを許可してください"
            alert.informativeText = """
                AfxMac は ~/Library や他のユーザ領域を辿るため、フルディスクアクセスが必要です。
                未許可のままでも起動しますが、一部のディレクトリが空に見えます。

                システム設定を開いたら、リストに AfxMac を追加して有効にし、アプリを再起動してください。
                """
            alert.addButton(withTitle: "システム設定を開く")
            alert.addButton(withTitle: "あとで")
            alert.beginSheetModal(for: window) { response in
                if response == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(FullDiskAccess.settingsURL)
                }
            }
        }
    }

    // MARK: - QuickLook

    /// プレビュー対象はカーソル位置の 1 件。
    /// マークした全部ではなくカーソル 1 件にしているのは、
    /// 「カーソルを動かすと中身が切り替わる」動きをそのまま残したいため。
    private var previewURL: URL? {
        guard let entry = activePane.model.cursorEntry, !entry.isParent else { return nil }
        return entry.url
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    // NSResponder 側のこの 2 つは @MainActor が付いていないので nonisolated 扱いになる。
    // AppKit は必ずメインスレッドから呼ぶため assumeIsolated で受ける。
    override nonisolated func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            panel.dataSource = self
            panel.delegate = self
        }
    }

    override nonisolated func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            panel.dataSource = nil
            panel.delegate = nil
            window?.makeFirstResponder(activePane.listView)
        }
    }

    // MARK: - メッセージ窓

    private func log(_ text: String) {
        messageView.string += (messageView.string.isEmpty ? "" : "\n") + text
        messageView.scrollToEndOfDocument(nil)
    }
}

// MARK: - QuickLook のデータ源とキー転送

// QLPreviewPanel の 2 つのプロトコルは SDK 側が @MainActor を付けていないため、
// そのままでは @MainActor のクラスから準拠できない。
// AppKit は必ずメインスレッドから呼ぶので @preconcurrency で受ける。
extension MainWindowController: @preconcurrency QLPreviewPanelDataSource,
                                @preconcurrency QLPreviewPanelDelegate {

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        previewURL == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        previewURL as NSURL?
    }

    /// プレビューを開いたままファイラを操作できるように、
    /// QuickLook が使わなかったキーを自分のディスパッチャへ流す。
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        // Esc はプレビューを閉じる（QuickLook 自身の既定動作に任せる）
        if event.keyCode == 53 { return false }
        return listView(activePane.listView, handle: event)
    }
}
