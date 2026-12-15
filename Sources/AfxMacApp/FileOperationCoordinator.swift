import AppKit
import AfxFileOps

/// ファイル操作 1 回分の面倒を見る。
///
/// `FileOperationUI` のメソッドは `async` なので、この型は `@MainActor` のままでよい。
/// 実処理（`FileOperationRunner.run`）は nonisolated なのでバックグラウンドで回り、
/// 進捗表示と衝突の問い合わせのときだけメインへ戻ってくる。
@MainActor
final class FileOperationCoordinator: FileOperationUI {

    private let window: NSWindow
    private let sheet = ProgressSheet()
    private var task: Task<OperationSummary, Never>?

    init(window: NSWindow) {
        self.window = window
    }

    /// 実行して結果の要約を返す。呼ぶ側はこれを待つだけでよい。
    func run(_ request: FileOpRequest) async -> OperationSummary {
        sheet.begin(on: window, title: "\(request.kind.label)しています…") { [weak self] in
            // 「中止」ボタン。Task を畳んで runner のループを抜けさせる。
            self?.task?.cancel()
        }
        defer {
            sheet.end()
            task = nil
        }

        let task = Task { await FileOperationRunner.run(request, ui: self) }
        self.task = task
        return await task.value
    }

    // MARK: - FileOperationUI

    func report(progress: OperationProgress) async {
        sheet.update(progress)
    }

    func resolveConflict(source: URL, destination: URL) async -> ConflictResponse {
        // 問い合わせの間は進捗シートを引っ込めて、確認シートを前に出す
        sheet.end()
        defer {
            sheet.begin(on: window, title: "続けています…") { [weak self] in self?.task?.cancel() }
        }
        return await Sheets.conflict(on: window, source: source, destination: destination)
    }
}
