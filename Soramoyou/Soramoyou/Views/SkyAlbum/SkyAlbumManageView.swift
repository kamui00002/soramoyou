//
//  SkyAlbumManageView.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの、追加済みと除外の一覧の画面（Kiro sky-photo-auto-album タスク15.8・要件9.1〜9.3・9.11・9.12）
//
//  - 最初の画面の件数の画面の「アルバムに入れた写真」・「アルバムに入れない写真」から NavigationLink で開く。
//    出すものは ViewModel（SkyAlbumManageViewModel）の display で決める
//    - 読み込み中：文なしの ProgressView（確認の画面と同じ）
//    - 一覧：3 列（狭い画面だけ 2 列）の格子。1 枚ごとに縮小画像と、その下にボタン（追加済みは「アルバムから外す」・除外は「候補に戻す」＝ViewModel の
//      action(of:) で決める）。0 枚（開いたときに、ライブラリにある写真が無い）なら空の格子のまま（閉じない）
//    - 読めない：理由の文（文言の errorKey。理由が無い・文の無い理由ならもう一度を促す文＝確認の画面と同じ）
//  - 「アルバムから外す」は、確定の確認（confirmationDialog・題はアルバムの名前入り）を挟んでから ViewModel の operate を呼ぶ。
//    確認の窓はそのボタンにだけ付ける（記録の消去と同じ形。iOS 27 の iPhone では吹き出しで出て、外を押して閉じる）。
//    「候補に戻す」は確認なしで呼ぶ（Claudeが決めた）
//  - 操作の間（ViewModel の isOperating）は全部のボタンを押せない（二度押し・別の写真の押しで係を 2 回呼ばない）
//  - 操作が失敗したら窓（題は ViewModel の failure の題・文は理由の errorKey。操作を渡さないので OS が標準の「OK」を付ける）
//  - 閉じる印（ViewModel の shouldClose）が立ったら自分で閉じる（最後の 1 枚を外した・戻した、係の状態が件数の画面でなくなった）。
//    アプリの最低版は iOS 16 なので onChange(of:initial:) が使えず、onChange は初めの値では呼ばれない。作ったときにもう立っている
//    （係が件数の画面でない）回のために、onAppear でも見る（相談役の指摘）
//  - 縮小画像は、1 枚ごとに見えている間だけ読んで持ち、見えなくなったら手放す（確認の画面と同じ task と onDisappear）。
//    写真の中身を説明する文のキーが無いので、VoiceOver から隠す（ボタンの文だけを読む）
//  - ViewModel は @StateObject の autoclosure で作る。この画面の init は係に触らない
//    （NavigationLink は行き先の画面の init を件数の画面の描画のたびに呼ぶので、描いただけで本番の係に触らないため）
//  - 文言は SkyAlbumCopy からだけ読む（画面に日本語を直接書かない）。印（SkyAlbumCopy の removeFromAlbum）は使わない
//    （確認の画面と同じく文だけのボタン）
//

import SwiftUI

/// 空写真の自動アルバムの、追加済みと除外の一覧の画面（タスク15.8）
struct SkyAlbumManageView: View {
    // MARK: - Properties

    /// アプリのタブの帯が重なる所に出ているか（SkyAlbumTabBarInset.swift）
    private let isUnderTabBar: Bool

    /// 画面の状態（本番の係で作る。作るのはこの画面が出たとき）
    @StateObject private var viewModel: SkyAlbumManageViewModel

    /// 自分で閉じる（閉じる印が立ったとき）
    @Environment(\.dismiss) private var dismiss

    /// 格子の列の数（ふつうは確認の画面と同じ 3 列）
    ///
    /// 幅 320 の画面（小さい iPhone の拡大表示）で 3 列にすると、「アルバムから外す」が縮めても入らず「アルバムから…」と切れるので、
    /// 狭いときだけ 2 列にする（幅 375 以上は 3 列で切れない）
    /// - Parameter width: 一覧の幅
    /// - Returns: 列の数
    static func columnCount(width: CGFloat) -> Int {
        width < 360 ? 2 : 3
    }

    // MARK: - Init

    /// 一覧の種類で作る（係に触らない。ViewModel は @StateObject の autoclosure で、この画面が出たときに作る）
    /// - Parameters:
    ///   - kind: 一覧の種類
    ///   - isUnderTabBar: アプリのタブの帯が重なる所に出ているか（既定値を付けない）
    init(kind: SkyAlbumManageViewModel.Kind, isUnderTabBar: Bool) {
        self.isUnderTabBar = isUnderTabBar
        _viewModel = StateObject(wrappedValue: SkyAlbumManageViewModel(kind: kind))
    }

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
        // アプリのタブの帯の分の余白（最後の行のボタンを帯の上まで送れるように）
        .skyAlbumTabBarInset(isUnderTabBar)
        .navigationTitle(SkyAlbumCopy.text(SkyAlbumManageViewModel.title(of: viewModel.kind)))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // 作ったときにもう閉じる印が立っている（係が件数の画面でない）なら、読まずに閉じる（iOS 16 の onChange は初めの値で呼ばれない）
            if viewModel.shouldClose {
                dismiss()
                return
            }
            // 開いたときの読み（係の manageLists は ViewModel が 1 回だけ呼ぶ。待たない）
            viewModel.open()
        }
        // 閉じる印が立ったら自分で閉じる
        .onChange(of: viewModel.shouldClose) { shouldClose in
            if shouldClose {
                dismiss()
            }
        }
        // 操作の失敗の窓（操作を渡さないので、OS が標準の「OK」を付ける）
        .alert(
            SkyAlbumCopy.text(viewModel.failure?.title ?? SkyAlbumManageViewModel.failureTitle(of: viewModel.kind)),
            isPresented: failurePresented,
            actions: {},
            message: {
                // 理由の文（取り消しのように文の無い失敗では出さない＝題だけ）
                if let key = viewModel.failure.flatMap({ SkyAlbumCopy.errorKey($0.reason) }) {
                    Text(SkyAlbumCopy.text(key))
                }
            }
        )
    }

    /// 操作の失敗の窓を出しているか（閉じたら ViewModel の失敗を下ろす）
    private var failurePresented: Binding<Bool> {
        Binding(
            get: { viewModel.failure != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissFailure()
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
        case let .list(ids):
            listView(ids)
        case let .unavailable(error):
            unavailableView(error)
        }
    }

    /// 一覧（格子。見えている分だけ作る＝縮小画像も見えている間だけ読む）
    private func listView(_ ids: [SkyPhotoID]) -> some View {
        // 列の数を決めるために、一覧の幅を読む（狭い画面だけ 2 列にする）
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                    // 区画の中身（見出しと並び）は ViewModel が決める（自動で入れた写真があるときだけ見出しで分ける・タスク21.4）
                    let sections = SkyAlbumManageViewModel.sections(of: ids, autoAdded: viewModel.autoAdded, kind: viewModel.kind)
                    ForEach(sections, id: \.title) { section in
                        sectionView(section, columnCount: Self.columnCount(width: proxy.size.width))
                    }
                }
                // 操作の間は全部のボタンを押せない（中身に付ける。ScrollView に付けると、送る手も止まりうるため）
                .disabled(viewModel.isOperating)
                .padding()
            }
        }
    }

    /// 1 つの区画（見出しと格子・タスク21.4。見出しの見た目は確認の画面の区画と同じ）
    private func sectionView(_ section: SkyAlbumManageViewModel.Section, columnCount: Int) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            if let title = section.title {
                HStack(alignment: .firstTextBaseline) {
                    Text(SkyAlbumCopy.text(title))
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: DesignTokens.Spacing.md)
                    Text(SkyAlbumCopy.text(.photoCount, count: section.ids.count))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundColor(DesignTokens.Colors.textPrimary)
                // VoiceOver では名前と枚数を 1 つにまとめ、見出しとして読む
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            grid(section, columnCount: columnCount)
        }
    }

    /// 同じ幅の列の格子（列の数は columnCount(width:) が決める）
    private func grid(_ section: SkyAlbumManageViewModel.Section, columnCount: Int) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.sm), count: columnCount)
        return LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.sm) {
            // 何枚目かも渡す（VoiceOver で、どの写真のボタンかを読むため・2026-12-27 の画面の直し）
            ForEach(Array(section.ids.enumerated()), id: \.element) { index, id in
                SkyAlbumManageCell(
                    action: SkyAlbumManageViewModel.action(of: viewModel.kind),
                    group: SkyAlbumManageViewModel.photoName(of: section, kind: viewModel.kind),
                    number: index + 1,
                    albumName: viewModel.albumName,
                    loadThumbnail: { [viewModel] pixelSize in
                        await viewModel.thumbnail(for: id, pixelSize: pixelSize)
                    },
                    onOperate: {
                        viewModel.operate(id)
                    }
                )
                // 写真ごとに縮小画像を持ち直す（同じ枠に別の写真が来ても、前の写真の画像を出さない）
                .id(id)
            }
        }
    }

    /// 読めない（理由の文。理由が無い・文の無い理由なら、もう一度を促す文）
    private func unavailableView(_ error: SkyAlbumError?) -> some View {
        Text(SkyAlbumCopy.text(error.flatMap(SkyAlbumCopy.errorKey) ?? .errorTryAgain))
            .font(.system(size: 15, weight: .regular, design: .rounded))
            .foregroundColor(DesignTokens.Colors.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .padding()
    }
}

// MARK: - 1 枚

/// 一覧の 1 枚（縮小画像とボタン）。縮小画像は見えている間だけ持つ
private struct SkyAlbumManageCell: View {
    // MARK: - Properties

    /// 押したときの操作（ViewModel の action(of:) が決めたもの。外すだけ確認を挟む）
    let action: SkyAlbumManageViewModel.Action
    /// VoiceOver で読む区画の呼び名のキー
    let group: SkyAlbumCopy.Key
    /// 区画の中で何枚目か（1 から）
    let number: Int
    /// 外す確認の題に入れるアルバムの名前
    let albumName: String
    /// 縮小画像を読む（ViewModel の thumbnail）
    let loadThumbnail: (CGSize) async -> UIImage?
    /// 操作を流す（外すは確認の「外す」の後、戻すは押してすぐ）
    let onOperate: () -> Void

    /// 縮小画像（見えている間だけ持つ。見えなくなったら手放す）
    @State private var image: UIImage?
    /// 外す確認を出しているか
    @State private var confirmingRemoval = false

    /// 縮小画像の大きさ（ピクセル。確認の画面と同じ）
    private static let thumbnailPixelSize = CGSize(width: 360, height: 360)

    // MARK: - Body

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.xs) {
            thumbnail
            button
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
            // 見えなくなったら手放す（縮小画像を残さない）
            image = nil
        }
    }

    // MARK: - Private Views

    /// 縮小画像（正方形に切り抜く。取り出せなければ空の枠）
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
            // 写真の中身を説明する文のキーが無いので、VoiceOver から隠す（ボタンの方が、何枚目かと操作を読む）
            .accessibilityHidden(true)
    }

    /// 1 枚のボタン（外すは確定の確認をこのボタンに付ける）
    private var button: some View {
        Button {
            perform()
        } label: {
            Text(Self.title(of: action))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
        }
        // 小さいボタンは濃い字（空色の背景の上で読めるように。2026-12-18 の画面の直し）
        .skyAlbumSecondaryButton()
        .controlSize(.small)
        // どの写真のボタンかを読む（例「アルバムに入れた写真、3枚目、アルバムから外す」。見える文は変えない・2026-12-27 に利用者が選んだ）
        .accessibilityLabel(SkyAlbumCopy.photoLabel(group: group, number: number, action: Self.title(of: action)))
        .confirmationDialog(
            SkyAlbumCopy.text(.removeConfirmTitle, albumName: albumName),
            isPresented: $confirmingRemoval,
            titleVisibility: .visible
        ) {
            // 取り消しは OS の標準のもの（記録の消去の確認と同じく、文言を足さない）
            Button(SkyAlbumCopy.text(.removeConfirmAction), role: .destructive) {
                onOperate()
            }
        } message: {
            Text(SkyAlbumCopy.text(.removeConfirmMessage))
        }
    }

    // MARK: - Private Methods

    /// ボタンを押した（外すは確認を出す、戻すはすぐ流す）
    private func perform() {
        // default を書かない（操作が増えたら、ここが組めなくなる）
        switch action {
        case .remove:
            confirmingRemoval = true
        case .restore:
            onOperate()
        }
    }

    /// ボタンの文を引く
    private static func title(of action: SkyAlbumManageViewModel.Action) -> String {
        // default を書かない（操作が増えたら、ここが組めなくなる）
        switch action {
        case .remove:
            SkyAlbumCopy.text(.removeButton)
        case .restore:
            SkyAlbumCopy.text(.undoExcludeButton)
        }
    }
}
