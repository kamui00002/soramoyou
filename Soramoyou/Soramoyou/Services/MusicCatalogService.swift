//
//  MusicCatalogService.swift
//  Soramoyou
//
//  投稿に付ける曲の一覧（Firestore `musicTracks`）と、音声の端末への保存 ⭐️☁️
//  設計は docs/design-music.md §3.2。
//
//  - 一覧は全件を 1 回で読み、絞り込みと並べ替えは端末でする（複合インデックスを作らない）
//  - 音声は Storage の SDK でバイト列として読む（ダウンロード URL は使わない）
//

import FirebaseFirestore
import Foundation

// MARK: - Protocol

/// 曲の一覧と音声を用意するインターフェース（テスト時にモックを注入可能）
protocol MusicCatalogServiceProtocol {
    /// 選べる曲。並びは 気分が合う曲 → order の大きい順 → 新しい順
    ///
    /// 本番ビルドは公開中（isActive=true）だけ。DEBUG ビルドは下書きも含める。
    /// 公開した曲がすぐ出るように、呼ぶたびにサーバーから取り直す。
    /// - Parameter mood: 投稿の気分。未選択なら nil（気分では並べ替えない）
    /// - Throws: 圏外・取得の失敗
    func selectableTracks(matching mood: Mood?) async throws -> [MusicTrack]

    /// ID から 1 曲を引く
    /// - Returns: 取り下げ済み・無い・形の違う ID・壊れたデータは nil（曲なしの投稿として表示する）
    /// - Throws: 通信の失敗
    func track(id: String) async throws -> MusicTrack?

    /// 音声を端末に用意して、そのファイルの URL を返す（2 回目からは通信しない）
    /// - Throws: 通信の失敗、または大きさが一覧の `bytes` と違うとき（`MusicCatalogError.sizeMismatch`）
    func localAudioURL(for track: MusicTrack) async throws -> URL
}

/// 曲の音声を用意できなかった理由
enum MusicCatalogError: Error {
    /// 取ってきた音声の大きさが、一覧の `bytes` と違う（途中で切れた・差し替えの途中など）
    case sizeMismatch
}

// MARK: - Firestore の読み口（テストで差し替える）

/// `musicTracks` の文書 1 つ（Firestore の型を持ち出さない、素の値）
struct MusicTrackDocument {
    /// ドキュメント ID
    let id: String
    /// ドキュメントのパス（例: `musicTracks/sora-001`）。壊れた文書をログで特定するために使う
    let path: String
    /// ドキュメントの中身
    let data: [String: Any]
}

/// `musicTracks` の読み口
protocol MusicTrackDataSource {
    /// 全件を読む
    /// - Throws: 圏外・取得の失敗
    func fetchAll() async throws -> [MusicTrackDocument]

    /// 1 件を読む
    /// - Returns: 文書が無ければ nil
    /// - Throws: 取得の失敗（圏外で、端末にも写しが無いときを含む）
    func fetch(id: String) async throws -> MusicTrackDocument?
}

/// 本物の読み口
///
/// 状態を持たない（呼ばれるたびに `Firestore` を引く）ので、作っただけでは Firebase に触れない。
struct MusicTrackFirestoreDataSource: MusicTrackDataSource {
    private var collection: CollectionReference {
        Firestore.firestore().collection("musicTracks")
    }

    func fetchAll() async throws -> [MusicTrackDocument] {
        // ⚠️ `.server` を外さないこと。既定のままだと、圏外では端末の写し（無ければ 0 件）が
        //    成功として返り、「曲が 0 件」と「圏外」の区別がつかなくなる。
        let snapshot = try await collection.getDocuments(source: .server)
        return snapshot.documents.map {
            MusicTrackDocument(id: $0.documentID, path: $0.reference.path, data: $0.data())
        }
    }

    func fetch(id: String) async throws -> MusicTrackDocument? {
        // こちらは既定のまま（サーバー優先・圏外なら端末の写し）。一度見た曲は、圏外でも曲名を出して鳴らせる。
        // 写しも無いときは SDK がエラーにするので、「無い曲」と取り違えることはない。
        let snapshot = try await collection.document(id).getDocument()
        guard let data = snapshot.data() else { return nil }
        return MusicTrackDocument(id: snapshot.documentID, path: snapshot.reference.path, data: data)
    }
}

// MARK: - Service

/// 曲の一覧と音声を用意するサービス
///
/// `actor`（＝中の変数を同時に触らせない型）にしているのは、直前の一覧（`lastTracks`）を
/// 投稿画面と詳細画面の両方から読み書きするため。ファイルの読み書きもメインスレッドの外で動く。
actor MusicCatalogService: MusicCatalogServiceProtocol {
    /// 下書きも「選べる曲」に含めるかの既定値（DEBUG ビルドだけ true）
    static var includesDraftsByDefault: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }

    /// 音声の保存先の既定値（`Caches/music/`。容量が足りなければ OS が消してよい場所）
    static var defaultCacheDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("music", isDirectory: true)
    }

    private let dataSource: any MusicTrackDataSource
    private let storage: any StorageServiceProtocol
    private let cacheDirectory: URL
    private let includesDrafts: Bool
    private let logEvent: (String, [String: Any]) -> Void

    /// 直前に読んだ一覧（下書き・取り下げ済みも含む全件）
    private var lastTracks: [MusicTrack] = []

    /// - Parameters:
    ///   - dataSource: `musicTracks` の読み口
    ///   - storage: 音声を読む Storage
    ///   - cacheDirectory: 音声の保存先のフォルダ（無ければ作る）
    ///   - includesDrafts: 下書きも「選べる曲」に含めるか
    ///   - logEvent: 解析イベントの送り口（名前と項目）
    init(
        dataSource: any MusicTrackDataSource = MusicTrackFirestoreDataSource(),
        storage: any StorageServiceProtocol = StorageService(),
        cacheDirectory: URL = MusicCatalogService.defaultCacheDirectory,
        includesDrafts: Bool = MusicCatalogService.includesDraftsByDefault,
        logEvent: @escaping (String, [String: Any]) -> Void = { name, parameters in
            LoggingService.shared.logEvent(name, parameters: parameters)
        }
    ) {
        self.dataSource = dataSource
        self.storage = storage
        self.cacheDirectory = cacheDirectory
        self.includesDrafts = includesDrafts
        self.logEvent = logEvent
    }

    // MARK: - 一覧

    func selectableTracks(matching mood: Mood?) async throws -> [MusicTrack] {
        let documents = try await dataSource.fetchAll()
        lastTracks = documents.compactMap { decode($0) }
        return lastTracks
            .filter { $0.isActive || includesDrafts }
            .sorted { Self.sortKey($0, mood: mood) > Self.sortKey($1, mood: mood) }
    }

    func track(id: String) async throws -> MusicTrack? {
        // 形の違う ID（`/` 入りなど）は、Firestore に渡すと例外で落ちることがあるので先に弾く
        guard MusicTrack.isValidID(id) else { return nil }

        // 直前の一覧で公開中なら、それを使う（通信しない）。
        // 一覧に無い・一覧では下書きだった曲は、その後に公開されたかもしれないので 1 件だけ読み直す。
        if let known = lastTracks.first(where: { $0.id == id && $0.isActive }) {
            return known
        }
        guard let document = try await dataSource.fetch(id: id),
              let track = decode(document),
              track.isActive
        else {
            return nil
        }
        return track
    }

    /// 並べ替えの鍵。左から順に比べ、大きいほうが上に来る（気分が合う → order → 登録の新しさ）
    private static func sortKey(_ track: MusicTrack, mood: Mood?) -> (Int, Int, Date) {
        // `mood != nil` が要る: 投稿の気分が未選択（nil）のとき、気分なしの曲（nil）を「合う」と数えないため
        let matchesMood = mood != nil && track.mood == mood
        return (matchesMood ? 1 : 0, track.order, track.addedAt)
    }

    /// 文書を曲に変換する。壊れた 1 件は記録して nil を返す（他の曲は生かす）
    ///
    /// ⚠️ `try?` で黙って落とさないこと（docs/tech-spec.md の Firebase 実装規約）。
    private func decode(_ document: MusicTrackDocument) -> MusicTrack? {
        do {
            return try MusicTrack(id: document.id, data: document.data)
        } catch {
            // `localizedDescription` だとどの項目が壊れているかが消えるので、ケース名が出る形で残す
            let errorDescription = String(describing: error)
            print("❌ 曲のデコード失敗 path=\(document.path) error=\(errorDescription)")
            logEvent("music_track_decode_failed", ["path": document.path, "error": errorDescription])
            return nil
        }
    }

    // MARK: - 音声

    func localAudioURL(for track: MusicTrack) async throws -> URL {
        let fileURL = cacheDirectory.appendingPathComponent("\(track.id).m4a")
        if let savedBytes = Self.fileSize(at: fileURL) {
            if savedBytes == track.bytes { return fileURL }
            // 大きさが違う＝壊れているか、登録し直す前の音声。捨てて、下で取り直す
            try FileManager.default.removeItem(at: fileURL)
        }

        let data = try await storage.downloadData(path: track.storagePath)
        // 取ってきたものが違うときは保存しない（次に呼ばれたときに、また取りに行く）
        guard data.count == track.bytes else { throw MusicCatalogError.sizeMismatch }

        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        // `.atomic` は、書き終えてから本番の名前に置き換える（途中で落ちても半端なファイルが残らない）
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }

    /// ファイルの大きさ（バイト）。ファイルが無ければ nil
    private static func fileSize(at url: URL) -> Int? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.size] as? Int
    }
}
