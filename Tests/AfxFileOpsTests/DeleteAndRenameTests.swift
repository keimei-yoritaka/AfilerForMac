import Foundation
import Testing
@testable import AfxFileOps

@Suite("削除")
struct DeleteTests {

    @Test("完全削除は消える")
    func permanentDelete() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let a = try box.file("a.txt")
        let tree = try box.dir("tree")
        try box.file("tree/inner.txt")

        let summary = Deleter.removePermanently([a, tree])
        #expect(summary.succeeded == 2)
        #expect(!box.exists("a.txt"))
        #expect(!box.exists("tree"))
    }

    @Test("ゴミ箱へ入れると元の場所から消える")
    func trash() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        // ユーザのゴミ箱に残るので、後で確実に片付けられる名前にする
        let unique = "afxmac-test-\(UUID().uuidString).txt"
        let file = try box.file(unique)

        let summary = Deleter.moveToTrash([file])
        #expect(summary.succeeded == 1)
        #expect(!box.exists(unique))

        let trash = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask)[0]
        let trashed = trash.appendingPathComponent(unique)
        #expect(FileManager.default.fileExists(atPath: trashed.path))
        try? FileManager.default.removeItem(at: trashed)
    }

    @Test("消せないものは失敗として残る")
    func failureIsReported() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let missing = box.root.appendingPathComponent("nope.txt")
        let summary = Deleter.removePermanently([missing])
        #expect(summary.succeeded == 0)
        #expect(summary.failures.count == 1)
    }
}

@Suite("一括リネーム")
struct BatchRenameTests {

    @Test("置換は既定で拡張子に触らない")
    func replaceKeepsExtension() {
        let names = ["report_v1.txt", "report_v2.txt"]
        let pairs = BatchRename.plan(names: names, replace: .init(find: "report", replace: "資料"))
        #expect(pairs.map(\.newName) == ["資料_v1.txt", "資料_v2.txt"])

        // 拡張子も対象にすると txt も置き換わる
        let all = BatchRename.plan(
            names: ["a.txt"], replace: .init(find: "t", replace: "T", includeExtension: true))
        #expect(all[0].newName == "a.TxT")
    }

    @Test("大文字小文字の区別")
    func caseSensitivity() {
        let sensitive = BatchRename.plan(
            names: ["Report.txt"], replace: .init(find: "report", replace: "X", caseSensitive: true))
        #expect(sensitive[0].newName == "Report.txt")

        let insensitive = BatchRename.plan(
            names: ["Report.txt"], replace: .init(find: "report", replace: "X", caseSensitive: false))
        #expect(insensitive[0].newName == "X.txt")
    }

    @Test("連番は桁数を揃える")
    func numbering() {
        let names = ["b.jpg", "a.jpg", "c.png"]
        let pairs = BatchRename.plan(
            names: names, number: .init(prefix: "photo-", start: 8, step: 1, digits: 3))
        #expect(pairs.map(\.newName) == ["photo-008.jpg", "photo-009.jpg", "photo-010.png"])
    }

    @Test("検索文字列が空なら何も変えない")
    func emptyFindChangesNothing() {
        let pairs = BatchRename.plan(names: ["a.txt"], replace: .init(find: "", replace: "X"))
        #expect(pairs.allSatisfy { !$0.isChanged })
    }

    @Test("重複・衝突・空・区切り文字を検出する")
    func validation() {
        let existing: Set<String> = ["a.txt", "b.txt", "taken.txt"]

        let duplicate = [BatchRename.Pair(oldName: "a.txt", newName: "same.txt"),
                         BatchRename.Pair(oldName: "b.txt", newName: "same.txt")]
        #expect(BatchRename.validate(duplicate, existingNames: existing)
                .contains(.duplicateNewName(name: "same.txt")))

        let collision = [BatchRename.Pair(oldName: "a.txt", newName: "taken.txt")]
        #expect(BatchRename.validate(collision, existingNames: existing)
                .contains(.collidesWithExisting(name: "taken.txt")))

        let empty = [BatchRename.Pair(oldName: "a.txt", newName: "")]
        #expect(BatchRename.validate(empty, existingNames: existing)
                .contains(.emptyName(old: "a.txt")))

        let separator = [BatchRename.Pair(oldName: "a.txt", newName: "sub/x.txt")]
        #expect(BatchRename.validate(separator, existingNames: existing)
                .contains(.containsSeparator(name: "sub/x.txt")))
    }

    @Test("入れ替え対象どうしの名前は衝突扱いにしない")
    func vacatingNamesAreNotCollisions() {
        // a→b, b→a のような入れ替えは正当
        let pairs = [BatchRename.Pair(oldName: "a.txt", newName: "b.txt"),
                     BatchRename.Pair(oldName: "b.txt", newName: "a.txt")]
        #expect(BatchRename.validate(pairs, existingNames: ["a.txt", "b.txt"]).isEmpty)
    }

    @Test("名前の入れ替えが壊れずに実行できる")
    func swapNames() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        try box.file("a.txt", contents: "A")
        try box.file("b.txt", contents: "B")

        let summary = BatchRename.apply(
            [.init(oldName: "a.txt", newName: "b.txt"), .init(oldName: "b.txt", newName: "a.txt")],
            in: box.root)

        #expect(summary.succeeded == 2)
        #expect(summary.failures.isEmpty)
        #expect(box.read("a.txt") == "B")
        #expect(box.read("b.txt") == "A")
        #expect(box.names(in: "") == ["a.txt", "b.txt"], "一時ファイルが残っている")
    }

    @Test("連番リネームを実際に適用する")
    func applyNumbering() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        for name in ["x.txt", "y.txt", "z.txt"] { try box.file(name) }
        let pairs = BatchRename.plan(
            names: ["x.txt", "y.txt", "z.txt"], number: .init(prefix: "n", digits: 2))
        let summary = BatchRename.apply(pairs, in: box.root)

        #expect(summary.succeeded == 3)
        #expect(box.names(in: "") == ["n01.txt", "n02.txt", "n03.txt"])
    }
}

@Suite("別名の作り方")
struct UniqueNameTests {

    @Test("空いていればそのまま")
    func passesThroughWhenFree() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let url = box.root.appendingPathComponent("a.txt")
        #expect(UniqueName.make(for: url) == url)
    }

    @Test("埋まっていたら 2, 3 と増やす")
    func incrementsUntilFree() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        try box.file("a.txt")
        try box.file("a 2.txt")
        #expect(UniqueName.make(for: box.root.appendingPathComponent("a.txt")).lastPathComponent == "a 3.txt")
    }

    @Test("拡張子が無くても扱える")
    func handlesNoExtension() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        try box.file("README")
        #expect(UniqueName.make(for: box.root.appendingPathComponent("README")).lastPathComponent == "README 2")
    }
}
