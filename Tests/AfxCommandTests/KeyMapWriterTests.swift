import Foundation
import Testing
@testable import AfxCommand

/// 初回に置く `keymap.conf` には既定の割り当てをそのまま書き出す。
/// 書き出したものを読み戻して**元と一致しない**と、
/// 配布した雛形がそのままユーザのキー設定を壊すことになる。
@Suite("既定キーマップの書き出しと読み戻し")
struct KeyMapWriterTests {

    private var defaults: KeyMap { DefaultKeyMap.make() }
    private var text: String { KeyMapWriter.conf(for: DefaultKeyMap.make()) }

    @Test("書き出したものが読める（読めない行が 1 つも無い）")
    func parsesCleanly() {
        let result = KeymapParser.parse(text)
        #expect(result.issues.isEmpty, "読めない行: \(result.issues.map(\.description))")
    }

    @Test("通常の割り当てが 1 つ残らず往復する")
    func normalBindingsRoundTrip() {
        let parsed = KeymapParser.parse(text).keyMap
        let original = defaults

        for item in original.listing(for: .filer) {
            #expect(parsed.binding(for: item.chord, in: .filer) == item.binding,
                    "\(item.chord.token) が往復していない")
        }
        // 数も一致（余計な行が増えていない）
        #expect(parsed.listing(for: .filer).count == original.listing(for: .filer).count)
    }

    @Test("2 ストロークが往復する")
    func prefixBindingsRoundTrip() {
        let parsed = KeymapParser.parse(text).keyMap
        let original = defaults

        #expect(!original.prefixNames(for: .filer).isEmpty)
        for name in original.prefixNames(for: .filer) {
            let before = original.prefixListing(for: .filer, prefix: name)
            let after = parsed.prefixListing(for: .filer, prefix: name)
            #expect(after.count == before.count, "前置キー \(name) の数が違う")
            for item in before {
                #expect(parsed.binding(for: item.chord, in: .filer, under: name) == item.binding,
                        "\(name) \(item.chord.token) が往復していない")
            }
        }
    }

    @Test("英数字のまとめ割り当てが往復する")
    func wildcardRoundTrips() throws {
        let parsed = KeymapParser.parse(text).keyMap
        #expect(parsed.binding(for: try KeyChord.parse("^-a"), in: .filer)
                == .command(.jumpFirstChar))
        #expect(parsed.binding(for: try KeyChord.parse("^-7"), in: .filer)
                == .command(.jumpFirstChar))
    }

    @Test("全 CommandID が書き出しに現れる")
    func everyCommandAppears() {
        let parsed = KeymapParser.parse(text).keyMap
        var reachable = Set<CommandID>()
        for item in parsed.listing(for: .filer) {
            if case .command(let id) = item.binding { reachable.insert(id) }
        }
        for name in parsed.prefixNames(for: .filer) {
            for item in parsed.prefixListing(for: .filer, prefix: name) {
                if case .command(let id) = item.binding { reachable.insert(id) }
            }
        }
        for item in parsed.wildcardListing(for: .filer) {
            if case .command(let id) = item.binding { reachable.insert(id) }
        }
        let missing = Set(CommandID.allCases).subtracting(reachable)
        #expect(missing.isEmpty, "書き出しに出てこない: \(missing.map(\.rawValue).sorted())")
    }

    @Test("既定に重ねても何も変わらない")
    func mergingBackIsANoOp() {
        var map = DefaultKeyMap.make()
        map.merge(KeymapParser.parse(text).keyMap)

        let before = defaults.listing(for: .filer)
        let after = map.listing(for: .filer)
        #expect(after.count == before.count)
        for item in before {
            #expect(map.binding(for: item.chord, in: .filer) == item.binding,
                    "\(item.chord.token) が変わってしまった")
        }
    }

    @Test("キー自体が記号のものも書けて読み戻せる")
    func symbolKeysSurviveTheRoundTrip() throws {
        // 過去に `c-=` が「最初の = で行を切る」実装のせいで書けなかった。
        // キー本体が `=` や `-` のものは、同じ穴に落ちやすいので名指しで押さえておく。
        for token in ["c-=", "c--", "a--"] {
            let chord = try KeyChord.parse(token)
            let original = try #require(
                DefaultKeyMap.make().binding(for: chord, in: .filer),
                "\(token) が既定キーマップに無い")
            #expect(text.contains(token), "\(token) が書き出されていない")

            let readBack = KeymapParser.parse(text).keyMap
            #expect(readBack.binding(for: chord, in: .filer) == original,
                    "\(token) が読み戻せない")
        }
    }

    @Test("見出しが付いていて、節は [filer] から始まる")
    func isReadable() {
        #expect(text.contains("[filer]"))
        #expect(text.contains("# ── カーソル移動 ──"))
        #expect(text.contains("# ── 2 ストローク（sort）──"))
        // 「その他」が出るのは分類し忘れたコマンドがあるとき
        #expect(!text.contains("# ── その他 ──"), "分類されていないコマンドがある")
    }
}
