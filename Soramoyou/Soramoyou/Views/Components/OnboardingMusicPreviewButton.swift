//
//  OnboardingMusicPreviewButton.swift
//  Soramoyou
//
//  初回の案内の「空を奏でる」で、曲を 1 つだけ試し聴きするボタン ⭐️
//
//  - 押したときだけ、決めた 1 曲を頭から 1 回流す。もう一度押すと止まる
//  - 曲の情報を読めたときだけボタンを出す（圏外・取り下げ済みでは何も出さず、今までの案内として見せる）
//  - ページをめくる・「スキップ」・「始める」で止める（アプリを裏に回した・電話が来た、は MusicPlayer が止める）
//

import SwiftUI

// MARK: - View

/// 曲を試し聴きする丸いボタンと、その下の失敗の一言
///
/// ⚠️ 状態は持たず、`OnboardingView` が持つ model から読む。案内のページは、入る形を選ぶために
///    同じ中身を何通りも作る（ViewThatFits）ので、ここに持たせると、形が変わったときに消えるため。
struct OnboardingMusicPreviewButton: View {
    // MARK: - Properties

    @ObservedObject private var model: OnboardingMusicPreviewModel
    @ObservedObject private var player: MusicPlayer

    /// 丸の直径（押せる大きさの目安 44pt より少し大きくする）
    private static let diameter: CGFloat = 52

    init(model: OnboardingMusicPreviewModel) {
        self.model = model
        player = model.player
    }

    // MARK: - Body

    var body: some View {
        // 曲を読む前も、失敗の一言が出る前も、同じ高さを取っておく。
        // 後から高さが変わると、上の題と説明がずれたり、ページの形が切り替わったりするため
        VStack(spacing: DesignTokens.Spacing.sm) {
            Group {
                if let track = model.track {
                    playButton(track)
                } else {
                    Color.clear
                }
            }
            .frame(width: Self.diameter, height: Self.diameter)

            Text(MusicPickerSheet.failureMessage)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundColor(.white)
                .shadow(DesignTokens.Shadow.text)
                .opacity(isFailed ? 1 : 0)
                .accessibilityHidden(!isFailed)
        }
        .onChange(of: player.state) { _ in
            // 失敗の文は 3 秒で消えるので、VoiceOver には読み上げで伝える（曲を選ぶシートと同じ）
            if isFailed {
                UIAccessibility.post(notification: .announcement, argument: MusicPickerSheet.failureMessage)
            }
        }
    }

    // MARK: - Private Methods

    /// この曲の音声を用意できなかった直後か
    private var isFailed: Bool {
        guard let track = model.track else { return false }
        return player.state == .failed(trackId: track.id)
    }

    /// ▶・くるくる・❚❚ を出し分ける丸いボタン
    private func playButton(_ track: MusicTrack) -> some View {
        let isActive = player.isActive(track)
        let isLoading = player.state == .loading(trackId: track.id)
        return Button {
            Task { await model.toggle() }
        } label: {
            Group {
                if isLoading {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: isActive ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.white)
                }
            }
            .frame(width: Self.diameter, height: Self.diameter)
            // 下の「次へ」と同じ、白の薄い地
            .background(Circle().fill(Color.white.opacity(0.2)))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isActive ? "\(track.title)の試聴を停止" : "\(track.title)を試聴")
        // くるくるは目でしか分からないので、VoiceOver には言葉で添える（投稿の詳細のボタンと同じ）
        .accessibilityValue(isLoading ? "読み込み中" : "")
    }
}

// MARK: - Model

/// 案内の試し聴きの中身（曲を読む・鳴らす・止める）
@MainActor
final class OnboardingMusicPreviewModel: ObservableObject {
    /// 試し聴きできる曲。nil の間はボタンを出さない（まだ読んでいない・取り下げ済み・読めなかった）
    @Published private(set) var track: MusicTrack?

    let player: MusicPlayer
    private let catalog: any MusicCatalogServiceProtocol
    private let logEvent: (String, [String: Any]) -> Void

    /// 曲のあるページを、今見せているか。
    /// 指でめくっている途中は、離れたページのボタンがまだ画面に残って押せるので、これで断る
    private var isPreviewPageShown = false

    /// - Parameters:
    ///   - catalog: 曲の情報を引き、音声を端末に用意する部品
    ///   - player: 曲を鳴らす部品。省くと `MusicPlayer.shared`
    ///   - logEvent: 解析イベントの送り口（名前と項目）
    init(
        catalog: any MusicCatalogServiceProtocol = MusicCatalogService(),
        // 初期値の式では MainActor の `.shared` を読めないので、nil を受けて中で選ぶ（PostMusicButtonModel と同じ）
        player: MusicPlayer? = nil,
        logEvent: @escaping (String, [String: Any]) -> Void = { name, parameters in
            LoggingService.shared.logEvent(name, parameters: parameters)
        }
    ) {
        self.catalog = catalog
        self.player = player ?? .shared
        self.logEvent = logEvent
    }

    /// ページが変わった（最初のページが出たときも呼ぶ）。鳴っていれば止め、曲のあるページなら曲の情報を読む
    ///
    /// 読むだけで、鳴らさない。読めなかったときは、次にこのページへ来たときに読み直す。
    /// - Parameter previewTrackID: 今のページで試し聴きする曲の ID（曲の無いページは nil）
    func showPage(previewTrackID: String?) async {
        // 音声を用意している途中でも、止めれば後から鳴り出さない（MusicPlayer が操作の番号で見分ける）
        player.stop()
        isPreviewPageShown = previewTrackID != nil

        guard let previewTrackID, track == nil else { return }
        do {
            // 取り下げ済みは nil が返る。行き来して 2 回読んでいたとき、先に読めた曲を消さないよう、読めたときだけ入れる
            if let loaded = try await catalog.track(id: previewTrackID) {
                track = loaded
            }
        } catch {
            // 圏外など。案内は今までどおり見せるので、画面には何も出さず、原因だけ残す
            print("❌ 案内の曲を引けない id=\(previewTrackID) error=\(error)")
        }
    }

    /// 案内を終えた（「スキップ」「始める」）。鳴っていれば止める
    func finish() {
        isPreviewPageShown = false
        player.stop()
    }

    /// ボタンを押した。止まっていれば鳴らし、鳴っていれば（音声を用意している途中も）止める
    func toggle() async {
        guard isPreviewPageShown, let track else { return }
        // 鳴らし始めるときだけ送る。`music_track_previewed` とは分ける
        // （混ぜると、曲を選ぶ画面の「試聴 → 採用」の割合が崩れるため）
        if !player.isActive(track) {
            logEvent("onboarding_music_previewed", ["track_id": track.id, "track_title": track.title])
        }
        await player.toggle(track, catalog: catalog)
    }
}
