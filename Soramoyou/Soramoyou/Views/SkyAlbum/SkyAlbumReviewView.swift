//
//  SkyAlbumReviewView.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの候補の確認の画面（Kiro sky-photo-auto-album タスク15.6・要件7.1〜7.4・7.8・7.11）
//
//  - 件数の画面の「アルバムに入れる写真を確かめる」（SkyAlbumOverviewView の NavigationLink）から開く。出すものは ViewModel の display で決める
//    - 読み込み中：文なしの ProgressView（読み込み中の文のキーは無いので、文を足さない）
//    - 一覧：区画「空 N 枚」と「保留 N 枚（空が少しだけの写真や、空かもしれない写真）」。どちらも 3 列の格子で、縮小画像の下にボタン
//      （2026-12-06 の問3 で利用者が決めた）。候補が 0 枚の区画は見出しだけ（「候補がありません」の文は無い＝限り）
//    - 読めない：理由の文（文言の errorKey。理由が無い・文の無い理由ならもう一度を促す文）
//  - 1 枚の見た目とボタンは、ViewModel の cell（6 マスの表）で決める。外した空は薄く、採った保留は印つき（共通の印 checkmark.circle.fill。
//    chevron.right と同じく共通の印なので直に書く・Claudeが決めた）。押すと ViewModel の drop・adopt・undo（係で 1 枚ずつ書く）
//  - 書けなかったときは、理由の文を一覧の上に出す（ViewModel の writeFailure。書けないと係は storeUnavailable になり、最初の画面の入口が
//    消えて、この画面は戻される見込み＝テストでは流れない）
//  - 縮小画像は、1 枚ごとに見えている間だけ読んで持ち、見えなくなったら手放す（task と onDisappear・要件7.11）。取り出せない写真
//    （iCloud だけ・許可が変わった）は空の枠のまま（限り）。縮小画像は VoiceOver から隠す（写真の中身を説明する文のキーが無い＝限り）。
//    「入れない」には VoiceOver の補足（dropHint）を付ける
//  - 確定（タスク15.7）：一覧の下に帯（safeAreaInset）を出し、入れる枚数とアルバムの名前の文（confirmAddSummary）と、
//    ボタン（confirmAddButton、失敗の後は retryAddButton）を並べる。帯の中身は ViewModel の confirmBar（0 枚なら帯を出さない・問1）。
//    確定の間はボタンを押せない。失敗の文は一覧の上（ViewModel の failureLines）。同じ名前のアルバムがあれば、下から出る画面
//    （SkyAlbumConflictSheet・問2）で選ばせる。成功したら自分で閉じる（ViewModel の finished・問3。結果の文は最初の画面が出す）
//  - 帯・シート・自分で閉じる動きは、テストでは流れない（シミュレーターで見る）
//  - ViewModel は @StateObject の autoclosure で作る。この画面の init は係に触らない（NavigationLink は行き先の画面の init を
//    件数の画面の描画のたびに呼ぶので、描いただけで本番の係を作らないため。入るたびに ViewModel を作り直し、記録を読み直す）
//  - 文言は SkyAlbumCopy からだけ読む（画面に日本語を直接書かない）
//

import SwiftUI
import UIKit

/// 空写真の自動アルバムの候補の確認の画面（タスク15.6）
struct SkyAlbumReviewView: View {
    // MARK: - Properties

    /// アプリのタブの帯が重なる所に出ているか（SkyAlbumTabBarInset.swift。既定値を付けない）
    let isUnderTabBar: Bool

    /// 画面の状態（本番の係で作る。作るのはこの画面が出たとき）
    @StateObject private var viewModel = SkyAlbumReviewViewModel()

    /// 自分で閉じる（確定が成功したとき・タスク15.7）
    @Environment(\.dismiss) private var dismiss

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
        // 下の帯（入れる写真が 1 枚以上の一覧のときだけ・タスク15.7）
        .safeAreaInset(edge: .bottom) {
            if let bar = viewModel.confirmBar {
                confirmBarView(bar)
            }
        }
        // アプリのタブの帯の分の余白（確定の帯の外側に付ける＝確定の帯がタブの帯の上に乗る）
        .skyAlbumTabBarInset(isUnderTabBar)
        .navigationTitle(SkyAlbumCopy.text(.reviewTitle))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // 開いたときの読み（係の reviewCandidates は ViewModel が 1 回だけ呼ぶ。待たない）
            viewModel.open()
        }
        // 同じ名前のアルバムの選択（タスク15.7・問2）
        .sheet(isPresented: albumChoiceBinding) {
            SkyAlbumConflictSheet(
                albums: viewModel.albumChoices ?? [],
                albumName: viewModel.albumName,
                onChoose: { choice in
                    viewModel.chooseAlbum(choice)
                }
            )
        }
        // 確定が成功したら自分で閉じる（タスク15.7・問3）
        .onChange(of: viewModel.finished) { finished in
            if finished {
                dismiss()
            }
        }
    }

    /// 同じ名前のアルバムの下から出る画面を出すか（タスク15.7）
    ///
    /// 出すのは一覧が nil でないとき。閉じた（下へ引いた）ときだけ、set に false が来るので ViewModel の一覧を下ろす。
    /// onDismiss には付けない（閉じ終わりの遅い呼び出しが、新しい一覧で出し直したシートを消しうるため・相談役の指摘）
    private var albumChoiceBinding: Binding<Bool> {
        Binding(
            get: { viewModel.albumChoices != nil },
            set: { presented in
                if !presented {
                    viewModel.dismissAlbumChoice()
                }
            }
        )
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

    /// 一覧（確定の失敗・書けなかった理由・空の区画・保留の区画の順）
    private func listView(
        sky: [SkyAlbumReviewViewModel.Candidate],
        hold: [SkyAlbumReviewViewModel.Candidate]
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                // 確定の失敗（題・入らなかった枚数・理由の順・タスク15.7）
                if let failure = viewModel.applyFailure {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                        ForEach(SkyAlbumReviewViewModel.failureLines(failure), id: \.self) { line in
                            sentence(Self.text(of: line))
                        }
                    }
                }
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
                // 保留の注（空が少しだけの写真や、空かもしれない写真）
                Text(SkyAlbumCopy.text(.holdSectionNote))
                    .font(.system(size: 13, weight: .regular, design: .rounded))
                    .foregroundColor(DesignTokens.Colors.textSecondary)
            }

            // 3 列の格子（見えている分だけ作る＝縮小画像も見えている間だけ読む）
            LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.sm) {
                // 何枚目かも渡す（VoiceOver で、どの写真のボタンかを読むため・2026-12-27 の画面の直し）
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    SkyAlbumReviewCell(
                        cell: SkyAlbumReviewViewModel.cell(section, item.choice),
                        group: SkyAlbumReviewViewModel.photoName(of: section),
                        number: index + 1,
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
    /// - Parameters:
    ///   - text: 出す文
    ///   - color: 字の色（既定は空色の下地に置く白。下地が OS の色で替わる帯だけ .primary を渡す）
    private func sentence(_ text: String, color: Color = DesignTokens.Colors.textPrimary) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .regular, design: .rounded))
            .foregroundColor(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 下の帯（入れる枚数とアルバムの名前の文・確定のボタン・タスク15.7・要件7.7）
    ///
    /// 下地（regularMaterial）はライト表示で白っぽくなるので、文の字も OS の色で替わる .primary にする
    /// （白のままだとライト表示で読めなかった・2026-12-08 の案で利用者が承認した）
    private func confirmBarView(_ bar: SkyAlbumReviewViewModel.ConfirmBar) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            sentence(
                SkyAlbumCopy.text(.confirmAddSummary, count: bar.count, albumName: viewModel.albumName),
                color: .primary
            )
            Button {
                viewModel.confirm()
            } label: {
                Text(SkyAlbumCopy.text(bar.button))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            // 確定の間は押せない（二度押しで 2 回渡さない）
            .disabled(!bar.enabled)
        }
        .padding()
        .background(.regularMaterial)
    }

    // MARK: - Private Methods

    /// 失敗の文の 1 行を引く（タスク15.7）
    private static func text(of line: SkyAlbumReviewViewModel.FailureLine) -> String {
        // default を書かない（行の種類が増えたら、ここが組めなくなる）
        switch line {
        case let .text(key):
            SkyAlbumCopy.text(key)
        case let .countText(key, count):
            SkyAlbumCopy.text(key, count: count)
        }
    }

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
    /// VoiceOver で読む区画の呼び名のキー
    let group: SkyAlbumCopy.Key
    /// 区画の中で何枚目か（1 から）
    let number: Int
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
            // 小さいボタンは濃い字（空色の背景の上で読めるように。2026-12-18 の画面の直し）
            .skyAlbumSecondaryButton()
            .controlSize(.small)
            // どの写真のボタンかを読む（例「空の写真、3枚目、入れない」。見える文は変えない・2026-12-27 に利用者が選んだ）
            .accessibilityLabel(SkyAlbumCopy.photoLabel(group: group, number: number, action: Self.title(of: cell.action)))
            // 「入れない」だけ、写真が残ることを補足する（文言の dropHint）
            .accessibilityHint(cell.action == .drop ? SkyAlbumCopy.text(.dropHint) : "")
        }
        .task {
            // 見えたら読む（見えなくなると取り消され、手放した後にまた見えたら読み直す）
            let loaded = await loadThumbnail(Self.thumbnailPixelSize)
            // 待つ間に見えなくなっていたら入れない（下で手放した後に入ると、見えない 1 枚に残るため）
            guard !Task.isCancelled else {
                return
            }
            image = loaded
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
            // 写真の中身を説明する文のキーが無いので、VoiceOver から隠す（ボタンの方が、何枚目かと操作を読む）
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
