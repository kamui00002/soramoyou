//
//  MusicTrack.swift
//  Soramoyou
//
//  投稿に付けられる曲 1 つ（Firestore `musicTracks/{trackId}`）⭐️
//  書くのは管理用スクリプト（scripts/music-admin.js）だけで、アプリは読むだけ。
//  設計は docs/design-music.md §1.1・§3.1。
//

import FirebaseFirestore
import Foundation

/// 投稿に付けられる曲 1 つ（Firestore `musicTracks/{trackId}`）
struct MusicTrack: Identifiable, Equatable {
    /// 「新着」と呼ぶ長さ（登録から 14 日）
    private static let newPeriod: TimeInterval = 14 * 24 * 60 * 60

    /// 曲の ID（ドキュメント ID と同じ。例: `sora-001`）
    let id: String
    /// 画面に出す曲名
    let title: String
    /// 曲の気分。アプリが知らない値は nil（曲は捨てない）
    let mood: Mood?
    /// 長さ（秒）
    let durationSec: Double
    /// 音声の置き場（Storage の `music/{trackId}.m4a`）
    let storagePath: String
    /// 音声ファイルの大きさ（バイト）。端末に保存した音声が壊れていないかを、これと比べて確かめる
    let bytes: Int
    /// 並びを手で固定したいときの数（大きいほど上。既定 0）
    let order: Int
    /// true = 公開中。false は「まだ公開していない下書き」と「取り下げた曲」の両方
    let isActive: Bool
    /// 登録した時刻
    let addedAt: Date

    /// Firestore のデータから作る
    ///
    /// ID はそのまま端末のファイル名になるので、形の違う ID の曲は作らせない（`../` などが紛れ込む余地を無くす）。
    /// - Parameters:
    ///   - id: ドキュメント ID
    ///   - data: ドキュメントの中身
    /// - Throws: ID の形が違う・中の `trackId` とずれているときは `invalidID`、
    ///   必須の項目が欠ける・型が違うときは `missingField`
    init(id: String, data: [String: Any]) throws {
        let trackId: String = try Self.requiredValue("trackId", in: data)
        guard Self.isValidID(id), trackId == id else {
            throw MusicTrackError.invalidID
        }
        let moodValue: String = try Self.requiredValue("mood", in: data)
        let addedAtValue: Timestamp = try Self.requiredValue("addedAt", in: data)

        self.id = id
        title = try Self.requiredValue("title", in: data)
        // 知らない気分は nil にして曲は残す（気分の種類を後から増やしても、古い版のアプリで曲が消えないように）
        mood = Mood(rawValue: moodValue)
        durationSec = try Self.requiredValue("durationSec", in: data)
        storagePath = try Self.requiredValue("storagePath", in: data)
        bytes = try Self.requiredValue("bytes", in: data)
        order = try Self.requiredValue("order", in: data)
        isActive = try Self.requiredValue("isActive", in: data)
        addedAt = addedAtValue.dateValue()
    }

    /// 曲の ID として正しい形か（rules・Android・スクリプトと同じ式）
    ///
    /// `wholeMatch` は文字列の全体が式に合うときだけ通す（一部だけ合う `Sora_001` や、末尾に改行が付いた値は通さない）。
    static func isValidID(_ value: String) -> Bool {
        value.wholeMatch(of: #/[a-z0-9-]{1,64}/#) != nil
    }

    /// 登録から 14 日以内か（「新着」の印を出すか）
    /// - Parameter now: 今の時刻（試験で差し替える）
    func isNew(now: Date = Date()) -> Bool {
        now.timeIntervalSince(addedAt) <= Self.newPeriod
    }

    /// 必須の項目を取り出す。欠けている・型が違うときは、どの項目かが分かるエラーにする
    private static func requiredValue<Value>(_ key: String, in data: [String: Any]) throws -> Value {
        guard let value = data[key] as? Value else {
            throw MusicTrackError.missingField(key)
        }
        return value
    }
}

/// 曲のデータが読めなかった理由
enum MusicTrackError: Error, Equatable {
    /// 必須の項目が欠けている・型が違う（項目の名前）
    case missingField(String)
    /// ID の形が違う・ドキュメント ID と中の `trackId` がずれている
    case invalidID
}
