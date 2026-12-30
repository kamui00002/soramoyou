//
//  SkyGazeSoundSampleView.swift
//  Soramoyou
//
//  「空を仰ぐ」の曲名と音のボタンを、通信しない投稿と曲で試す見本（sky-gaze 7.3・DEBUG だけ） ⭐️
//
//  見本は 2 つ:
//  1. 起動の引数 `-SkyGazeSoundSample`（この画面）: 本物の `SkyGazeView` と `SkyGazeViewModel` を、通信しない読み先で動かす。
//     本番の画面の配線（ページが変わった・画面が消えた → 音の部品）をそのまま通すため。音は出さない。UI テストが使う。
//     見る人はゲスト（いいね・コメントは案内を出すだけで通信しない）。
//     ⚠️ 写真は置いていない（本物の画面には、見本の絵に差し替える口が無い）。どのページも「写真を読み込めませんでした」が出る
//     ⚠️ 「詳しく見る」は本物の詳細画面を開くので、ここでは押さない（見本の投稿を本物の Firestore へ読みに行く）
//  2. 写真の見本の重ね表示（`-SkyGazePhotoSample -SkyGazePhotoSampleOverlay`）に `-SkyGazePhotoSampleSound silent|audible` を足す:
//     コメントのシートと詳細の板（どちらも通信しない）が開けるので、「コメントを開いても鳴り続ける」「全面で止まる」を試せる。
//     - silent: 音を出さない（UI テスト用）
//     - audible: その場で作った短い音を、本物の `MusicPlayer.shared` で鳴らす（7.4 の実機で音を聞く用）
//
//  2 つの見本が使う偽物（曲の一覧・音を出さない再生の部品・その場で作る音）は、このファイルの下半分に置く。
//  音声の窓口（AVAudioSession）には触らない。音声のファイルのバイト列を一時フォルダに書くだけで、鳴らすのは `MusicPlayer`。
//
//  この画面の並び（上から順）: 曲 1 → 曲 2（曲つきが連続）→ 曲なし → 取り下げ済み（一覧に無い ID）→ 長い曲名の曲 3 → 1 巡した
//
//  左上の小さい文字が計測。UI テスト（SkyGazeSoundUITests）は、ここを識別子で読む。
//

#if DEBUG
    // `fetchPublicPostsByID` の型（DocumentSnapshot）と、曲の登録の時刻（Timestamp）のため
    import FirebaseFirestore
    import SwiftUI

    // MARK: - 画面

    /// 曲の見本 ⭐️（DEBUG だけ。本物の `SkyGazeView` を、通信しない投稿と曲で動かす）
    struct SkyGazeSoundSampleView: View {
        // MARK: - Properties

        /// 投稿の並びと、音の部品（PR 5 ではタブの側が持つものを、ここで持つ）
        @StateObject private var model = SkyGazeSoundSampleModel()
        /// 本物の画面を木に置いているか（外すと `onDisappear` が呼ばれる＝別のタブへ移ったときの代わり）
        @State private var isScreenAttached = true
        /// 空だけ表示か（本番ではタブの側が持つ）
        @State private var isChromeHidden = false

        // MARK: - Body

        var body: some View {
            // 計測は左上（左下は重ね表示が使うため。見本の投稿は写真が無いので、上の段のドットは出ない）
            ZStack(alignment: .topLeading) {
                if isScreenAttached {
                    // 見本には全面の画面を重ねるタブもタブバーも無いので、hostCover は .none・下の空きは 0（8.1）
                    // 見本の操作を、本番の計測に混ぜない（logEvent は何もしない）
                    SkyGazeView(
                        viewModel: model.viewModel,
                        sound: model.sound,
                        isChromeHidden: $isChromeHidden,
                        hostCover: .none,
                        bottomInset: 0,
                        logEvent: { _, _ in }
                    )
                } else {
                    Color.black
                        .ignoresSafeArea()
                }

                VStack(alignment: .leading, spacing: 4) {
                    VStack(alignment: .leading, spacing: 1) {
                        SkyGazeSoundSampleCurrentText(viewModel: model.viewModel)
                        SkyGazeSampleSoundHUD(sound: model.sound, catalog: model.catalog)
                        Text(isChromeHidden ? "hidden" : "shown")
                            .accessibilityIdentifier(SkyGazeSoundSampleIdentifier.chromeHidden)
                    }
                    .font(.caption2.monospacedDigit())
                    // 計測の文字は払いの邪魔をしない（読み上げの要素としては残るので、UI テストから読める）
                    .allowsHitTesting(false)

                    Button {
                        isScreenAttached.toggle()
                    } label: {
                        Text(isScreenAttached ? "画面を外す" : "画面を戻す")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .overlay(Capsule().stroke(Color.white.opacity(0.8), lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .accessibilityIdentifier(SkyGazeSoundSampleIdentifier.screenToggleButton)
                }
                .foregroundColor(.white)
                .padding(6)
                .background(Color.black.opacity(0.55))
                .cornerRadius(6)
                .padding(.horizontal, 8)
            }
            .task {
                // 見る人はゲストに固定（端末に残ったログインに左右されないため）
                await model.viewModel.loadIfNeeded(viewerId: nil)
            }
        }
    }

    /// 計測の「今のページ」（投稿の ID・finished・loadFailed。無ければ none）
    private struct SkyGazeSoundSampleCurrentText: View {
        @ObservedObject var viewModel: SkyGazeViewModel

        var body: some View {
            Text(label)
                .accessibilityIdentifier(SkyGazeSoundSampleIdentifier.current)
        }

        private var label: String {
            switch viewModel.currentPage {
            case let .post(id):
                id
            case .ad:
                "ad"
            case .finished:
                "finished"
            case .loadFailed:
                "loadFailed"
            case nil:
                "none"
            }
        }
    }

    /// 曲の見本の画面だけの識別子（UI テストが読む）
    enum SkyGazeSoundSampleIdentifier {
        /// 今のページ
        static let current = "SkyGazeSoundSample.current"
        /// 空だけ表示か（hidden／shown）
        static let chromeHidden = "SkyGazeSoundSample.chromeHidden"
        /// 本物の画面を木から外す・戻すボタン
        static let screenToggleButton = "SkyGazeSoundSample.screenToggleButton"
    }

    // MARK: - 並びと音の部品の持ち主

    /// 曲の見本の、並び（本物の VM）と音の部品 ⭐️（DEBUG だけ）
    @MainActor
    private final class SkyGazeSoundSampleModel: ObservableObject {
        /// 本物の VM（投稿の読み先だけが、通信しない偽物）
        let viewModel: SkyGazeViewModel
        /// 偽の曲の一覧
        let catalog: SkyGazeSampleMusicCatalog
        /// 本物の音の部品（曲の一覧と、音を出す部分だけが偽物）
        let sound: SkyGazeSoundController

        init() {
            viewModel = SkyGazeViewModel(
                firestoreService: SkyGazeSampleFeedService(posts: Self.makePosts()),
                // 読んだ順のまま並べる（ふだんはランダムな位置・ランダムな並べ替え）
                makeFeed: { service in
                    SkyGazeFeed(firestoreService: service, startID: "0", shuffle: { posts in posts })
                }
            )
            let catalog = SkyGazeSampleMusicCatalog(mode: .silent)
            self.catalog = catalog
            sound = SkyGazeSampleSoundMode.silent.makeController(catalog: catalog)
        }

        /// 見本の投稿（並ぶ順）
        private static func makePosts() -> [Post] {
            let rows: [(id: String, trackId: String?, skyColors: [String])] = [
                ("sound-first", SkyGazeSampleMusicCatalog.firstTrackID, ["#1E88E5", "#0D47A1"]),
                ("sound-second", SkyGazeSampleMusicCatalog.secondTrackID, ["#FF8A65", "#5E35B1"]),
                ("sound-none", nil, ["#26A69A"]),
                ("sound-withdrawn", SkyGazeSampleMusicCatalog.withdrawnTrackID, ["#78909C", "#37474F"]),
                ("sound-long-title", SkyGazeSampleMusicCatalog.longTitleTrackID, ["#F06292", "#4FC3F7"]),
            ]
            return rows.map { row in
                Post(
                    id: row.id,
                    userId: "sample",
                    // 写真の URL は空（読み方が決まらない＝通信しない）
                    images: [ImageInfo(url: "", width: 1000, height: 1000, order: 0)],
                    musicTrackId: row.trackId,
                    skyColors: row.skyColors,
                    timeOfDay: .evening,
                    skyType: .sunset
                )
            }
        }
    }

    /// 決めた投稿を返す、投稿の読み先の偽物 ⭐️（通信しない）
    ///
    /// 本物の `FirestoreService` を継承し、ゲストの `SkyGazeViewModel` が呼ぶ 2 つ（1 ページ読む・1 件読み直す）だけを上書きする
    /// （コメントの偽物 `SkyGazeSampleCommentService` と同じ形）。
    private final class SkyGazeSampleFeedService: FirestoreService {
        private let posts: [Post]

        init(posts: [Post]) {
            self.posts = posts
            super.init()
        }

        override func fetchPublicPostsByID(
            from _: String?,
            before: String?,
            limit _: Int,
            lastDocument _: DocumentSnapshot?
        ) async throws -> PostPage {
            // 前半（before が無い）で全部を返し、後半は空にする。どちらも続きは無い
            PostPage(posts: before == nil ? posts : [], lastDocument: nil, isExhausted: true)
        }

        override func fetchPost(postId: String) async throws -> Post {
            guard let post = posts.first(where: { $0.id == postId }) else {
                throw FirestoreServiceError.notFound
            }
            return post
        }
    }

    // MARK: - 音の出し方（2 つの見本で共有）

    /// 見本の音の出し方（起動の引数 `-SkyGazePhotoSampleSound` の値）
    enum SkyGazeSampleSoundMode: String {
        /// 音を出さない（UI テスト用）
        case silent
        /// その場で作った短い音を、本物の再生の部品で鳴らす（7.4 の実機で音を聞く用）
        case audible

        /// 本物の音の部品を作る（曲の一覧は偽物。待ちの 0.3 秒は本番と同じ）
        @MainActor
        func makeController(catalog: SkyGazeSampleMusicCatalog) -> SkyGazeSoundController {
            switch self {
            case .silent:
                SkyGazeSoundController(
                    catalog: catalog,
                    player: MusicPlayer(
                        session: SkyGazeSampleSilentAudioSession(),
                        makePlayer: { _ in SkyGazeSampleSilentAudioPlayer() },
                        logEvent: { _, _ in }
                    ),
                    // 見本の操作を、本番の計測に混ぜない（下の .audible も同じ）
                    logEvent: { _, _ in }
                )
            case .audible:
                SkyGazeSoundController(catalog: catalog, player: MusicPlayer.shared, logEvent: { _, _ in })
            }
        }
    }

    // MARK: - 曲の一覧の偽物

    /// 決めた曲だけを返す、曲の一覧の偽物 ⭐️（通信しない）
    ///
    /// 引かれた ID と、音声の用意を頼まれた ID を覚える（計測に出し、UI テストが「引き終えた」「鳴らし直していない」を見る）。
    @MainActor
    final class SkyGazeSampleMusicCatalog: ObservableObject, MusicCatalogServiceProtocol {
        // MARK: - Constants

        // 写真の見本の種類（MainActor の外の enum）からも読むので、nonisolated にする

        /// 曲 1
        nonisolated static let firstTrackID = "sample-track-1"
        /// 曲 2
        nonisolated static let secondTrackID = "sample-track-2"
        /// 長い曲名の曲（曲名が切れて、ボタンが押し出されないことを見る）
        nonisolated static let longTitleTrackID = "sample-track-3"
        /// 取り下げ済み（一覧に無い ID）
        nonisolated static let withdrawnTrackID = "sample-track-withdrawn"

        // MARK: - Properties

        /// 引かれた ID（引かれた順）
        @Published private(set) var lookedUpIDs: [String] = []
        /// 音声の用意を頼まれた ID（頼まれた順。鳴らすたびに 1 つ増える）
        @Published private(set) var audioRequestedIDs: [String] = []

        private let mode: SkyGazeSampleSoundMode
        private let tracks: [String: MusicTrack]

        // MARK: - Initialization

        init(mode: SkyGazeSampleSoundMode) {
            self.mode = mode
            var tracks: [String: MusicTrack] = [:]
            for (id, title) in [
                (Self.firstTrackID, "見本のあさやけ"),
                (Self.secondTrackID, "見本のゆうぐれ"),
                (Self.longTitleTrackID, "見本のとても長い曲名は途中で切れてボタンを押し出さない"),
            ] {
                do {
                    tracks[id] = try Self.makeTrack(id: id, title: title)
                } catch {
                    print("❌ SkyGazeSampleMusicCatalog: 見本の曲を作れない id=\(id) error=\(error)")
                }
            }
            self.tracks = tracks
        }

        private static func makeTrack(id: String, title: String) throws -> MusicTrack {
            try MusicTrack(id: id, data: [
                "trackId": id,
                "title": title,
                "mood": "calm",
                "durationSec": NSNumber(value: SkyGazeSampleTone.seconds),
                "storagePath": "music/\(id).m4a",
                "bytes": NSNumber(value: 0),
                "order": NSNumber(value: 0),
                "isActive": NSNumber(value: true),
                "addedAt": Timestamp(date: Date(timeIntervalSince1970: 1_780_000_000)),
            ])
        }

        // MARK: - MusicCatalogServiceProtocol

        /// 見本では使わない（曲を選ぶシートは開かない）
        func selectableTracks(matching _: Mood?) async throws -> [MusicTrack] {
            []
        }

        func track(id: String) async throws -> MusicTrack? {
            lookedUpIDs.append(id)
            return tracks[id]
        }

        func localAudioURL(for track: MusicTrack) async throws -> URL {
            audioRequestedIDs.append(track.id)
            switch mode {
            case .silent:
                // 音を出さない再生の部品はファイルを開かないので、在りかだけを返す
                return URL(fileURLWithPath: "/dev/null")
            case .audible:
                return try SkyGazeSampleTone.fileURL(id: track.id, frequency: Self.frequency(of: track.id))
            }
        }

        /// 曲ごとの音の高さ（Hz。曲が替わったことが耳で分かるように離す）
        private static func frequency(of id: String) -> Double {
            switch id {
            case firstTrackID:
                262
            case secondTrackID:
                392
            default:
                523
            }
        }
    }

    // MARK: - その場で作る音

    /// その場で作る短い音 ⭐️（7.4 用。音声のファイルはリポジトリに置かず、端末の一時フォルダに書く）
    ///
    /// 頭に 1 オクターブ高い短い合図を入れ、その後はだんだん小さくする。ずっと同じ音だと、
    /// 「頭から鳴ったか」「繰り返したか」が耳で分からないため。
    enum SkyGazeSampleTone {
        /// 長さ（秒）
        static let seconds: Double = 4
        /// 頭の合図の長さ（秒）
        private static let markerSeconds: Double = 0.15
        /// 1 秒あたりの標本の数
        private static let sampleRate = 44100

        /// 音声のファイルを用意して、その URL を返す（前に書いた物が残っていれば、それを使う）
        /// - Parameters:
        ///   - id: 曲の ID（ファイルの名前に使う）
        ///   - frequency: 音の高さ（Hz）
        /// - Throws: 一時フォルダに書けないとき
        static func fileURL(id: String, frequency: Double) throws -> URL {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("SkyGazeSampleTone-\(id).wav")
            if !FileManager.default.fileExists(atPath: url.path) {
                try wavData(frequency: frequency).write(to: url, options: .atomic)
            }
            return url
        }

        /// WAV（16 ビット・モノラル）のバイト列を作る
        private static func wavData(frequency: Double) -> Data {
            let sampleCount = Int(seconds * Double(sampleRate))
            let bytesPerSample = 2
            let audioByteCount = sampleCount * bytesPerSample

            var data = Data()
            // 先頭の 44 バイト（WAV の決まりの見出し。数はどれも、下の桁から並べる）
            data.append(contentsOf: Array("RIFF".utf8))
            append(UInt32(36 + audioByteCount), to: &data)
            data.append(contentsOf: Array("WAVEfmt ".utf8))
            append(UInt32(16), to: &data)
            append(UInt16(1), to: &data) // 圧縮なし
            append(UInt16(1), to: &data) // モノラル
            append(UInt32(sampleRate), to: &data)
            append(UInt32(sampleRate * bytesPerSample), to: &data)
            append(UInt16(bytesPerSample), to: &data)
            append(UInt16(8 * bytesPerSample), to: &data)
            data.append(contentsOf: Array("data".utf8))
            append(UInt32(audioByteCount), to: &data)

            for index in 0 ..< sampleCount {
                let time = Double(index) / Double(sampleRate)
                let isMarker = time < markerSeconds
                let pitch = isMarker ? frequency * 2 : frequency
                // 合図は一定の大きさ、その後は 0.4 から 0 へ小さくする（最後が 0 なので、繰り返しのつなぎ目で雑音が出にくい）
                let volume = isMarker ? 0.5 : 0.4 * (1 - time / seconds)
                let value = sin(2 * Double.pi * pitch * time) * volume
                append(Int16(value * Double(Int16.max)), to: &data)
            }
            return data
        }

        /// 数を、下の桁から並べたバイト列にして足す
        private static func append(_ value: some FixedWidthInteger, to data: inout Data) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
    }

    // MARK: - 音を出さない偽物

    /// 何もしない音声の窓口（ほかのアプリの音楽にも触らない）
    private struct SkyGazeSampleSilentAudioSession: AudioSessionControlling {
        func activate() throws {}

        func deactivate() throws {}
    }

    /// 音を出さない再生の部品（止めるまで「鳴っている」扱いのまま）
    private final class SkyGazeSampleSilentAudioPlayer: AudioPlaying {
        var onFinish: (() -> Void)?

        func play(loops _: Bool) -> Bool {
            true
        }

        func stop() {}
    }

    // MARK: - 計測の表示（2 つの見本で共有）

    /// 音の部品と曲の一覧の計測 ⭐️（UI テストが識別子で読む）
    struct SkyGazeSampleSoundHUD: View {
        @ObservedObject var sound: SkyGazeSoundController
        @ObservedObject var catalog: SkyGazeSampleMusicCatalog

        var body: some View {
            Text(sound.isSoundOn ? "on" : "off")
                .accessibilityIdentifier(Self.soundOnIdentifier)
            Text(playerText)
                .accessibilityIdentifier(Self.playerIdentifier)
            Text(Self.listText(catalog.lookedUpIDs))
                .accessibilityIdentifier(Self.lookedUpIdentifier)
            Text(Self.listText(catalog.audioRequestedIDs))
                .accessibilityIdentifier(Self.audioRequestedIdentifier)
        }

        /// 再生の部品の状態の文字（"playing:曲の ID" の形）
        private var playerText: String {
            switch sound.playerState {
            case .idle:
                "idle"
            case let .loading(trackId):
                "loading:\(trackId)"
            case let .playing(trackId):
                "playing:\(trackId)"
            case let .failed(trackId):
                "failed:\(trackId)"
            }
        }

        /// ID の一覧の文字（カンマ区切り。無ければ none）
        private static func listText(_ ids: [String]) -> String {
            ids.isEmpty ? "none" : ids.joined(separator: ",")
        }

        // MARK: - 識別子（UI テストが読む）

        /// 音オンか（on／off）
        static let soundOnIdentifier = "SkyGazeSampleSound.isOn"
        /// 再生の部品の状態
        static let playerIdentifier = "SkyGazeSampleSound.player"
        /// 引かれた曲の ID
        static let lookedUpIdentifier = "SkyGazeSampleSound.lookedUp"
        /// 音声の用意を頼まれた曲の ID
        static let audioRequestedIdentifier = "SkyGazeSampleSound.audioRequested"
    }

    // MARK: - 写真の見本への取り付け

    /// 写真の見本の重ね表示に、本番と同じ音の配線を付ける部品（音の見本の引数が無ければ、何も付けない）
    struct SkyGazeSampleSoundAttachment: ViewModifier {
        /// 音の部品（引数が無ければ nil）
        let sound: SkyGazeSoundController?
        let pages: [SkyGazePage]
        let currentPage: SkyGazePage?
        /// 詳細の板を全面で重ねているか
        let isCovered: Bool
        /// 詳細の板が閉じ終わった回数（本番の画面と同じく、数えて配線へ渡すだけ）
        let coverDismissCount: Int
        let post: (SkyGazePage) -> Post?

        @ViewBuilder
        func body(content: Content) -> some View {
            if let sound {
                content.modifier(SkyGazeSoundWiring(
                    sound: sound,
                    currentPage: currentPage,
                    nearbyTrackIds: SkyGazeSoundPlan.nearbyTrackIds(pages: pages, currentPage: currentPage, post: post),
                    isCovered: isCovered,
                    coverDismissCount: coverDismissCount,
                    trackId: { page in post(page)?.musicTrackId },
                    // 見本は計測を送らないので、いつも false でよい
                    isOwnPost: { _ in false }
                ))
            } else {
                content
            }
        }
    }
#endif
