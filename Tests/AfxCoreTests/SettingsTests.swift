import Foundation
import Testing
@testable import AfxCore

@Suite("設定ファイルの読み書き")
struct SettingsTests {

    private func scratch() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxMacSettings-\(UUID().uuidString)")
            .appendingPathComponent("settings.conf")
    }

    @Test("初回は既定値がそのまま書き出される")
    func writesDefaultsOnFirstRun() throws {
        let url = scratch()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let settings = Settings(fileURL: url)
        #expect(settings.appearance == .system)
        #expect(FileManager.default.fileExists(atPath: url.path))

        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("appearance = system"))
    }

    @Test("画面の明るさが往復する", arguments: AppearanceMode.allCases)
    func appearanceRoundTrips(mode: AppearanceMode) throws {
        let url = scratch()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let written = Settings(fileURL: url)
        written.appearance = mode          // didSet が書き出す

        let readBack = Settings(fileURL: url)
        #expect(readBack.appearance == mode)
    }

    @Test("知らない値はシステムに従うほうへ倒す")
    func unknownAppearanceFallsBack() throws {
        let url = scratch()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "appearance = midnight\n".write(to: url, atomically: true, encoding: .utf8)

        // 打ち間違いで真っ黒になったり起動しなくなったりしない
        #expect(Settings(fileURL: url).appearance == .system)
    }

    @Test("他の設定を変えても明るさが巻き添えで消えない")
    func appearanceSurvivesOtherEdits() throws {
        let url = scratch()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let settings = Settings(fileURL: url)
        settings.appearance = .dark
        settings.showHidden = true
        settings.sizeStyle = .raw

        let readBack = Settings(fileURL: url)
        #expect(readBack.appearance == .dark)
        #expect(readBack.showHidden)
        #expect(readBack.sizeStyle == .raw)
    }

    @Test("一覧の背景が往復する", arguments: RowStyle.allCases)
    func rowStyleRoundTrips(style: RowStyle) throws {
        let url = scratch()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let written = Settings(fileURL: url)
        written.rowStyle = style

        #expect(Settings(fileURL: url).rowStyle == style)
    }

    @Test("一覧の背景も、知らない値は一色に倒す")
    func unknownRowStyleFallsBack() throws {
        let url = scratch()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "rowStyle = rainbow\n".write(to: url, atomically: true, encoding: .utf8)

        #expect(Settings(fileURL: url).rowStyle == .plain)
    }

    @Test("既定は一色（縞は自分で選ぶもの）")
    func defaultIsPlain() throws {
        let url = scratch()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(Settings(fileURL: url).rowStyle == .plain)
    }

    @Test("三択が想定どおりの順で回る")
    func cycleOrder() {
        // c-a-Z はこの順で回す。表示名もここで決まる
        #expect(AppearanceMode.allCases == [.system, .light, .dark])
        #expect(AppearanceMode.dark.label == "ダーク")
        #expect(RowStyle.allCases == [.plain, .striped])
    }
}
