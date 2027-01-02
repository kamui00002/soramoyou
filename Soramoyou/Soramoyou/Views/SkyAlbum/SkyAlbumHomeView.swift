//
//  SkyAlbumHomeView.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの最初の画面（Kiro sky-photo-auto-album タスク15.1 の後半・タスク15.2・タスク15.3・タスク15.4・
//  タスク15.5・タスク15.8・要件3.2・3.3・3.5・3.6・3.8・3.9・4.1・4.2・4.5・5.1・5.4〜5.6・5.8・5.12・5.14・6.4・8.8・8.13・8.22・
//  10.7・12.4・12.5・12.7・12.9）
//
//  - 設定画面の区画（SkyAlbumSettingsEntry）から開く。出すものは ViewModel の display で決める
//    - 読み込み中：文なしの ProgressView（読み込み中の文のキーは無いので、文を足さない）
//    - 説明の画面：SkyAlbumIntroView（「オンにする」で係の setEnabled(true)）
//    - 許可の画面：SkyAlbumPermissionView（タスク15.2。中身は ViewModel の permissionContent。
//      「続ける」で係の requestPermissionFromExplanation、「オフにする」で係の setEnabled(false)）
//    - 初回の前の画面・件数の画面：SkyAlbumOverviewView（タスク15.3。中身は ViewModel の readyContent・overviewContent。
//      「写真をスキャン」・「新しい写真を判定」・「再開」で係の startScan、「記録を消す」は確定の確認の後に係の eraseRecords。
//      タスク15.5 で、件数の画面に足すもの〔ViewModel の overviewExtras〕と「もう一度ぜんぶ判定する」を足した）
//    - スキャン中・記録が読めない画面：同じ SkyAlbumOverviewView（タスク15.4。中身は ViewModel の scanningContent・
//      storeUnavailableContent。「中断」で係の pauseScan）
//    - 押した後の準備：題「写真を判定しています」と回る印だけ（タスク15.4。ボタンを出さない＝2 回目を押させない。文言は足さない）
//    - アルバムが消えた画面：同じ SkyAlbumOverviewView（タスク15.8。中身は ViewModel の albumMissingContent。
//      「アルバムを作り直す」で係の recreateAlbum。作り直しの間は全部の操作を押せない）
//    - 仮の表示：本機能の名前と「オフにする」だけ（2026-12-04 の問2 で利用者が決めた。文言は今のキーだけ）。
//      needsPermission(全写真)（係の決め方では来ない）のときだけ出す（タスク15.8 でアルバムが消えたを外した）
//  - 記録を消せなかったときの窓（題と理由の文・操作は OS の標準の「OK」だけ）は、switch の外（この画面の ZStack）に付ける
//    （失敗すると係は storeUnavailable になり、表示が記録が読めない画面へ替わって件数の画面ごと消えるので、件数の画面に付けた窓は出ないため）
//  - 作り直せなかったときの窓（題「「写真」アプリにアルバムを作れませんでした」と理由の文・タスク15.8）も、同じ理由で switch の外に
//    付ける（途中で許可が下がると、表示が許可の画面へ替わる）。消去の窓と同じ ZStack に 2 つ重ねず、switch を包む content に付ける
//    （同じ部品に窓を 2 つ付けると片方しか出ない OS があるため・Claudeが決めた）
//  - 開いたら ViewModel の open を呼ぶ（係の refreshOnOpen は ViewModel が 1 回だけ呼ぶ）
//  - この画面を出したまま、アプリが裏（background）から戻ったら、ViewModel の refreshAfterReturn を呼ぶ（2026-12-18 の画面の直し⑥・
//    利用者が選んだ）。確認の画面・一覧の画面へ進んでいる間と、裏へ回らずに戻ったとき（コントロールセンターなど）は呼ばない
//  - ViewModel は @StateObject の autoclosure で作る。この画面の init は係に触らない
//    （NavigationLink は行き先の画面の init を設定画面の描画のたびに呼ぶので、設定を開いただけで本番の係を作らないため）
//  - 文言は SkyAlbumCopy からだけ読む（画面に日本語を直接書かない）
//

import SwiftUI

/// 空写真の自動アルバムの最初の画面（タスク15.1・タスク15.2・タスク15.3・タスク15.4・タスク15.8）
struct SkyAlbumHomeView: View {
    // MARK: - Properties

    /// アプリのタブの帯が重なる所に出ているか（プロフィールから開いたら true・設定のシートから開いたら false。
    /// SkyAlbumTabBarInset.swift。既定値を付けない）
    let isUnderTabBar: Bool

    /// 画面の状態（本番の係で作る。作るのはこの画面が出たとき）
    @StateObject private var viewModel = SkyAlbumHomeViewModel()
    /// アプリが前にいるか・裏にいるか（裏から戻ったときに比べ直す・2026-12-18 の画面の直し⑥）
    @Environment(\.scenePhase) private var scenePhase
    /// この画面が見えているか（確認の画面・一覧の画面へ進んでいる間は、戻っても比べ直さない）
    @State private var isShown = false
    /// 最後に裏へ回ったか（コントロールセンターを引いた・通知を見ただけの「前→一時→前」では比べ直さない）
    @State private var wentToBackground = false

    // MARK: - Body

    var body: some View {
        ZStack {
            // 背景グラデーション（設定画面と同じ）
            LinearGradient(
                colors: DesignTokens.Colors.daySkyGradient,
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            content
                // 作り直せなかったときの窓（タスク15.8。switch を包む content に付ける＝表示が替わっても残る。操作を渡さないので、
                // OS が標準の「OK」を付ける）
                .alert(
                    SkyAlbumCopy.text(.createFailedTitle),
                    isPresented: recreateFailurePresented,
                    actions: {},
                    message: {
                        // 理由の文（取り消しのように文の無い失敗では出さない＝題だけ）
                        if let key = viewModel.recreateFailure.flatMap(SkyAlbumCopy.errorKey) {
                            Text(SkyAlbumCopy.text(key))
                        }
                    }
                )
        }
        // アプリのタブの帯の分の余白（説明・許可・件数など、この画面が出す中身の全部に効く）
        .skyAlbumTabBarInset(isUnderTabBar)
        // 記録を消せなかったときの窓（switch の外に付ける。操作を渡さないので、OS が標準の「OK」を付ける）
        .alert(
            SkyAlbumCopy.text(.eraseFailedTitle),
            isPresented: eraseFailurePresented,
            actions: {},
            message: {
                // 理由の文（取り消しのように文の無い失敗では出さない）
                if let key = viewModel.eraseFailure.flatMap(SkyAlbumCopy.errorKey) {
                    Text(SkyAlbumCopy.text(key))
                }
            }
        )
        .navigationTitle(SkyAlbumCopy.text(.featureName))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            isShown = true
            // 開いたときの読み（係の refreshOnOpen は ViewModel が 1 回だけ呼ぶ。待たない）
            viewModel.open()
        }
        .onDisappear {
            isShown = false
        }
        .onChange(of: scenePhase) { phase in
            // この画面を出したまま、アプリが裏から戻ったら、開いたときと同じ比較をもう 1 回する（写真アプリでアルバムを消して
            // 戻ったときに、開き直さずに「見つかりません」を出すため・2026-12-18 の画面の直し⑥・利用者が選んだ）。待たない
            switch phase {
            case .background:
                wentToBackground = true
            case .active:
                if wentToBackground, isShown {
                    viewModel.refreshAfterReturn()
                }
                wentToBackground = false
            case .inactive:
                break
            @unknown default:
                break
            }
        }
    }

    // MARK: - Private Views

    /// display ごとの中身
    @ViewBuilder
    private var content: some View {
        switch viewModel.display {
        case .loading:
            ProgressView()
        case .intro:
            SkyAlbumIntroView(albumName: viewModel.albumName) {
                Task {
                    await viewModel.enable()
                }
            }
        case let .permission(kind):
            SkyAlbumPermissionView(
                content: SkyAlbumHomeViewModel.permissionContent(kind),
                onContinue: {
                    Task {
                        await viewModel.continueToPermission()
                    }
                },
                onDisable: {
                    Task {
                        await viewModel.disable()
                    }
                }
            )
        case let .readyToScan(ending, lowPower):
            overviewView(
                SkyAlbumHomeViewModel.readyContent(
                    ending: ending, lowPower: lowPower, hasUnfinished: viewModel.hasUnfinishedInitialScan
                )
            )
        case let .overview(counts, ending):
            // 確定の結果（タスク15.7）と、件数の画面に足すもの（タスク15.5）も渡す。結果の文は行の一番先頭に出る。
            // 後から届く行がそろうまでは、ボタンの代わりに回る印を出す（2026-12-18 の画面の直し）
            overviewView(
                SkyAlbumHomeViewModel.overviewContent(
                    counts,
                    ending: ending,
                    applied: viewModel.lastApplied,
                    extras: viewModel.overviewExtras
                ),
                actionsPending: !viewModel.actionsReady,
                hidesActionsOnShift: true
            )
        case .starting:
            startingView
        case let .scanning(progress):
            overviewView(SkyAlbumHomeViewModel.scanningContent(progress, continues: viewModel.continuesAfterLeaving))
        case let .storeUnavailable(error):
            // 「もう一度」の読み直しの間は、ボタンの代わりに回る印を出す（2026-12-27 の画面の直し）
            overviewView(SkyAlbumHomeViewModel.storeUnavailableContent(error), actionsPending: viewModel.isRetrying)
        case .albumMissing:
            // 作り直しの間は全部の操作を押せない（タスク15.8）
            overviewView(SkyAlbumHomeViewModel.albumMissingContent(), actionsDisabled: viewModel.isRecreating)
        case .provisional:
            provisionalView
        }
    }

    /// 初回の前の画面・件数の画面・スキャン中・記録が読めない画面・アルバムが消えた画面（タスク15.3・タスク15.4・タスク15.8。
    /// どれも中身を受け取って並べるだけ）
    /// - Parameters:
    ///   - content: ViewModel の readyContent・overviewContent・scanningContent・storeUnavailableContent・albumMissingContent が
    ///     決めた中身
    ///   - actionsDisabled: 全部の操作を押せなくするか（作り直しの間・アルバムが消えた画面だけが渡す）
    ///   - actionsPending: 操作のボタンの代わりに回る印を出すか（件数の画面は後から届く行がそろうまで・2026-12-18 の画面の直し。
    ///     記録が読めない・書けない画面は「もう一度」の読み直しの間・2026-12-27 の画面の直し）
    ///   - hidesActionsOnShift: 並びが変わったとき、一瞬ボタンを隠すか（件数の画面だけが渡す・2026-12-27 の画面の直し）
    private func overviewView(
        _ content: SkyAlbumHomeViewModel.ScanContent,
        actionsDisabled: Bool = false,
        actionsPending: Bool = false,
        hidesActionsOnShift: Bool = false
    ) -> some View {
        SkyAlbumOverviewView(
            content: content,
            albumName: viewModel.albumName,
            onScan: {
                // 係はすぐ戻る。進み具合と終わりは、係の状態と最後の回の購読で表示に届く（待たない）
                viewModel.startInitialScan()
            },
            onNewPhotos: {
                viewModel.judgeNewPhotos()
            },
            onRescan: {
                // 係はすぐ戻る（新しい写真を判定と同じく待たない・タスク15.5）
                viewModel.rescan()
            },
            onPause: {
                Task {
                    await viewModel.pause()
                }
            },
            onResume: { kind in
                // 係はすぐ戻る（写真をスキャンと同じく待たない）
                viewModel.resume(kind)
            },
            onDisable: {
                Task {
                    await viewModel.disable()
                }
            },
            onErase: {
                Task {
                    await viewModel.eraseRecords()
                }
            },
            onRecreate: {
                // すぐ戻る。作れたら係の状態の購読で件数の画面に替わる（待たない・タスク15.8）
                viewModel.recreateAlbum()
            },
            isAutoAddOn: viewModel.isAutoAddEnabled,
            isSavingAutoAdd: viewModel.isSavingAutoAdd,
            onAutoAdd: { enabled in
                // すぐ戻る。保存の終わりは ViewModel の値で届く（待たない・タスク21.4）
                viewModel.setAutoAdd(enabled)
            },
            isUnderTabBar: isUnderTabBar,
            actionsDisabled: actionsDisabled,
            actionsPending: actionsPending,
            hidesActionsOnShift: hidesActionsOnShift,
            onRetry: {
                // すぐ戻る。読めたら係の状態の購読で画面が替わる（待たない）
                viewModel.retry()
            }
        )
    }

    /// 作り直せなかったときの窓を出しているか（閉じたら ViewModel の失敗を下ろす・タスク15.8）
    private var recreateFailurePresented: Binding<Bool> {
        Binding(
            get: { viewModel.recreateFailure != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissRecreateFailure()
                }
            }
        )
    }

    /// 記録を消せなかったときの窓を出しているか（閉じたら ViewModel の失敗を下ろす）
    private var eraseFailurePresented: Binding<Bool> {
        Binding(
            get: { viewModel.eraseFailure != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissEraseFailure()
                }
            }
        )
    }

    /// 押した後の準備（題「写真を判定しています」と回る印だけ・タスク15.4）。ボタンを出さないので 2 回目を押せない
    private var startingView: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            Text(SkyAlbumCopy.text(.scanningTitle))
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(DesignTokens.Colors.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            ProgressView()
        }
        .padding()
    }

    /// 仮の表示（本機能の名前と「オフにする」だけ。needsPermission(全写真)＝係の決め方では来ない、のときだけ出す）
    private var provisionalView: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            Text(SkyAlbumCopy.text(.featureName))
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(DesignTokens.Colors.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            Button {
                Task {
                    await viewModel.disable()
                }
            } label: {
                Text(SkyAlbumCopy.text(.disableButton))
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DesignTokens.Spacing.md)
            }
            // 小さいボタンは濃い字（空色の背景の上で読めるように。2026-12-18 の画面の直し）
            .skyAlbumSecondaryButton()
        }
        .padding()
    }
}
