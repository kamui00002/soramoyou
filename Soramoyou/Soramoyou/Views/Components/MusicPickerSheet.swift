//
//  MusicPickerSheet.swift
//  Soramoyou
//
//  投稿に付ける曲を選ぶシート ⭐️
//  設計は docs/design-music.md §3.6。
//
//  - 行を押すと選ぶ。左の ▶ を押すと試聴する（その曲だけ。自動で次の曲には進まない）
//  - 「完了」で投稿に反映する。「キャンセル」と下へのスワイプは、何も変えずに閉じる
//

import SwiftUI

struct MusicPickerSheet: View {
    // MARK: - Properties

    @ObservedObject var viewModel: PostViewModel
    @ObservedObject private var player = MusicPlayer.shared
    @Environment(\.dismiss) private var dismiss

    /// このシートで押した行。nil は「まだ何も押していない」。
    /// 「完了」まで投稿には反映しない。何も押さずに「完了」したときは、曲に触っていない扱いにする
    /// （再編集で、取り下げ済みの曲の ID を残すため）。
    @State private var choice: Choice?
    /// 開くたびに一覧を取り直している間は true
    @State private var isLoading = true

    /// 押した行
    private enum Choice {
        case noMusic
        case track(MusicTrack)

        var track: MusicTrack? {
            switch self {
            case .noMusic: nil
            case let .track(track): track
            }
        }
    }

    /// ✓ を付ける曲の ID（nil は「曲なし」に付ける）
    private var checkedTrackId: String? {
        if let choice {
            choice.track?.id
        } else {
            viewModel.selectedMusicTrack?.id
        }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            content
                .safeAreaInset(edge: .bottom) {
                    Text("曲は AI で作ったオリジナルです")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(.bar)
                }
                // ⚠️ 外さない。半分の高さのシートは、新しい iOS では半透明になる。
                //    後ろの投稿画面の青空が透けて、青い ▶ や赤い失敗の文が読めなくなる
                .background(Color(.systemBackground))
                .navigationTitle("曲をえらぶ")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完了") {
                            if let choice {
                                viewModel.selectMusicTrack(choice.track)
                            }
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .task {
            // 開くたびに取り直す（公開したばかりの曲が、アプリを開き直さなくても出るように）
            await viewModel.loadMusicTracks()
            isLoading = false
            // 出ている曲の数を送るので、一覧が決まってから 1 回だけ送る
            LoggingService.shared.logEvent("music_picker_opened", parameters: viewModel.musicPickerOpenedParameters)
        }
        .onChange(of: player.state) { state in
            // 失敗の文は 3 秒で消えるので、VoiceOver には読み上げで伝える
            if case .failed = state {
                UIAccessibility.post(notification: .announcement, argument: Self.failureMessage)
            }
        }
        // 「完了」「キャンセル」・スワイプのどれで閉じても、試聴を止める
        .onDisappear { player.stop() }
    }

    // MARK: - 一覧

    /// 曲の音声を用意できなかったときの短い文（案内の試し聴きも同じ文を出すので、ここ 1 か所に置く）
    static let failureMessage = "曲を読み込めませんでした"

    @ViewBuilder
    private var content: some View {
        if isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                noMusicRow
                ForEach(viewModel.musicTracks) { track in
                    trackRow(track)
                }
            }
            .listStyle(.plain)
        }
    }

    private var noMusicRow: some View {
        selectButton(isSelected: checkedTrackId == nil) {
            choice = .noMusic
        } label: {
            Image(systemName: "circle.slash")
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            Text("曲なし")
            Spacer(minLength: 0)
        }
    }

    /// 曲 1 つの行。ボタンが 2 つある（左の ▶＝試聴・残り全部＝選ぶ）
    private func trackRow(_ track: MusicTrack) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                previewButton(track)
                selectButton(isSelected: checkedTrackId == track.id) {
                    choice = .track(track)
                } label: {
                    Text(track.title)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if let mood = track.mood {
                        tag(mood.displayName, color: .secondary)
                    }
                    if track.isNew() {
                        tag("新着", color: .orange)
                    }
                }
                .accessibilityLabel(Self.accessibilityLabel(for: track))
            }
            if player.state == .failed(trackId: track.id) {
                Text(Self.failureMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    // 曲名の左端にそろえる（▶ の幅 44 ＋ 間 12）
                    .padding(.leading, 56)
                    .padding(.bottom, 4)
            }
        }
    }

    /// 選ぶボタン（右端に ✓）
    /// - Parameter label: 行の中身。右へ寄せる `Spacer` は中身の側に 1 つだけ入れる
    ///   （ここにも足すと、空きを半分ずつ分け合って、札が行の真ん中に浮く）
    private func selectButton(
        isSelected: Bool,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> some View
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                label()
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                    // 隠すだけにして場所は取っておく（選ぶたびに札の位置がずれないように）
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        // ⚠️ List の中では、既定の見た目のボタンは行のどこを押しても動く。▶ と押し分けるために .plain にする
        .buttonStyle(.plain)
        // 「選択中」は VoiceOver がこの印から読む
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func previewButton(_ track: MusicTrack) -> some View {
        let isActive = player.isActive(track)
        return Button {
            // 止めるときは送らない
            if !isActive {
                LoggingService.shared.logEvent("music_track_previewed", parameters: Self.previewedParameters(for: track))
            }
            Task { await player.toggle(track, catalog: viewModel.musicCatalog) }
        } label: {
            Group {
                if player.state == .loading(trackId: track.id) {
                    ProgressView()
                } else {
                    Image(systemName: isActive ? "pause.fill" : "play.fill")
                        .foregroundStyle(.tint)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isActive ? "\(track.title)の試聴を停止" : "\(track.title)を試聴")
    }

    /// 気分・新着の札
    private func tag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay(Capsule().stroke(color.opacity(0.5), lineWidth: 1))
            .fixedSize()
    }

    // MARK: - 純関数

    /// 行の読み上げ（例:「あさやけ、穏やか、新着」）
    static func accessibilityLabel(for track: MusicTrack, now: Date = Date()) -> String {
        [track.title, track.mood?.displayName, track.isNew(now: now) ? "新着" : nil]
            .compactMap { $0 }
            .joined(separator: "、")
    }

    /// 計装 `music_track_previewed` の項目
    static func previewedParameters(for track: MusicTrack) -> [String: Any] {
        [
            "track_id": track.id,
            "track_title": track.title,
            "track_mood": track.mood?.rawValue ?? "none",
        ]
    }
}
