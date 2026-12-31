//
//  MusicTrackTests.swift
//  SoramoyouTests
//
//  曲のモデル（Firestore `musicTracks/{trackId}`）の読み取りを確かめる ⭐️
//

import FirebaseFirestore
@testable import Soramoyou
import XCTest

final class MusicTrackTests: XCTestCase {
    // MARK: - Helpers

    private let addedAt = Date(timeIntervalSince1970: 1_780_000_000)

    /// 登録スクリプトが書く形のデータ。数は、Firestore の SDK が返すのと同じ NSNumber で渡す
    private func validData() -> [String: Any] {
        [
            "trackId": "sora-001",
            "title": "あさやけ",
            "mood": "calm",
            "durationSec": NSNumber(value: 29.98),
            "storagePath": "music/sora-001.m4a",
            "bytes": NSNumber(value: 480_000),
            "order": NSNumber(value: 2),
            "isActive": NSNumber(value: true),
            "addedAt": Timestamp(date: addedAt),
        ]
    }

    // MARK: - 読み取り

    /// 正しいデータから、すべての項目が読めること
    func testInitReadsAllFields() throws {
        let track = try MusicTrack(id: "sora-001", data: validData())

        XCTAssertEqual(track.id, "sora-001")
        XCTAssertEqual(track.title, "あさやけ")
        XCTAssertEqual(track.mood, .calm)
        XCTAssertEqual(track.durationSec, 29.98)
        XCTAssertEqual(track.storagePath, "music/sora-001.m4a")
        XCTAssertEqual(track.bytes, 480_000)
        XCTAssertEqual(track.order, 2)
        XCTAssertTrue(track.isActive)
        XCTAssertEqual(track.addedAt, addedAt)
    }

    /// 長さが整数の 30 でも読めること（スクリプトがちょうど 30 秒を書くと、Firestore では整数になる）
    func testInitReadsIntegerDuration() throws {
        var data = validData()
        data["durationSec"] = NSNumber(value: 30)

        XCTAssertEqual(try MusicTrack(id: "sora-001", data: data).durationSec, 30)
    }

    /// 必須の項目がどれか 1 つでも欠けると、その項目の名前が入ったエラーになること
    func testInitThrowsWhenAnyRequiredFieldIsMissing() {
        XCTAssertEqual(validData().count, 9, "必須の項目は 9 つ（docs/design-music.md §1.1）")
        for key in validData().keys {
            var data = validData()
            data[key] = nil

            XCTAssertThrowsError(try MusicTrack(id: "sora-001", data: data), key) { error in
                XCTAssertEqual(error as? MusicTrackError, .missingField(key))
            }
        }
    }

    /// 必須の項目の型が違うときも、同じエラーになること（どの項目にも当てはまらない配列を入れる）
    func testInitThrowsWhenAnyFieldHasWrongType() {
        for key in validData().keys {
            var data = validData()
            data[key] = ["型違い"]

            XCTAssertThrowsError(try MusicTrack(id: "sora-001", data: data), key) { error in
                XCTAssertEqual(error as? MusicTrackError, .missingField(key))
            }
        }
    }

    /// 知らない気分は nil になり、曲は捨てないこと
    func testInitKeepsTrackWithUnknownMood() throws {
        var data = validData()
        data["mood"] = "thunderous"

        let track = try MusicTrack(id: "sora-001", data: data)

        XCTAssertNil(track.mood)
        XCTAssertEqual(track.title, "あさやけ")
    }

    /// ID の形が違う・ドキュメント ID と中の trackId がずれているときは作れないこと（ID は端末のファイル名になる）
    func testInitThrowsForInvalidOrMismatchedID() {
        var data = validData()
        data["trackId"] = "../evil"
        XCTAssertThrowsError(try MusicTrack(id: "../evil", data: data)) { error in
            XCTAssertEqual(error as? MusicTrackError, .invalidID)
        }

        XCTAssertThrowsError(try MusicTrack(id: "sora-002", data: validData())) { error in
            XCTAssertEqual(error as? MusicTrackError, .invalidID)
        }
    }

    // MARK: - ID の形

    /// 小文字の英数字とハイフンの 1〜64 字だけを通すこと
    func testIsValidIDAcceptsOnlyLowercaseAlphanumericsAndHyphens() {
        for valid in ["a", "sora-001", "0", "-", String(repeating: "a", count: 64)] {
            XCTAssertTrue(MusicTrack.isValidID(valid), valid)
        }

        let invalidIDs = [
            "", String(repeating: "a", count: 65), "Sora-001", "sora_001", "sora/001", "sora.001",
            "sora 001", "sora-001\n", "\nsora-001", "そら-001", "sora-００１",
        ]
        for invalid in invalidIDs {
            XCTAssertFalse(MusicTrack.isValidID(invalid), invalid.debugDescription)
        }
    }

    // MARK: - 新着

    /// 登録からちょうど 14 日までが新着で、1 秒でも過ぎると外れること
    func testIsNewBoundaryIsFourteenDays() throws {
        let track = try MusicTrack(id: "sora-001", data: validData())
        let fourteenDays: TimeInterval = 14 * 24 * 60 * 60

        XCTAssertTrue(track.isNew(now: addedAt))
        XCTAssertTrue(track.isNew(now: addedAt.addingTimeInterval(fourteenDays)))
        XCTAssertFalse(track.isNew(now: addedAt.addingTimeInterval(fourteenDays + 1)))
        // 端末の時計が少し遅れていて、登録が「未来」に見えるとき
        XCTAssertTrue(track.isNew(now: addedAt.addingTimeInterval(-60)))
    }
}
