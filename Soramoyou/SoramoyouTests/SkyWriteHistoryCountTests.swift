//
//  SkyWriteHistoryCountTests.swift ⭐️
//  SoramoyouTests
//
//  書き込みの後の「更新」が履歴のどこに出たかを数える道具（SkyWriteHistoryCount）の試験
//  （Kiro sky-photo-auto-album・判定の重さの直しの段 1）
//
//  - 作り物の変更の列を、出荷の規則（SkyChangeHistoryMerge）で畳んでから数える
//  - 見たいのは、A 窓の中だけ・B 直後の印の後にも出る・C 窓の端が見つからない、の 3 つを取り違えないこと
//

#if DEBUG
    @testable import Soramoyou
    import XCTest

    final class SkyWriteHistoryCountTests: XCTestCase {
        /// アルバムの中身は写真 1〜4 で、書いたのは写真 1
        private let written: Set<SkyPhotoID> = [SkyFixture.photo(1)]
        private let members = Set((1 ... 4).map { SkyFixture.photo($0) })

        private func token(_ number: Int) -> SkyChangeToken {
            SkyChangeToken(archived: Data("h\(number)".utf8))
        }

        private func entry(_ number: Int, updated: [Int]) -> SkyChangeHistoryEntry {
            SkyChangeHistoryEntry(
                token: token(number),
                photos: SkyChangeSets(inserted: [], updated: Set(updated.map { SkyFixture.photo($0) }), deleted: []),
                albums: SkyChangeSets(inserted: [], updated: [], deleted: [])
            )
        }

        /// 直前の印 h0・直後の印 h(after) の窓で数える
        /// - Parameter inside: 直後の印までの件  - Parameter later: 直後の印の後の件
        private func count(
            inside: [SkyChangeHistoryEntry], later: [SkyChangeHistoryEntry], after: Int
        ) throws -> SkyWriteHistoryCount {
            let window = SkyWriteHistoryCount.widened(
                SkySelfWriteWindow(before: token(0), after: token(after), ids: written), members: members
            )
            return try SkyWriteHistoryCount(
                window: window,
                written: written,
                fromBefore: SkyChangeHistoryMerge.changes(inside + later, since: token(0), selfWrites: [window]),
                fromAfter: SkyChangeHistoryMerge.changes(later, since: token(after), selfWrites: [])
            )
        }

        private func assertCount(_ count: SkyWriteHistoryCount, _ expected: [Int], line: UInt = #line) {
            XCTAssertEqual(
                [count.insideOnlyWritten, count.insideOnlyOthers, count.afterWritten, count.afterOthers, count.unplaced],
                expected, line: line
            )
        }

        /// A：ほかの写真は窓の中だけ。書いた写真だけ、後にも出る（関係の無い写真 9 は数えない）
        func testOthersInsideOnly() throws {
            try assertCount(count(inside: [entry(1, updated: [1, 2, 3, 4, 9])], later: [entry(2, updated: [1, 9])], after: 1), [0, 3, 1, 0, 0])
        }

        /// B：ほかの写真も、直後の印の後に出る（窓の中にも出た写真は、後の側だけに数える）
        func testOthersAfterWindow() throws {
            try assertCount(count(inside: [entry(1, updated: [1, 2])], later: [entry(2, updated: [1, 2, 3, 4])], after: 1), [0, 0, 1, 3, 0])
        }

        /// C：直後の印が列に無い（窓が使われない）
        func testWindowEndMissing() throws {
            try assertCount(count(inside: [entry(1, updated: [1, 2, 3, 4])], later: [], after: 8), [0, 0, 0, 0, 4])
        }

        // MARK: 編集日時

        private func reading(found: [Int], dates: [Int: TimeInterval]) -> SkyPhotoDateReading {
            SkyPhotoDateReading(
                found: Set(found.map { SkyFixture.photo($0) }),
                dates: Dictionary(uniqueKeysWithValues: dates.map { (SkyFixture.photo($0.key), Date(timeIntervalSince1970: $0.value)) })
            )
        }

        /// 1 は同じ・2 は変わった・3 は前も後も日時なし・4 は後で読めない。3 と 4 を「変わらない」に紛れさせない
        func testDateCountSeparatesUnreadableAndMissingDates() {
            let count = SkyPhotoDateCount(
                ids: members,
                before: reading(found: [1, 2, 3, 4], dates: [1: 10, 2: 10, 4: 10]),
                after: reading(found: [1, 2, 3], dates: [1: 10, 2: 10.001])
            )
            XCTAssertEqual(count.changed, [SkyFixture.photo(2)])
            XCTAssertEqual(count.readable, 3)
            XCTAssertEqual(count.withoutDate, 1)
        }

        /// 日時が付いた・無くなったは、変わったに数える
        func testDateCountTreatsAppearingDateAsChanged() {
            let count = SkyPhotoDateCount(
                ids: members, before: reading(found: [1, 2], dates: [1: 10]), after: reading(found: [1, 2], dates: [2: 10])
            )
            XCTAssertEqual(count.changed.count, 2)
            XCTAssertEqual(count.withoutDate, 0)
        }

        /// 覚えた値は、保存して読み直しても 1 つも変わらない（丸めで日時がずれると、全部「変わった」になる）
        func testDateMemoryRoundTrip() throws {
            let suite = "SkyWriteHistoryCountTests"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let point = SkyPhotoDateMemory.Point(
                token: Data("h1".utf8), reading: reading(found: [1, 2], dates: [1: 1_790_000_000.123_456_7])
            )
            let memory = SkyPhotoDateMemory(first: point, last: point)
            try memory.save(to: defaults)
            XCTAssertEqual(SkyPhotoDateMemory.load(from: defaults), memory)
            SkyPhotoDateMemory.forget(in: defaults)
            XCTAssertNil(SkyPhotoDateMemory.load(from: defaults))
        }
    }
#endif
