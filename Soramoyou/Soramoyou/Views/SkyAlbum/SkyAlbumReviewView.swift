//
//  SkyAlbumReviewView.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの候補の確認の画面（Kiro sky-photo-auto-album タスク15.6・要件7.1〜7.4・7.8・7.11）
//
//  - 件数の画面の「アルバムに入れる写真を確かめる」（SkyAlbumOverviewView の NavigationLink）から開く。出すものは ViewModel の display で決める
//    - 読み込み中：文なしの ProgressView（読み込み中の文のキーは無いので、文を足さない）
//    - 一覧：区画「空 N 枚」と「保留 N 枚（空かもしれない写真）」。どちらも 3 列の格子で、縮小画像の下にボタン
//      （2026-12-06 の問3 で利用者が決めた）。候補が 0 枚の区画は見出しだけ（「候補がありません」の文は無い＝限り）
//    - 読めない：理由の文（文言の errorKey。理由が無い・文の無い理由ならもう一度を促す文）
//  - 1 枚の見た目とボタンは、ViewModel の cell（6 マスの表）で決める。外した空は薄く、採った保留は印つき（共通の印 checkmark.circle.fill。
//    chevron.right と同じく共通の印なので直に書く・Claudeが決めた）。押すと ViewModel の drop・adopt・undo（係で 1 枚ずつ書く）
//  - 書けなかったときは、理由の文を一覧の上に出す（ViewModel の writeFailure。書けないと係は storeUnavailable になり、最初の画面の入口が
//    消えて、この画面は戻される見込み＝テストでは流れない）
//  - 縮小画像は、1 枚ごとに見えている間だけ読んで持ち、見えなくなったら手放す（task と onDisappear・要件7.11）。取り出せない写真
//    （iCloud だけ・許可が変わった）は空の枠のまま（限り）。縮小画像は VoiceOver から隠す（写真の中身を説明する文のキーが無い＝限り）。
//    「入れない」には VoiceOver の補足（dropHint）を付ける
//  - 確定のボタン（confirmAddButton）はタスク15.7。この画面は選ぶだけ
//  - ViewModel は @StateObject の autoclosure で作る。この画面の init は係に触らない（NavigationLink は行き先の画面の init を
//    件数の画面の描画のたびに呼ぶので、描いただけで本番の係を作らないため。入るたびに ViewModel を作り直し、記録を読み直す）
//  - 文言は SkyAlbumCopy からだけ読む（画面に日本語を直接書かない）
//

import SwiftUI
import UIKit

/// 空写真の自動アルバムの候補の確認の画面（タスク15.6）
struct SkyAlbumReviewView: View {
    // MARK: - Properties

    /// 画面の状態（本番の係で作る。作るのはこの画面が出たとき）
    @StateObject private var viewModel = SkyAlbumReviewViewModel()

    /// 格子の列（3 列・同じ幅）
    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.sm),
        count: 3
    )

    // MARK: - Body

    var body: some View {
        ZStack {
            // 背景グラデーション（最初の画面と同じ）
            LinearGradient(
                colors: DesignTokens.Colors.daySkyGradient,
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            content
        }
        .navigationTitle(SkyAlbumCopy.text(.reviewTitle))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // 開いたときの読み（係の reviewCandidates は ViewModel が 1 回だけ呼ぶ。待たない）
            viewModel.open()
        }
    }

    // MARK: - Private Views

    /// display ごとの中身
    @ViewBuilder
    private var content: some View {
        switch viewModel.display {
        case .loading:
            ProgressView()
        case let .list(sky, hold):
            listView(sky: sky, hold: hold)
        case let .unavailable(error):
            unavailableView(error)
        }
    }

    /// 一覧（書けなかった理由・空の区画・保留の区画の順）
    private func listView(
        sky: [SkyAlbumReviewViewModel.Candidate],
        hold: [SkyAlbumReviewViewModel.Candidate]
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                // 書けなかった理由（取り消しのように文の無い失敗では出さない）
                if let key = viewModel.writeFailure.flatMap(SkyAlbumCopy.errorKey) {
                    sentence(SkyAlbumCopy.text(key))
                }
                section(.sky, items: sky)
                section(.hold, items: hold)
            }
            .padding()
        }
    }

    /// 1 つの区画（見出し・保留の注・3 列の格子）
    private func section(
        _ section: SkyAlbumReviewViewModel.Section,
        items: [SkyAlbumReviewViewModel.Candidate]
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            // 見出し（区画の名前と枚数。VoiceOver では 1 つにまとめて読む）
            HStack(alignment: .firstTextBaseline) {
                Text(SkyAlbumCopy.text(section == .sky ? .skySectionTitle : .holdSectionTitle))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                Spacer(minLength: DesignTokens.Spacing.md)
                Text(SkyAlbumCopy.text(.photoCount, count: items.count))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundColor(DesignTokens.Colors.textPrimary)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if section == .hold {
                // 保留の注（空かもしれない写真）
                Text(SkyAlbumCopy.text(.holdSectionNote))
                    .font(.system(size: 13, weight: .regular, design: .rounded))
                    .foregroundColor(DesignTokens.Colors.textSecondary)
            }

            // 3 列の格子（見えている分だけ作る＝縮小画像も見えている間だけ読む）
            LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.sm) {
                ForEach(items) { item in
                    SkyAlbumReviewCell(
                        cell: SkyAlbumReviewViewModel.cell(section, item.choice),
                        loadThumbnail: { [viewModel] pixelSize in
                            await viewModel.thumbnail(for: item.id, pixelSize: pixelSize)
                        },
                        onAction: { action in
                            perform(action, for: item.id)
                        }
                    )
                    // 写真ごとに縮小画像を持ち直す（同じ枠に別の写真が来ても、前の写真の画像を出さない）
                    .id(item.id)
                }
            }
        }
    }

    /// 読めない（理由の文。理由が無い・文の無い理由なら、もう一度を促す文）
    private func unavailableView(_ error: SkyAlbumError?) -> some View {
        sentence(SkyAlbumCopy.text(error.flatMap(SkyAlbumCopy.errorKey) ?? .errorTryAgain))
            .padding()
    }

    /// 文の行
    private func sentence(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .regular, design: .rounded))
            .foregroundColor(DesignTokens.Colors.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Private Methods

    /// 1 枚のボタンを流す
    private func perform(_ action: SkyAlbumReviewViewModel.CellAction, for id: SkyPhotoID) {
        // default を書かない（ボタンが増えたら、ここが組めなくなる）
        switch action {
        case .drop:
            viewModel.drop(id)
        case .adopt:
            viewModel.adopt(id)
        case .undo:
            viewModel.undo(id)
        }
    }
}

// MARK: - 1 枚

/// 候補の 1 枚（縮小画像とボタン）。縮小画像は見えている間だけ持つ（要件7.11）
private struct SkyAlbumReviewCell: View {
    // MARK: - Properties

    /// 見た目とボタン（ViewModel の cell が決めたもの）
    let cell: SkyAlbumReviewViewModel.Cell
    /// 縮小画像を読む（ViewModel の thumbnail）
    let loadThumbnail: (CGSize) async -> UIImage?
    /// ボタンを押したとき
    let onAction: (SkyAlbumReviewViewModel.CellAction) -> Void

    /// 縮小画像（見えている間だけ持つ。見えなくなったら手放す）
    @State private var image: UIImage?

    /// 縮小画像の大きさ（ピクセル。3 列の 1 枚の幅の、3 倍の画面に足りる大きさ）
    private static let thumbnailPixelSize = CGSize(width: 360, height: 360)

    // MARK: - Body

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.xs) {
            thumbnail
            Button {
                onAction(cell.action)
            } label: {
                Text(Self.title(of: cell.action))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            // 「入れない」だけ、写真が残ることを補足する（文言の dropHint）
            .accessibilityHint(cell.action == .drop ? SkyAlbumCopy.text(.dropHint) : "")
        }
        .task {
            // 見えたら読む（見えなくなると取り消され、手放した後にまた見えたら読み直す）
            image = await loadThumbnail(Self.thumbnailPixelSize)
        }
        .onDisappear {
            // 見えなくなったら手放す（縮小画像を残さない・7.11）
            image = nil
        }
    }

    // MARK: - Private Views

    /// 縮小画像（正方形に切り抜く。外した空は薄く、採った保留は印つき。取り出せなければ空の枠）
    private var thumbnail: some View {
        Rectangle()
            .fill(DesignTokens.Colors.glassBorderSecondary)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
            .overlay(alignment: .topTrailing) {
                if cell.look == .marked {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white, .blue)
                        .padding(DesignTokens.Spacing.xs)
                }
            }
            .opacity(cell.look == .dimmed ? 0.4 : 1)
            // 写真の中身を説明する文のキーが無いので、VoiceOver から隠す（ボタンの文だけを読む）
            .accessibilityHidden(true)
    }

    // MARK: - Private Methods

    /// ボタンの文を引く
    private static func title(of action: SkyAlbumReviewViewModel.CellAction) -> String {
        // default を書かない（ボタンが増えたら、ここが組めなくなる）
        switch action {
        case .drop:
            SkyAlbumCopy.text(.dropButton)
        case .adopt:
            SkyAlbumCopy.text(.adoptButton)
        case .undo:
            SkyAlbumCopy.text(.undoChoiceButton)
        }
    }
}
