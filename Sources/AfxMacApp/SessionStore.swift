import AfxCore
import Foundation

/// 窓の状態をディスクに残す。
///
/// - 終了時の状態（`last`）: 次の起動でそのまま戻す
/// - 番号付きの保存（`4`〜`9`）: あふw の「両窓の状態の保存」
@MainActor
final class SessionStore {

    /// あふw に合わせて 4〜9 の 6 枠
    static let slots = 4...9

    private let fileURL: URL
    private var slotStates: [Int: WindowState] = [:]
    private var lastState: WindowState?

    private struct Payload: Codable {
        var slots: [String: WindowState]
        var last: WindowState?
    }

    init(fileURL: URL) {
        self.fileURL = fileURL
        load()
    }

    // MARK: - 番号付きの保存

    func state(for slot: Int) -> WindowState? { slotStates[slot] }

    func save(_ state: WindowState, to slot: Int) {
        slotStates[slot] = state
        persist()
    }

    /// 保存済みの枠を、番号順に返す
    func savedSlots() -> [(slot: Int, state: WindowState)] {
        Self.slots.compactMap { slot in
            slotStates[slot].map { (slot, $0) }
        }
    }

    // MARK: - 終了時の状態

    var lastSession: WindowState? { lastState }

    func rememberLast(_ state: WindowState) {
        lastState = state
        persist()
    }

    // MARK: - 読み書き

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: fileURL),
              let payload = try? decoder.decode(Payload.self, from: data) else { return }
        slotStates = payload.slots.reduce(into: [:]) { result, pair in
            if let slot = Int(pair.key) { result[slot] = pair.value }
        }
        lastState = payload.last
    }

    private func persist() {
        let payload = Payload(
            slots: slotStates.reduce(into: [:]) { $0[String($1.key)] = $1.value },
            last: lastState)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
