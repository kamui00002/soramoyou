//
//  SkyAlbumOverviewView.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの初回の前の画面・件数の画面・スキャン中・記録が読めない画面・アルバムが消えた画面
//  （Kiro sky-photo-auto-album タスク15.3・タスク15.4・タスク15.5・タスク15.8・要件3.6・3.8・3.9・4.5・5.1・5.4〜5.6・5.8・5.12・
//  5.14・6.4・8.8・8.13・8.22・9.1・9.11・10.7・12.4・12.5・12.7・12.9）
//
//  - 係が readyForInitialScan（初回の前）・idle（初回済み）・scanning（スキャン中）・storeUnavailable（記録が読めない）・
//    albumMissing（アルバムが消えた）のときに、最初の画面（SkyAlbumHomeView）から出す（スキャン中と記録が読めない画面は
//    タスク15.4、アルバムが消えた画面はタスク15.8 で足した）
//  - 「アルバムを作り直す」は呼び手に返す（ViewModel が係を呼ぶ・タスク15.8）。作り直しの間は、呼び手が actionsDisabled を立てて
//    全部の操作を押せなくする（アルバムが消えた画面だけが渡す。ほかの画面は既定の false）。見た目は目立つボタン（Claudeが決めた）
//  - 「アルバムに入れた写真」・「アルバムに入れない写真」は、追加済み・除外の一覧の画面（SkyAlbumManageView）へ進む
//    NavigationLink にする（タスク15.8。確認の画面への入口と同じ形＝呼び手に返さない・行き先の init は係に触らない）。
//    見た目は普通のボタン（Claudeが決めた）
//  - 何を出すか（題・並べる行・操作）は、ViewModel の readyContent・overviewContent・scanningContent・storeUnavailableContent で
//    決める。この画面は、返った中身を順に並べるだけ（どの件数・理由・注を出すかを、件数の表のテストと陽性対照で確かめられるようにするため）
//  - 「写真をスキャン」・「新しい写真を判定」・「中断」・「再開」・「オフにする」は呼び手に返す（ViewModel が係を呼ぶ）。
//    「再開」はボタンが持つ種類（止まった回の種類）をそのまま返す（タスク15.4）
//  - 「この端末の判定の記録を消す」は、確定の確認（confirmationDialog）を挟んでから呼び手に返す（要件3.9・
//    2026-12-05 の問2 で利用者が決めた）。確認の窓は、そのボタンにだけ付ける（幅の広い画面では、窓がボタンを根元にした
//    吹き出しになる。共通のボタンの作りに付けると、同じ印が全部のボタンに掛かる）。取り消しは OS が付ける標準のものを使い、
//    文言を足さない（Apple の文書の「Dialogs include a standard dismiss action by default.」）
//  - 消せなかったときの窓は、この画面でなく最初の画面が出す（失敗すると係は storeUnavailable になり、この画面ごと消えるため）
//  - 「写真をスキャン」・「新しい写真を判定」・「再開」を目立つボタンにし、「中断」・「オフにする」は普通のボタン、
//    「記録を消す」は普通のボタンに壊す操作の印（destructive）を付ける（タスク15.3・タスク15.4 で Claudeが決めた）
//  - 「アルバムに入れる写真を確かめる」は、候補の確認の画面（SkyAlbumReviewView）へ進む NavigationLink にする（タスク15.6）。
//    呼び手に返さない（Home の ViewModel は何もしない）。見た目は目立つボタン（Claudeが決めた）。行き先の画面の init は係に触らない
//    （NavigationLink は行き先の init を描画のたびに呼ぶので、件数の画面を描いただけで本番の係に触らないため。設定の区画と同じ形）
//  - 「もう一度ぜんぶ判定する」も呼び手に返す（タスク15.5）。見た目は普通のボタンで、確認の窓は挟まない（「中断」で止められる・
//    Claudeが決めた）。アルバムの今の名前と記録の大きさは、見出しを上、値を下の 2 段の行で出す（利用者が決めた）
//  - 自動追加のスイッチ（タスク21.4・要件3.8・11.1）は、操作の並びの中に、説明の文と一緒に札で出す。向きと「押したとき」は呼び手が渡す
//  - 件数の画面では、後から届く行がそろうまで、ボタンの代わりに回る印を出す（呼び手が actionsPending を渡す）。確認の画面・一覧の画面
//    から戻ったときは、離れている間に中身が変わっていれば先頭へ送る（どちらも 2026-12-18 の画面の直しで、利用者が選んだ）
//  - 件数の画面で、行や操作が増減してボタンがずれるときは、一瞬ボタンを隠して回る印を出し、新しい並びで出し直す（2026-12-27 に
//    利用者が選んだ。並びが変わったかは ViewModel の layout(of:) で比べる＝枚数だけが変わったときは隠さない）
//  - 文言は SkyAlbumCopy からだけ読む（画面に日本語を直接書かない）
//

import SwiftUI

/// 空写真の自動アルバムの初回の前の画面・件数の画面・スキャン中・記録が読めない画面・アルバムが消えた画面（タスク15.3・タスク15.4・
/// タスク15.8）
struct SkyAlbumOverviewView: View {
    // MARK: - Properties

    /// 出す中身（ViewModel の readyContent・overviewContent・scanningContent・storeUnavailableContent・albumMissingContent が決めたもの）
    let content: SkyAlbumHomeViewModel.ScanContent
    /// 名前の文に渡すアルバムの名前（係の今の名前、無ければ設定の決まった名前＝SkyAlbumHomeViewModel.albumName）
    let albumName: String
    /// 「写真をスキャン」を押したとき
    let onScan: () -> Void
    /// 「新しい写真を判定」を押したとき
    let onNewPhotos: () -> Void
    /// 「もう一度ぜんぶ判定する」を押したとき（タスク15.5。既定値を付けない＝渡し忘れると組めなくなる）
    let onRescan: () -> Void
    /// 「中断」を押したとき（タスク15.4）
    let onPause: () -> Void
    /// 「再開」を押したとき（渡すのは、ボタンが持つ止まった回の種類・タスク15.4）
    let onResume: (SkyScanKind) -> Void
    /// 「オフにする」を押したとき
    let onDisable: () -> Void
    /// 確定の確認で「記録を消す」を押したとき
    let onErase: () -> Void
    /// 「アルバムを作り直す」を押したとき（タスク15.8。既定値を付けない＝渡し忘れると組めなくなる）
    let onRecreate: () -> Void
    /// 自動追加のスイッチの向き（SkyAlbumHomeViewModel.isAutoAddEnabled・タスク21.4。既定値を付けない）
    let isAutoAddOn: Bool
    /// 自動追加の切り替えを保存している間か（スイッチだけを押せなくする・タスク21.4）
    let isSavingAutoAdd: Bool
    /// 自動追加のスイッチを押したとき（渡すのは新しい向き・タスク21.4）
    let onAutoAdd: (Bool) -> Void
    /// アプリのタブの帯が重なる所に出ているか（ここから開く画面へ渡すだけ。この画面の余白は SkyAlbumHomeView が取る。既定値を付けない）
    let isUnderTabBar: Bool
    /// 全部の操作を押せなくするか（作り直しの間・タスク15.8。アルバムが消えた画面だけが渡す）
    var actionsDisabled = false
    /// 操作のボタンの代わりに回る印を出すか（件数の画面で、後から届く行がそろうまで＝SkyAlbumHomeViewModel.actionsReady の逆。
    /// 2026-12-18 の画面の直し。件数の画面だけが渡し、ほかの画面は既定の false）
    var actionsPending = false
    /// 行や操作が増減してボタンがずれるとき、一瞬ボタンを隠して出し直すか（件数の画面だけが渡す・2026-12-27 の画面の直し）
    var hidesActionsOnShift = false
    /// 「もう一度」を押したとき（記録が読めない・書けない画面。既定値を付けない＝渡し忘れると組めなくなる）
    let onRetry: () -> Void

    /// 記録の消去の確定の確認を出しているか
    @State private var confirmingErase = false
    /// 並びが変わったので、ボタンを隠して回る印を出しているか（2026-12-27 の画面の直し）
    @State private var isShifting = false
    /// 並びが変わった回数（変わるたびに、出し直すまでの待ちを始め直す）
    @State private var shiftCount = 0
    /// 確認の画面・一覧の画面へ進んだときの中身（戻ったときに、離れている間に中身が変わったかを見る・2026-12-18 の画面の直し）
    @State private var contentWhenLeft: SkyAlbumHomeViewModel.ScanContent?

    /// 先頭の印（戻ったときに先頭へ送る的）
    private static let topAnchor = "skyAlbumOverviewTop"
    /// 並びが変わったとき、ボタンを隠しておく長さ（ナノ秒。0.6 秒は Claudeが決めた・測っていない）
    private static let shiftNanoseconds: UInt64 = 600_000_000

    /// ボタンの位置を決めるものと、ボタンを出しているか（前の値と比べるための組）
    private struct ActionsPlacement: Equatable {
        let layout: SkyAlbumHomeViewModel.ScanContent
        let isPending: Bool
    }

    // MARK: - Body

    var body: some View {
        let placement = ActionsPlacement(layout: SkyAlbumHomeViewModel.layout(of: content), isPending: actionsPending)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                    // 題（スキャン中・終わった直後・中断・止まった直後だけ。ほかはナビの題が本機能の名前）
                    if let title = content.title {
                        Text(SkyAlbumCopy.text(title))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundColor(DesignTokens.Colors.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                    }

                    // 行（中身の順に）
                    card {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            ForEach(content.lines, id: \.self) { line in
                                lineView(line)
                            }
                        }
                    }

                    if actionsPending {
                        // 後から届く行（記録の大きさ・判定のしかたの知らせ・アルバムの今の名前）がそろうまで、ボタンを出さない。
                        // 出しておくと、行が足されたときにボタンが下へずれ、押したつもりと別のボタンを押すため（2026-12-16 の実機・
                        // 2026-12-18 に利用者が「ボタンだけ後から出す」を選んだ）。印に文は付けない（文言のキーを足さない）
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DesignTokens.Spacing.md)
                    } else {
                        // 操作（中身の順に。作り直しの間は全部押せない＝タスク15.8）
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                            ForEach(content.actions, id: \.self) { action in
                                actionButton(action)
                            }
                        }
                        .disabled(actionsDisabled)
                        // 並びが変わった直後は、見えなく・押せなく・読めなくして、回る印を重ねる（2026-12-27 に利用者が選んだ）。
                        // 取り除かずに隠すのは、開いている確認の画面・一覧の画面の入口（NavigationLink）や、消去の確認の窓の
                        // 根元が消えると、開いた画面や窓まで閉じうるため。disabled にしないのは、開いた画面のボタンまで
                        // 押せなくなりうるため
                        .allowsHitTesting(!isShifting)
                        .opacity(isShifting ? 0 : 1)
                        .accessibilityHidden(isShifting)
                        .overlay(alignment: .top) {
                            if isShifting {
                                ProgressView()
                                    .padding(.vertical, DesignTokens.Spacing.md)
                            }
                        }
                    }
                }
                .padding()
                // 先頭へ送るときの的（並べた全部を包む）
                .id(Self.topAnchor)
            }
            .onAppear {
                // 確認の画面・一覧の画面から戻ったとき、離れている間に中身（件数・結果の文・ボタン）が変わっていたら先頭へ送る。
                // 下へ送ったまま確定すると、先頭の「〇枚の写真を…入れました」が見えず、確定のボタンがあった所に別のボタンが来るため。
                // 何も変えずに戻ったときは、そのままの位置にする（2026-12-18 に利用者が選んだ）。初めて出たときは前の中身が無いので送らない
                if let left = contentWhenLeft, left != content {
                    // 戻りきってから送る（前例は Style2DPadView の初めの位置合わせ）
                    DispatchQueue.main.async {
                        proxy.scrollTo(Self.topAnchor, anchor: .top)
                    }
                }
                contentWhenLeft = nil
            }
            .onDisappear {
                // 進んだ先から戻ったときに比べる中身（画面ごと消えるときは、覚えも一緒に消える）
                contentWhenLeft = content
            }
            // [placement] で前の値を取っておく（iOS 16 の onChange は新しい値しか渡さないため）
            .onChange(of: placement) { [placement] next in
                // 前も今もボタンを出していて、並びだけが変わったときに隠す（回る印から出し直すときは、もう隠れていたので重ねない）
                guard hidesActionsOnShift, !placement.isPending, !next.isPending, placement.layout != next.layout else {
                    return
                }
                isShifting = true
                shiftCount += 1
            }
            .task(id: shiftCount) {
                // また変わったら、この待ちは取り消されて始め直す（画面が隠れて取り消されたときは、また出たときに始まる）
                guard shiftCount > 0 else {
                    return
                }
                try? await Task.sleep(nanoseconds: Self.shiftNanoseconds)
                guard !Task.isCancelled else {
                    return
                }
                isShifting = false
            }
        }
    }

    // MARK: - Private Views

    /// 1 つの行
    @ViewBuilder
    private func lineView(_ line: SkyAlbumHomeViewModel.ScanLine) -> some View {
        // default を書かない（行の種類が増えたら、ここが組めなくなる）
        switch line {
        case let .text(key):
            sentence(SkyAlbumCopy.text(key))
        case let .albumNameText(key):
            sentence(SkyAlbumCopy.text(key, albumName: albumName))
        case let .count(key, count):
            countRow(name: SkyAlbumCopy.text(key), count: count, isReason: false)
        case let .reasonCount(key, count):
            countRow(name: SkyAlbumCopy.text(key), count: count, isReason: true)
        case let .countText(key, count):
            sentence(SkyAlbumCopy.text(key, count: count))
        case let .countAlbumText(key, count):
            // 数とアルバムの名前を含む文（確定の結果・タスク15.7）
            sentence(SkyAlbumCopy.text(key, count: count, albumName: albumName))
        case let .labeledValue(key, value):
            // 見出しと値（アルバムの今の名前・記録の大きさ・タスク15.5）
            labeledRow(label: SkyAlbumCopy.text(key), value: value)
        }
    }

    /// 文の行
    private func sentence(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .regular, design: .rounded))
            .foregroundColor(DesignTokens.Colors.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 名前と枚数の行（理由ごとの行は、「判定できなかった」の下に下げて、少し小さく出す）
    /// - Parameters:
    ///   - name: 区分・理由の名前
    ///   - count: 枚数
    ///   - isReason: 判定できなかった理由ごとの行か
    private func countRow(name: String, count: Int, isReason: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DesignTokens.Spacing.md)
            Text(SkyAlbumCopy.text(.photoCount, count: count))
                .monospacedDigit()
        }
        .font(.system(size: isReason ? 14 : 16, weight: isReason ? .regular : .semibold, design: .rounded))
        .foregroundColor(isReason ? DesignTokens.Colors.textSecondary : DesignTokens.Colors.textPrimary)
        .padding(.leading, isReason ? DesignTokens.Spacing.lg : 0)
        // VoiceOver では名前と枚数を 1 つにまとめて読む
        .accessibilityElement(children: .combine)
    }

    /// 見出しと値の行（見出しを上、値を下の 2 段・タスク15.5。見出しが長く、アルバムの名前も利用者が自由に変えられるので、
    /// 横に並べると幅の狭い端末で折り返しが重なるため。2 段にすることは利用者が決めた）
    /// - Parameters:
    ///   - label: 見出し
    ///   - value: 値の文
    private func labeledRow(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            Text(label)
                .font(.system(size: 14, weight: .regular, design: .rounded))
                .foregroundColor(DesignTokens.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundColor(DesignTokens.Colors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        // VoiceOver では見出しと値を 1 つにまとめて読む
        .accessibilityElement(children: .combine)
    }

    /// 操作のボタン（「記録を消す」だけは、確定の確認をそのボタンに付ける。「アルバムに入れる写真を確かめる」は確認の画面への入口、
    /// 「アルバムに入れた写真」・「アルバムに入れない写真」は一覧の画面への入口＝タスク15.8）
    @ViewBuilder
    private func actionButton(_ action: SkyAlbumHomeViewModel.ScanAction) -> some View {
        if action == .erase {
            eraseButton
        } else if action == .review {
            reviewLink
        } else if action == .addedList {
            manageLink(.added, action: action)
        } else if action == .excludedList {
            manageLink(.excluded, action: action)
        } else if action == .autoAdd {
            autoAddCard
        } else {
            let button = Button {
                perform(action)
            } label: {
                buttonLabel(action)
            }
            if Self.isPrimary(action) {
                button.buttonStyle(.borderedProminent)
            } else {
                // 小さいボタンは濃い字（空色の背景の上で読めるように。2026-12-18 の画面の直し）
                button.skyAlbumSecondaryButton()
            }
        }
    }

    /// 「この端末の判定の記録を消す」のボタンと、その確定の確認（要件3.9）
    private var eraseButton: some View {
        Button(role: .destructive) {
            perform(.erase)
        } label: {
            buttonLabel(.erase)
        }
        .buttonStyle(.bordered)
        .confirmationDialog(
            SkyAlbumCopy.text(.eraseRecordsButton),
            isPresented: $confirmingErase,
            titleVisibility: .visible
        ) {
            // 取り消しは OS の標準のものが付く（文言を足さない）
            Button(SkyAlbumCopy.text(.eraseConfirmButton), role: .destructive) {
                onErase()
            }
        } message: {
            Text(SkyAlbumCopy.text(.eraseConfirmMessage, albumName: albumName))
        }
    }

    /// 「アルバムに入れる写真を確かめる」（候補の確認の画面への入口・タスク15.6）
    private var reviewLink: some View {
        // 行き先の画面の init は係に触らない（ViewModel は行き先の画面が出たときに作る）
        NavigationLink(destination: SkyAlbumReviewView(isUnderTabBar: isUnderTabBar)) {
            buttonLabel(.review)
        }
        .buttonStyle(.borderedProminent)
    }

    /// 「アルバムに入れた写真」・「アルバムに入れない写真」（追加済み・除外の一覧の画面への入口・タスク15.8）
    /// - Parameters:
    ///   - kind: 一覧の種類
    ///   - action: ボタンの文を引く操作（addedList か excludedList）
    private func manageLink(_ kind: SkyAlbumManageViewModel.Kind, action: SkyAlbumHomeViewModel.ScanAction) -> some View {
        // 行き先の画面の init は係に触らない（ViewModel は行き先の画面が出たときに作る）
        NavigationLink(destination: SkyAlbumManageView(kind: kind, isUnderTabBar: isUnderTabBar)) {
            buttonLabel(action)
        }
        // 小さいボタンと同じ濃い字（2026-12-18 の画面の直し）
        .skyAlbumSecondaryButton()
    }

    /// 自動追加のスイッチと説明の札（タスク21.4・要件11.1）。オン・オフで説明の文を変えない（長さが変わると、下のボタンがずれるため）
    private var autoAddCard: some View {
        card {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                // 向きは画面に写さず、ViewModel の値を読む（保存に失敗したら、前の向きに戻って見えるように）
                Toggle(isOn: Binding(get: { isAutoAddOn }, set: { onAutoAdd($0) })) {
                    Text(Self.title(of: .autoAdd))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundColor(DesignTokens.Colors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .disabled(isSavingAutoAdd)
                // 「確かめる前に入れる」は大事な説明なので、読み上げのヒントにせず、ふつうの文で出す（ヒントは切れるため）
                note(SkyAlbumCopy.text(.autoAddNote, albumName: albumName))
                note(SkyAlbumCopy.text(.autoAddExceptionNote))
                note(SkyAlbumCopy.text(.autoAddOffNote))
            }
        }
    }

    /// スイッチの下の説明の文（行数を制限しない）
    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .regular, design: .rounded))
            .foregroundColor(DesignTokens.Colors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// ボタンの文
    private func buttonLabel(_ action: SkyAlbumHomeViewModel.ScanAction) -> some View {
        Text(Self.title(of: action))
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .frame(maxWidth: .infinity)
            .padding(.vertical, DesignTokens.Spacing.md)
    }

    /// 行を載せる札（説明の画面・許可の画面の札と同じ見た目）
    private func card(@ViewBuilder content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(DesignTokens.Spacing.md)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.lg)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.lg)
                        .stroke(DesignTokens.Colors.glassBorderSecondary, lineWidth: 1)
                }
            )
    }

    // MARK: - Private Methods

    /// 操作を流す
    private func perform(_ action: SkyAlbumHomeViewModel.ScanAction) {
        // default を書かない（操作が増えたら、ここが組めなくなる）
        switch action {
        case .scan:
            onScan()
        case .newPhotos:
            onNewPhotos()
        case .rescan:
            onRescan()
        case .pause:
            onPause()
        case let .resume(kind):
            onResume(kind)
        case .disable:
            onDisable()
        case .erase:
            // すぐ消さず、確定の確認を出す（消すのは確認の「記録を消す」から）
            confirmingErase = true
        case .review, .addedList, .excludedList:
            // 入口は NavigationLink（reviewLink・manageLink）なので、ボタンとしては来ない
            break
        case .autoAdd:
            // スイッチ（autoAddCard）なので、ボタンとしては来ない
            break
        case .recreate:
            onRecreate()
        case .retry:
            onRetry()
        }
    }

    /// 目立つボタンにするか（スキャンを始める 3 つと、候補の確認への入口と、作り直しと、「もう一度」。「もう一度ぜんぶ判定する」は重い操作なので
    /// 目立たせない・タスク15.5）
    private static func isPrimary(_ action: SkyAlbumHomeViewModel.ScanAction) -> Bool {
        // default を書かない（操作が増えたら、ここが組めなくなる）
        switch action {
        case .scan, .newPhotos, .resume, .review, .recreate, .retry:
            true
        case .rescan, .pause, .disable, .erase, .addedList, .excludedList, .autoAdd:
            false
        }
    }

    /// 操作のボタンの文を引く
    private static func title(of action: SkyAlbumHomeViewModel.ScanAction) -> String {
        // default を書かない（操作が増えたら、ここが組めなくなる）
        switch action {
        case .scan:
            SkyAlbumCopy.text(.scanButton)
        case .newPhotos:
            SkyAlbumCopy.text(.newPhotosButton)
        case .rescan:
            SkyAlbumCopy.text(.rescanButton)
        case .pause:
            SkyAlbumCopy.text(.pauseButton)
        case .resume:
            SkyAlbumCopy.text(.resumeButton)
        case .disable:
            SkyAlbumCopy.text(.disableButton)
        case .erase:
            SkyAlbumCopy.text(.eraseRecordsButton)
        case .review:
            SkyAlbumCopy.text(.reviewTitle)
        case .recreate:
            SkyAlbumCopy.text(.recreateButton)
        case .retry:
            SkyAlbumCopy.text(.retryButton)
        case .addedList:
            SkyAlbumCopy.text(.addedListTitle)
        case .excludedList:
            SkyAlbumCopy.text(.excludedListTitle)
        case .autoAdd:
            SkyAlbumCopy.text(.autoAddToggleTitle)
        }
    }
}
