import AppKit
import AfxCore

/// 片側の窓。パス表示 + 一覧 + ステータス行。
@MainActor
final class PaneView: NSView {
    let model: PaneModel
    let listView = AfxListView(frame: .zero)

    private let header = PaneHeaderView()
    private let columnHeader = PaneColumnHeaderView()
    private let statusLabel = PaneView.makeLabel(bold: false)
    /// 表示領域どうしの仕切り。ラベル行の下と、ステータス行の上
    private let underLabels = HairlineView()
    private let aboveStatus = HairlineView()

    var isActivePane: Bool = false {
        didSet {
            listView.isActivePane = isActivePane
            updateChrome()
        }
    }

    init(model: PaneModel) {
        self.model = model
        super.init(frame: .zero)
        listView.model = model
        columnHeader.model = model
        // スクロールバーが出入りしたら、ラベル行にも同じ幅を空けてもらう
        listView.onGutterChange = { [weak self] gutter in
            self?.columnHeader.rightInset = gutter
        }
        header.identifier = NSUserInterfaceItemIdentifier("paneHeader")

        let stacked: [NSView] = [header, columnHeader, underLabels, listView,
                                 aboveStatus, statusLabel]
        for view in stacked {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        // 上から パス帯 / ラベル行 / 一覧 / ステータス行。
        // 領域どうしは 1pt の線で仕切り、**隙間は空けない**（Marta と同じ詰め方）。
        // 隙間を空けると、線と線の間に下地が覗いて散らかって見える。
        var constraints: [NSLayoutConstraint] = [
            header.topAnchor.constraint(equalTo: topAnchor),
            header.heightAnchor.constraint(equalToConstant: PaneHeaderView.preferredHeight),

            columnHeader.topAnchor.constraint(equalTo: header.bottomAnchor),
            columnHeader.heightAnchor.constraint(
                equalToConstant: PaneColumnHeaderView.preferredHeight),

            underLabels.topAnchor.constraint(equalTo: columnHeader.bottomAnchor),
            underLabels.heightAnchor.constraint(equalToConstant: HairlineView.thickness),

            listView.topAnchor.constraint(equalTo: underLabels.bottomAnchor),
            listView.bottomAnchor.constraint(equalTo: aboveStatus.topAnchor),

            aboveStatus.heightAnchor.constraint(equalToConstant: HairlineView.thickness),
            aboveStatus.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -2),

            statusLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            statusLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            statusLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
        ]
        // 幅いっぱいに広げるものはまとめて
        for view in [header, columnHeader, underLabels, listView, aboveStatus] {
            constraints.append(view.leadingAnchor.constraint(equalTo: leadingAnchor))
            constraints.append(view.trailingAnchor.constraint(equalTo: trailingAnchor))
        }
        NSLayoutConstraint.activate(constraints)

        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 下端のステータス行が載る帯を自分で塗る。
    ///
    /// 塗らないと下地が透けるが、**ライトのときは白い下地に白いままで気づけなかった**。
    /// ダークにした途端、ここだけ白い帯として残る。
    /// `dirtyRect` をそのまま塗ってはいけない（bounds より大きい矩形が来る）。
    override func draw(_ dirtyRect: NSRect) {
        // 見えるのは下端のステータス行が載る帯（それ以外は一覧が覆う）
        Palette.color(.bgStatus).setFill()
        bounds.intersection(dirtyRect).fill()
    }

    /// 配色を変えたあと、この窓の全部を描き直す
    func applyTheme() {
        // 文字色の代入も描画の外なので、窓の明るさを当ててから引く
        let appearance = window?.effectiveAppearance ?? NSApp.effectiveAppearance
        appearance.performAsCurrentDrawingAppearance {
            statusLabel.textColor = Palette.color(.textStatus)
        }
        for view in [header, columnHeader, underLabels, listView, aboveStatus] as [NSView] {
            view.needsDisplay = true
        }
        needsDisplay = true
    }

    func containsHeader(_ view: PaneHeaderView) -> Bool { header === view }

    /// パンくずを押されたときの受け口。窓を束ねている側が受け取る
    var headerDelegate: PaneHeaderViewDelegate? {
        get { header.delegate }
        set { header.delegate = newValue }
    }

    func refresh() {
        // 左右どちらの窓も、常に絶対パスを出す
        header.path = model.displayPath
        // 書庫の中のパスは実在しないので押しても飛べない
        header.isClickable = !model.isInArchive
        statusLabel.stringValue = model.summary
        listView.scrollCursorIntoView()
        columnHeader.rightInset = listView.scrollerGutter
        listView.needsDisplay = true
        // 並べ替えの矢印と桁割りが変わることがあるので、ラベル行も描き直す
        columnHeader.needsDisplay = true
        updateChrome()
    }

    private func updateChrome() {
        header.isActivePane = isActivePane
    }

    private static func makeLabel(bold: Bool) -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.font = .monospacedSystemFont(ofSize: 11, weight: bold ? .semibold : .regular)
        // パスは頭を削る。末尾（いま居るフォルダ名）が最後まで残るようにするため。
        label.lineBreakMode = bold ? .byTruncatingHead : .byTruncatingTail
        // 実際の色は applyTheme() が窓の明るさを当ててから入れ直す
        label.textColor = bold ? .labelColor : .secondaryLabelColor
        return label
    }
}
