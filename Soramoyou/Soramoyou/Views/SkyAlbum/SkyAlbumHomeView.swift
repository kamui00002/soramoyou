//
//  SkyAlbumHomeView.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの最初の画面（Kiro sky-photo-auto-album タスク15.1 の後半・タスク15.2・タスク15.3・タスク15.4・
//  要件3.2・3.3・3.5・3.6・3.8・3.9・4.1・4.2・4.5・5.1・5.4〜5.6・5.8・5.12・5.14・6.4・12.4・12.5・12.7）
//
//  - 設定画面の区画（SkyAlbumSettingsEntry）から開く。出すものは ViewModel の display で決める
//    - 読み込み中：文なしの ProgressView（読み込み中の文のキーは無いので、文を足さない）
//    - 説明の画面：SkyAlbumIntroView（「オンにする」で係の setEnabled(true)）
//    - 許可の画面：SkyAlbumPermissionView（タスク15.2。中身は ViewModel の permissionContent。
//      「続ける」で係の requestPermissionFromExplanation、「オフにする」で係の setEnabled(false)）
//    - 初回の前の画面・件数の画面：SkyAlbumOverviewView（タスク15.3。中身は ViewModel の readyContent・overviewContent。
//      「写真をスキャン」・「新しい写真を判定」・「再開」で係の startScan、「記録を消す」は確定の確認の後に係の eraseRecords）
//    - スキャン中・記録が読めない画面：同じ SkyAlbumOverviewView（タスク15.4。中身は ViewModel の scanningContent・
//      storeUnavailableContent。「中断」で係の pauseScan）
//    - 押した後の準備：題「写真を判定しています」と回る印だけ（タスク15.4。ボタンを出さない＝2 回目を押させない。文言は足さない）
//    - 仮の表示：本機能の名前と「オフにする」だけ（2026-12-04 の問2 で利用者が決めた。文言は今のキーだけ）。
//      アルバムが消えたときに出す。タスク15.8 で置き換える
//  - 記録を消せなかったときの窓（題と理由の文・操作は OS の標準の「OK」だけ）は、switch の外（この画面の ZStack）に付ける
//    （失敗すると係は storeUnavailable になり、表示が仮の表示へ替わって件数の画面ごと消えるので、件数の画面に付けた窓は出ないため）
//  - 開いたら ViewModel の open を呼ぶ（係の refreshOnOpen は ViewModel が 1 回だけ呼ぶ）
//  - ViewModel は @StateObject の autoclosure で作る。この画面の init は係に触らない
//    （NavigationLink は行き先の画面の init を設定画面の描画のたびに呼ぶので、設定を開いただけで本番の係を作らないため）
//  - 文言は SkyAlbumCopy からだけ読む（画面に日本語を直接書かない）
//

import SwiftUI

/// 空写真の自動アルバムの最初の画面（タスク15.1・タスク15.2・タスク15.3・タスク15.4）
struct SkyAlbumHomeView: View {
    // MARK: - Properties

    /// 画面の状態（本番の係で作る。作るのはこの画面が出たとき）
    @StateObject private var viewModel = SkyAlbumHomeViewModel()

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
        }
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
            // 開いたときの読み（係の refreshOnOpen は ViewModel が 1 回だけ呼ぶ。待たない）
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
            overviewView(SkyAlbumHomeViewModel.readyContent(ending: ending, lowPower: lowPower))
        case let .overview(counts, ending):
            // 確定の結果（タスク15.7）も渡す。結果の文は行の一番先頭に出る
            overviewView(SkyAlbumHomeViewModel.overviewContent(counts, ending: ending, applied: viewModel.lastApplied))
        case .starting:
            startingView
        case let .scanning(progress):
            overviewView(SkyAlbumHomeViewModel.scanningContent(progress))
        case let .storeUnavailable(error):
            overviewView(SkyAlbumHomeViewModel.storeUnavailableContent(error))
        case .provisional:
            provisionalView
        }
    }

    /// 初回の前の画面・件数の画面・スキャン中・記録が読めない画面（タスク15.3・タスク15.4。どれも中身を受け取って並べるだけ）
    /// - Parameter content: ViewModel の readyContent・overviewContent・scanningContent・storeUnavailableContent が決めた中身
    private func overviewView(_ content: SkyAlbumHomeViewModel.ScanContent) -> some View {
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

    /// 仮の表示（本機能の名前と「オフにする」だけ。アルバムが消えたときに出す。タスク15.8 で置き換える）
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
            .buttonStyle(.bordered)
        }
        .padding()
    }
}
