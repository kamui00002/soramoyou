//
//  PostMusicButton.swift
//  Soramoyou
//
//  投稿の詳細画面で、投稿に付いた曲を聴くボタン ⭐️
//  設計は docs/design-music.md §3.8。置き場所は PostDetailView（HomeView.swift）と
//  GalleryDetailView の、いいねの行のすぐ上。
//
//  - 押したときだけ鳴る（自動では鳴らさない）。もう一度押すと止まる。30 秒の切り出しを 1 回流して止まる
//  - 曲が付いていない・取り下げ済み・曲の情報を引けない投稿では、何も出さない（エラーも出さない）
//  - 画面を離れると止まる（アプリを閉じた・電話が来た、は MusicPlayer が止める）
//  - 上に別の画面を全面で重ねたときも止まる。⚠️ 全面で重ねても下の画面の onDisappear は呼ばれない
//    （2026-12-10 にシミュレーターで実測）ので、重ねたかどうかを呼ぶ側から `isCovered` で受け取る
//

import SwiftUI

// MARK: - View

/// 投稿の曲を聴くボタン
///
/// 曲の ID が無い投稿では何も描かない（並びの間も空けない）。
struct PostMusicButton: View {
    // MARK: - Properties

    /// 投稿に付いた曲の ID（`Post.musicTrackId`）
    let musicTrackId: String?
    /// 見ている人の投稿か（計装 `music_played` の `is_own_post`）
    let isOwnPost: Bool
    /// 詳細画面の上に、別の画面（タグ詳細・再編集・レシピの編集画面）を全面で重ねているか。true になったら止める。
    /// 写真の全画面はわざと含めない（写真を大きく見ながら聴ける・2026-12-11 利用者の決定）
    let isCovered: Bool

    // MARK: - Body

    var body: some View {
        if let musicTrackId {
            PostMusicButtonContent(trackId: musicTrackId, isOwnPost: isOwnPost, isCovered: isCovered)
                // 再編集で曲が変わったら、中身を作り直して曲を引き直す
                // （PostDetailView は再編集の保存の後に投稿を取り直して差し替える）
                .id(musicTrackId)
        }
    }
}

/// 曲の ID がある投稿の、ボタンの中身
private struct PostMusicButtonContent: View {
    // MARK: - Properties

    let trackId: String
    let isOwnPost: Bool
    let isCovered: Bool

    @StateObject private var model = PostMusicButtonModel()
    @ObservedObject private var player = MusicPlayer.shared
    /// 右端の印（▶・くるくる・❚❚）の枠の一辺。ボタンの文字（.subheadline）に合わせて伸び縮みさせる。
    /// 固定の 18pt だと、文字を大きくしたときに記号だけ枠からはみ出すため。既定の文字の大きさでは 18pt のまま
    @ScaledMetric(relativeTo: .subheadline) private var stateIconSide: CGFloat = 18

    // MARK: - Body

    var body: some View {
        switch model.phase {
        case .looking:
            // 曲を引いている間は何も見せない。
            // `.task` を付ける相手として、大きさ 0 の透明な部品を置く（何も無いところに付けた `.task` は動かない）
            Color.clear
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
                .task { await model.load(trackId: trackId) }
        case let .ready(track):
            button(track)
        case .unavailable:
            // 取り下げ済み・一覧に無い ID・圏外で引けなかった → 何も出さない（設計書 §3.8）
            EmptyView()
        }
    }

    // MARK: - Private Methods

    /// 「♪ 曲名 ▶」のボタンと、失敗したときの文
    private func button(_ track: MusicTrack) -> some View {
        let display = PostMusicButtonModel.display(for: track, playerState: player.state)
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                Task { await model.toggle(isOwnPost: isOwnPost) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "music.note")
                    Text(track.title)
                        .lineLimit(1)
                    stateIcon(display)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(DesignTokens.Colors.textPrimary)
                .padding(.horizontal, 16)
                // 押せる大きさを 44pt 以上にする（HIG）
                .frame(minHeight: 44)
                .background(Capsule().fill(DesignTokens.Colors.glassSecondary))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            // 中の ♪ と ▶ を別々に読まず、「曲 あさやけ を再生」と読む（曲を選ぶシートの試聴ボタンと同じ付け方）
            .accessibilityLabel(PostMusicButtonModel.accessibilityLabel(title: track.title, display: display))
            // 音声を用意している間（くるくる）は「読み込み中」と添える。くるくるは目でしか分からないため
            .accessibilityValue(PostMusicButtonModel.accessibilityValue(display: display))

            if display == .failed {
                Text(PostMusicButtonModel.failureMessage)
                    .font(.caption)
                    .foregroundColor(DesignTokens.Colors.error)
            }
        }
        // 画面を離れたら止める（詳細のシートを閉じた・前の画面へ戻った）。
        // 他の画面で鳴らし始めた曲までは止めない（model の中で確かめる）
        .onDisappear { model.stopIfActive() }
        // 上に別の画面を全面で重ねたら止める。全面で重ねたときは onDisappear が呼ばれないため、
        // 呼ぶ側が教える「覆われた」で止める（止め方は onDisappear と同じ＝この曲のときだけ）
        .onChange(of: isCovered) { covered in
            if covered { model.stopIfActive() }
        }
        // 失敗の文は 3 秒で消えるので、VoiceOver には読み上げで伝える（曲を選ぶシートと同じ）
        .onChange(of: player.state) { state in
            if state == .failed(trackId: track.id) {
                UIAccessibility.post(notification: .announcement, argument: PostMusicButtonModel.failureMessage)
            }
        }
    }

    /// 右端の印（▶・くるくる・❚❚）。幅をそろえて、切り替わっても曲名が動かないようにする
    @ViewBuilder
    private func stateIcon(_ display: PostMusicButtonModel.Display) -> some View {
        Group {
            switch display {
            case .loading:
                ProgressView()
                    .controlSize(.small)
                    .tint(DesignTokens.Colors.textPrimary)
            case .playing:
                Image(systemName: "pause.fill")
            case .stopped, .failed:
                Image(systemName: "play.fill")
            }
        }
        .frame(width: stateIconSide, height: stateIconSide)
    }
}

// MARK: - Model

/// 詳細画面の曲のボタンの中身（どの曲を出すか・押したときの動き）
///
/// 見た目の決め方（`display`）と計装の項目（`playedParameters`）は純関数にして、試験で固定する。
@MainActor
final class PostMusicButtonModel: ObservableObject {
    /// 曲を引いた結果
    enum Phase: Equatable {
        /// 引いている
        case looking
        /// 出す曲が決まった
        case ready(MusicTrack)
        /// 出さない（取り下げ済み・一覧に無い ID・引けなかった）
        case unavailable
    }

    /// ボタンの見た目
    enum Display: Equatable {
        /// 止まっている（▶）
        case stopped
        /// 音声を端末に用意している（くるくる）
        case loading
        /// 鳴っている（❚❚）
        case playing
        /// 用意できなかった（▶ と、下に失敗の文）
        case failed
    }

    /// 曲の音声を用意できなかったときの文（「空を仰ぐ」の重ね表示も同じ文を出すので、ここ 1 か所に置く）
    static let failureMessage = "曲を読み込めませんでした。通信環境を確認してください"

    @Published private(set) var phase: Phase = .looking

    private let catalog: any MusicCatalogServiceProtocol
    private let player: MusicPlayer
    private let logEvent: (String, [String: Any]) -> Void

    /// - Parameters:
    ///   - catalog: 曲の情報を引き、音声を端末に用意する部品
    ///   - player: 曲を鳴らす部品（アプリ全体で 1 つ。曲を選ぶシートの試聴と同じもの）。省くと `MusicPlayer.shared`
    ///   - logEvent: 解析イベントの送り口（名前と項目）
    init(
        catalog: any MusicCatalogServiceProtocol = MusicCatalogService(),
        // 引数の初期値の式は MainActor の外で評価されるため、そこでは `.shared` を読めない（Swift 6 では誤り）。
        // nil を受けて、MainActor の中の init 本体で選ぶ（DailyPickViewModel の sessionLog と同じ形）
        player: MusicPlayer? = nil,
        logEvent: @escaping (String, [String: Any]) -> Void = { name, parameters in
            LoggingService.shared.logEvent(name, parameters: parameters)
        }
    ) {
        self.catalog = catalog
        self.player = player ?? .shared
        self.logEvent = logEvent
    }

    /// 投稿の曲の ID から、出す曲を引く
    /// - Parameter trackId: 投稿に付いた曲の ID
    func load(trackId: String) async {
        do {
            let track = try await catalog.track(id: trackId)
            phase = track.map(Phase.ready) ?? .unavailable
        } catch {
            // 圏外で、曲の情報が端末にも残っていないときなど。
            // ボタンは出さず、写真は今までどおり見せる（取り下げ済みと同じ扱い）。原因はログに残す
            print("❌ 投稿の曲を引けない id=\(trackId) error=\(error)")
            phase = .unavailable
        }
    }

    /// ボタンを押した。止まっていれば鳴らし、鳴っていれば（音声を用意している途中も）止める
    /// - Parameter isOwnPost: 見ている人の投稿か
    func toggle(isOwnPost: Bool) async {
        guard case let .ready(track) = phase else { return }
        // 鳴らし始めるときだけ送る（止めるとき・最後まで流れたときは送らない・設計書 §6）
        if !player.isActive(track) {
            logEvent("music_played", Self.playedParameters(for: track, isOwnPost: isOwnPost))
        }
        await player.toggle(track, catalog: catalog)
    }

    /// 画面を離れたときに止める
    ///
    /// この曲を鳴らしている（用意している）ときだけ止める。
    /// 別の画面で鳴らし始めた曲まで止めると、画面を重ねたときに後から開いた側の曲が消えるため。
    func stopIfActive() {
        guard case let .ready(track) = phase, player.isActive(track) else { return }
        player.stop()
    }

    // MARK: - 純関数

    /// 再生の部品の状態から、この曲のボタンの見た目を決める（他の曲の状態は「止まっている」に見せる）
    static func display(for track: MusicTrack, playerState: MusicPlayer.State) -> Display {
        switch playerState {
        case let .loading(trackId) where trackId == track.id:
            .loading
        case let .playing(trackId) where trackId == track.id:
            .playing
        case let .failed(trackId) where trackId == track.id:
            .failed
        default:
            .stopped
        }
    }

    /// VoiceOver の読み上げ（例:「曲 あさやけ を再生」）。押すと止まる状態のときは「停止」
    static func accessibilityLabel(title: String, display: Display) -> String {
        switch display {
        case .loading, .playing:
            "曲 \(title) を停止"
        case .stopped, .failed:
            "曲 \(title) を再生"
        }
    }

    /// VoiceOver で名前の後に読む状態。音声を用意している間（くるくる）だけ「読み込み中」、ほかは空
    static func accessibilityValue(display: Display) -> String {
        display == .loading ? "読み込み中" : ""
    }

    /// 計装 `music_played` の項目（設計書 §6）
    static func playedParameters(for track: MusicTrack, isOwnPost: Bool) -> [String: Any] {
        [
            "track_id": track.id,
            "track_title": track.title,
            "is_own_post": isOwnPost,
        ]
    }
}
