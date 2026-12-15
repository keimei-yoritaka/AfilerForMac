import Foundation
import Testing
@testable import AfxFileOps

@Suite("ドロップの下ごしらえ")
struct DropPlannerTests {

    // MARK: - 修飾キーとコピー／移動の対応

    @Test("修飾キー無しは移動")
    func plainDragMoves() {
        // Finder は普段 .every を出してくる
        let every: DropOperations = [.copy, .move, .generic, .link]
        #expect(DropPlanner.kind(for: every) == .move)
        // 自分の窓どうしのときはこちらが許した集合がそのまま来る
        #expect(DropPlanner.kind(for: [.copy, .move, .generic]) == .move)
    }

    @Test("⌘ はコピー（AppKit は .generic を出す）")
    func commandCopies() {
        #expect(DropPlanner.kind(for: .generic) == .copy)
    }

    @Test("⌥ もコピー（macOS 共通の強制コピー）")
    func optionCopies() {
        #expect(DropPlanner.kind(for: .copy) == .copy)
    }

    @Test("移動を明示されたら移動")
    func explicitMove() {
        #expect(DropPlanner.kind(for: .move) == .move)
    }

    @Test("⌘ と修飾キー無しを取り違えない")
    func genericAloneIsNotAPlainDrag() {
        // .generic が立っていても .move が一緒なら「何も押していない」側。
        // ここを取り違えると、ただ掴んで落としただけでコピーになる
        #expect(DropPlanner.kind(for: [.generic, .move]) == .move)
        #expect(DropPlanner.kind(for: [.generic]) == .copy)
    }

    @Test("⌃（エイリアス）は受け付けない")
    func linkIsRejected() {
        #expect(DropPlanner.kind(for: .link) == nil)
        #expect(DropPlanner.kind(for: []) == nil)
    }

    // MARK: - 対象の選別

    @Test("普通のドロップはそのまま通す")
    func straightforwardDrop() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        let a = try box.file("src/a.txt")
        let b = try box.file("src/b.txt")

        let result = DropPlanner.plan(kind: .copy, sources: [a, b], destinationDirectory: dst)
        let plan = try #require(try result.get())
        #expect(plan.sources.count == 2)
        #expect(plan.ignored.isEmpty)
        #expect(plan.kind == .copy)
        #expect(plan.request.destinationDirectory == dst.standardizedFileURL)
    }

    @Test("いま居る場所へ「移動」しても何も起きない")
    func moveIntoOwnDirectory() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let a = try box.file("src/a.txt")

        let result = DropPlanner.plan(kind: .move, sources: [a], destinationDirectory: src)
        #expect(throws: DropPlanner.Rejection.rejected(.sameLocation)) { try result.get() }
    }

    @Test("いま居る場所への「コピー」は通す（複製したいということ）")
    func copyIntoOwnDirectoryIsAllowed() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let a = try box.file("src/a.txt")

        let plan = try DropPlanner.plan(kind: .copy, sources: [a], destinationDirectory: src).get()
        #expect(plan.sources == [a.standardizedFileURL])
        #expect(plan.ignored.isEmpty)
    }

    @Test("ディレクトリを自分の中へは落とせない")
    func dropIntoItself() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let tree = try box.dir("tree")
        let inner = try box.dir("tree/inner")

        #expect(throws: DropPlanner.Rejection.rejected(.intoItself)) {
            try DropPlanner.plan(kind: .move, sources: [tree], destinationDirectory: inner).get()
        }
        // 自分自身の上に落としたときも同じ
        #expect(throws: DropPlanner.Rejection.rejected(.intoItself)) {
            try DropPlanner.plan(kind: .move, sources: [tree], destinationDirectory: tree).get()
        }
    }

    @Test("落とせないものだけ外して残りは運ぶ")
    func partiallyIgnored() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        let good = try box.file("src/a.txt")
        // すでにそこにあるものを「移動」しても何も起きないので外れる
        let alreadyThere = try box.file("dst/b.txt")

        let plan = try DropPlanner.plan(
            kind: .move, sources: [good, alreadyThere], destinationDirectory: dst).get()
        #expect(plan.sources == [good.standardizedFileURL])
        #expect(plan.ignored == [alreadyThere.standardizedFileURL])
    }

    @Test("同じ URL が 2 回来ても 1 回だけ運ぶ")
    func duplicatesCollapse() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        let a = try box.file("src/a.txt")

        let plan = try DropPlanner.plan(
            kind: .copy, sources: [a, a], destinationDirectory: dst).get()
        #expect(plan.sources.count == 1)
        #expect(plan.ignored.isEmpty)
    }

    @Test("実在しないものは外す")
    func missingSource() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        let ghost = box.root.appendingPathComponent("nowhere.txt")

        #expect(throws: DropPlanner.Rejection.rejected(.sourceMissing)) {
            try DropPlanner.plan(kind: .copy, sources: [ghost], destinationDirectory: dst).get()
        }
    }

    @Test("何も渡されなければ断る")
    func emptyInput() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        #expect(throws: DropPlanner.Rejection.empty) {
            try DropPlanner.plan(kind: .copy, sources: [], destinationDirectory: dst).get()
        }
    }

    @Test("整えた計画はそのまま実行できる")
    func planRunsAsIs() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let tree = try box.dir("tree")
        let dst = try box.dir("tree/dst")
        let a = try box.file("a.txt", contents: "AAA")

        // 落とし先を含んでいる tree は外れ、a.txt だけが残る
        let plan = try DropPlanner.plan(
            kind: .copy, sources: [a, tree], destinationDirectory: dst).get()
        #expect(plan.sources == [a.standardizedFileURL])
        #expect(plan.ignored == [tree.standardizedFileURL])

        let summary = await FileOperationRunner.run(plan.request, ui: StubUI())
        #expect(summary.succeeded == 1)
        #expect(summary.failures.isEmpty)
        #expect(box.read("tree/dst/a.txt") == "AAA")
    }
}
