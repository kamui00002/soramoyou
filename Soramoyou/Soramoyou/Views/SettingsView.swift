//
//  SettingsView.swift ☀️
//  Soramoyou
//
//  App Store申請に必要な設定画面
//  プライバシーポリシー、利用規約、アプリ情報を表示
//

import StoreKit
import SwiftUI

/// アプリの設定画面
/// プライバシーポリシー、利用規約、アプリ情報を表示する
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var authViewModel: AuthViewModel
    /// ⭐️ そらともの判定（有効のときだけ「そらとも通知」の行を出す・tasks 14.2・要件 10.14）。アプリの起点で渡している
    @EnvironmentObject var soratomoGate: SoratomoFeatureGate
    @StateObject private var viewModel = SettingsViewModel()
    @State private var showingPrivacyPolicy = false
    @State private var showingTermsOfService = false
    @State private var showingFeedback = false
    @State private var showingWidgetGuide = false
    @State private var showingStitchGuide = false
    @State private var showingLogoutConfirmation = false
    @State private var showingDeleteAccountConfirmation = false
    @State private var reauthEmail = ""
    @State private var reauthPassword = ""

    /// アプリのバージョン情報を取得
    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "バージョン \(version) (\(build))"
    }

    var body: some View {
        screenBody
            // PostHog の $screen_name に入れる画面名 ⭐️（一覧は ScreenTracking.swift の AppScreen）
            .trackScreen(.settings)
    }

    /// 画面の中身（画面名の記録 `.trackScreen` を外側に付けるため body から分けた）
    @ViewBuilder
    private var screenBody: some View {
        NavigationView {
            ZStack {
                // 背景グラデーション
                LinearGradient(
                    colors: DesignTokens.Colors.daySkyGradient,
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: DesignTokens.Spacing.lg) {
                        // アプリ情報セクション
                        appInfoSection

                        // 通知セクション
                        notificationSection

                        // 空写真の自動アルバムの区画（Kiro sky-photo-auto-album タスク15.1・要件3.1。通知の次）
                        SkyAlbumSettingsEntry()

                        // 法的情報セクション
                        legalSection

                        // サポートセクション
                        supportSection

                        // アカウントセクション
                        accountSection

                        // バージョン情報
                        versionSection

                        #if DEBUG
                            // 空写真の自動アルバムの試作の入口（段階0・Debug だけ・Kiro sky-photo-auto-album タスク 2.2）
                            SkyAlbumLabSettingsEntry()
                        #endif
                    }
                    .padding()
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("閉じる") {
                        dismiss()
                    }
                    .foregroundColor(.white)
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .task {
                // 設定を開いたら現在のプッシュ通知プレフを読み込む（未ログインなら何もしない）。
                await viewModel.loadNotificationPreferences()
            }
            .sheet(isPresented: $showingPrivacyPolicy) {
                PrivacyPolicyView()
                    .trackScreen(.settingsPrivacyPolicy)
            }
            .sheet(isPresented: $showingTermsOfService) {
                TermsOfServiceView()
                    .trackScreen(.settingsTerms)
            }
            .sheet(isPresented: $showingFeedback) {
                FeedbackView()
            }
            .sheet(isPresented: $showingWidgetGuide) {
                WidgetGuideView()
            }
            .sheet(isPresented: $showingStitchGuide) {
                SkyStitchHelpView(onClose: { showingStitchGuide = false })
            }
            .alert("ログアウト", isPresented: $showingLogoutConfirmation) {
                Button("キャンセル", role: .cancel) {}
                Button("ログアウト", role: .destructive) {
                    Task {
                        do {
                            try await authViewModel.signOut()
                            await MainActor.run {
                                dismiss()
                            }
                        } catch {
                            // エラー時は何もしない（AuthViewModelでハンドリング）
                        }
                    }
                }
            } message: {
                Text("本当にログアウトしますか？")
            }
            // アカウント削除の確認アラート
            .alert("アカウントを削除", isPresented: $showingDeleteAccountConfirmation) {
                Button("キャンセル", role: .cancel) {}
                Button("削除する", role: .destructive) {
                    Task {
                        await performAccountDeletion()
                    }
                }
            } message: {
                Text(Self.deleteAccountConfirmationMessage(isSoratomoEnabled: soratomoGate.isEnabled))
            }
            // 再認証が必要な場合のアラート
            .alert("パスワードを入力", isPresented: $viewModel.showingReauthentication) {
                TextField("メールアドレス", text: $reauthEmail)
                    .textContentType(.emailAddress)
                    .autocapitalization(.none)
                SecureField("パスワード", text: $reauthPassword)
                    .textContentType(.password)
                Button("キャンセル", role: .cancel) {
                    reauthEmail = ""
                    reauthPassword = ""
                }
                Button("確認して削除") {
                    Task {
                        await performReauthAndDelete()
                    }
                }
            } message: {
                Text("セキュリティのため、アカウント削除にはパスワードの再入力が必要です。")
            }
            // ゴールデンアワー通知: 権限拒否・位置取得失敗時の誘導アラート
            .alert("通知を有効にできません", isPresented: Binding(
                get: { viewModel.goldenHourPermissionMessage != nil },
                set: { if !$0 { viewModel.goldenHourPermissionMessage = nil } }
            )) {
                Button("設定を開く") {
                    viewModel.goldenHourPermissionMessage = nil
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("キャンセル", role: .cancel) {
                    viewModel.goldenHourPermissionMessage = nil
                }
            } message: {
                if let message = viewModel.goldenHourPermissionMessage {
                    Text(message)
                }
            }
            // プッシュ通知: 許可されていない／保存失敗時の案内（設定アプリへ誘導）
            .alert("通知について", isPresented: Binding(
                get: { viewModel.pushNotificationMessage != nil },
                set: { if !$0 { viewModel.pushNotificationMessage = nil } }
            )) {
                Button("設定を開く") {
                    viewModel.pushNotificationMessage = nil
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("閉じる", role: .cancel) {
                    viewModel.pushNotificationMessage = nil
                }
            } message: {
                if let message = viewModel.pushNotificationMessage {
                    Text(message)
                }
            }
            // アカウント削除エラー
            .alert("エラー", isPresented: Binding(
                get: { viewModel.deleteAccountError != nil },
                set: { if !$0 { viewModel.deleteAccountError = nil } }
            )) {
                Button("OK") { viewModel.deleteAccountError = nil }
            } message: {
                if let error = viewModel.deleteAccountError {
                    Text(error)
                }
            }
            // 削除中のオーバーレイ
            .overlay {
                if viewModel.isDeletingAccount {
                    ZStack {
                        Color.black.opacity(0.4)
                            .ignoresSafeArea()
                        VStack(spacing: 16) {
                            ProgressView()
                                .tint(.white)
                            Text("アカウントを削除中...")
                                .font(.system(size: 16, weight: .medium, design: .rounded))
                                .foregroundColor(.white)
                        }
                        .padding(32)
                        .background(
                            RoundedRectangle(cornerRadius: 16)
                                .fill(.ultraThinMaterial)
                        )
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - Account Deletion

    /// アカウント削除の確認の文言
    ///
    /// ⭐️ そらともを使える（登録済みでログイン）ときだけ、そらとものデータも消えることを 1 文足す（release-gate 9.4・要件 3.7）。
    /// 使えないとき（匿名・判定前）は今までの文のまま。
    /// 単体テストで確かめられるよう、画面の状態を読まない静的関数にしてある（soratomo-public-launch 6.3・
    /// `MainTabView.canShowWhatsNewAfterDelay` と同じ形）
    /// - Parameter isSoratomoEnabled: そらともを使えるか（`SoratomoFeatureGate.isEnabled`）
    /// - Returns: 確認のアラートに出す文
    static func deleteAccountConfirmationMessage(isSoratomoEnabled: Bool) -> String {
        let base = "アカウントを削除すると、投稿（写真を含む）・下書き・プロフィール情報（アイコン画像を含む）が削除されます。この操作は取り消せません。"
        guard isSoratomoEnabled else { return base }
        return base + "そらともの投稿（写真を含む）とグループへの参加も削除されます。"
    }

    /// アカウント削除を実行（ViewModelに委譲）
    private func performAccountDeletion() async {
        let success = await viewModel.performAccountDeletion()
        if success {
            dismiss()
        } else if viewModel.showingReauthentication {
            reauthEmail = ""
            reauthPassword = ""
        }
    }

    /// 再認証後にアカウント削除を実行（ViewModelに委譲）
    private func performReauthAndDelete() async {
        let success = await viewModel.performReauthAndDelete(email: reauthEmail, password: reauthPassword)
        reauthEmail = ""
        reauthPassword = ""
        if success {
            dismiss()
        }
    }

    // MARK: - App Info Section ☀️

    /// アプリ情報セクション
    private var appInfoSection: some View {
        VStack(spacing: DesignTokens.Spacing.sm) {
            // アプリアイコンと名前
            VStack(spacing: DesignTokens.Spacing.sm) {
                Image(systemName: "cloud.sun.fill")
                    .font(.system(size: 60))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.white, .white.opacity(0.8)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: DesignTokens.Colors.skyBlue.opacity(0.5), radius: 10)

                Text("そらもよう")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(DesignTokens.Colors.textPrimary)

                Text("空を撮る、空を集める")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundColor(DesignTokens.Colors.textSecondary)
            }
            .padding(.vertical, DesignTokens.Spacing.lg)
        }
    }

    // MARK: - Notification Section ☀️

    /// 通知セクション（ゴールデンアワー通知のトグル）
    private var notificationSection: some View {
        VStack(spacing: 0) {
            sectionHeader(title: "通知", icon: "bell")

            settingsCard {
                HStack(spacing: DesignTokens.Spacing.md) {
                    // アイコン
                    Image(systemName: "sun.haze.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.orange)
                        .frame(width: 28, height: 28)

                    // タイトルと説明
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ゴールデンアワー通知")
                            .font(.system(size: 16, weight: .medium, design: .rounded))
                            .foregroundColor(DesignTokens.Colors.textPrimary)

                        Text("日没前の空が美しい時間帯をお知らせします")
                            .font(.system(size: 12, weight: .regular, design: .rounded))
                            .foregroundColor(DesignTokens.Colors.textSecondary)
                    }

                    Spacer()

                    // トグル（切り替え時に権限要求 → スケジュールを実行）
                    Toggle("ゴールデンアワー通知", isOn: goldenHourToggleBinding)
                        .labelsHidden()
                }
                .padding(.horizontal, DesignTokens.Spacing.md)
                .padding(.vertical, DesignTokens.Spacing.md)

                // プッシュ通知の配信プレフ（ログイン時のみ。端末の通知許可は最初の ON で要求する）
                if authViewModel.currentUser != nil {
                    Divider().padding(.leading, 60)
                    notificationToggleRow(
                        icon: "heart.fill", iconColor: .pink,
                        title: "リアクション通知",
                        // ⭐️ おすすめの空に選ばれた通知も同じプレフに相乗りしている（functions/index.js onPublicProfileUpdated）
                        description: "自分の投稿への いいね・コメント・おすすめ をお知らせします",
                        isOn: pushReactionsBinding
                    )
                    Divider().padding(.leading, 60)
                    notificationToggleRow(
                        icon: "person.2.fill", iconColor: .blue,
                        title: "フォロー中の新着",
                        description: "フォロー中の人が新しい空を投稿したらお知らせします",
                        isOn: pushFollowingBinding
                    )
                    Divider().padding(.leading, 60)
                    notificationToggleRow(
                        icon: "globe", iconColor: .teal,
                        title: "みんなの新着",
                        description: "誰かが新しい空を投稿したらお知らせします",
                        isOn: pushEveryoneBinding
                    )
                    // ⭐️ そらとも通知（判定が有効のときだけ・既存の 3 つと同じ並びの最後に 1 つだけ）。
                    // グループごとの切り替えは無く、説明でもグループごとにオフにできるとは書かない（要件 10.15・10.17・13.7）。
                    if soratomoGate.isEnabled {
                        Divider().padding(.leading, 60)
                        notificationToggleRow(
                            icon: "person.3.fill", iconColor: .indigo,
                            title: "そらとも通知",
                            // 説明は利用者が承認済み（soratomo-reactions 10・2026-10-22）。変えるときは承認を取り直す
                            description: "そらともで友達が空を投稿したときと、あなたの空にリアクションが付いたときにお知らせします",
                            isOn: pushSoratomoBinding
                        )
                    }
                }
            }
        }
    }

    /// 通知トグル1行（アイコン＋見出し＋説明＋トグル）。プッシュ通知プレフ用。
    private func notificationToggleRow(
        icon: String, iconColor: Color,
        title: String, description: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(iconColor)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundColor(DesignTokens.Colors.textPrimary)
                Text(description)
                    .font(.system(size: 12, weight: .regular, design: .rounded))
                    .foregroundColor(DesignTokens.Colors.textSecondary)
            }

            Spacer()

            Toggle(title, isOn: isOn)
                .labelsHidden()
        }
        .padding(.horizontal, DesignTokens.Spacing.md)
        .padding(.vertical, DesignTokens.Spacing.md)
    }

    // プッシュ通知トグルの Binding（ON 時に許可要求を伴うため、保存・許可は ViewModel が担う）。
    private var pushReactionsBinding: Binding<Bool> {
        Binding(
            get: { viewModel.notifyReactions },
            set: { newValue in Task { await viewModel.setNotificationPreference(.reactions, enabled: newValue) } }
        )
    }

    private var pushFollowingBinding: Binding<Bool> {
        Binding(
            get: { viewModel.notifyNewPostsFromFollowing },
            set: { newValue in Task { await viewModel.setNotificationPreference(.newPostsFromFollowing, enabled: newValue) } }
        )
    }

    private var pushEveryoneBinding: Binding<Bool> {
        Binding(
            get: { viewModel.notifyNewPostsFromEveryone },
            set: { newValue in Task { await viewModel.setNotificationPreference(.newPostsFromEveryone, enabled: newValue) } }
        )
    }

    /// ⭐️ そらとも通知トグルの Binding（保存先は ViewModel がそらとものプロフィールの窓口へ分ける）。
    private var pushSoratomoBinding: Binding<Bool> {
        Binding(
            get: { viewModel.notifySoratomo },
            set: { newValue in Task { await viewModel.setNotificationPreference(.soratomo, enabled: newValue) } }
        )
    }

    /// ゴールデンアワー通知トグルの Binding。
    /// ON 時は権限要求を伴うため、結果が確定するまで実際の状態は ViewModel が管理する。
    private var goldenHourToggleBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isGoldenHourNotificationEnabled },
            set: { newValue in
                Task {
                    await viewModel.setGoldenHourNotification(enabled: newValue)
                }
            }
        )
    }

    // MARK: - Legal Section ☀️

    /// 法的情報セクション
    private var legalSection: some View {
        VStack(spacing: 0) {
            sectionHeader(title: "法的情報", icon: "doc.text")

            settingsCard {
                // プライバシーポリシー
                SettingsRow(
                    title: "プライバシーポリシー",
                    icon: "hand.raised.fill",
                    iconColor: .blue
                ) {
                    showingPrivacyPolicy = true
                }

                Divider()
                    .padding(.leading, 44)

                // 利用規約
                SettingsRow(
                    title: "利用規約",
                    icon: "doc.plaintext.fill",
                    iconColor: .green
                ) {
                    showingTermsOfService = true
                }
            }
        }
    }

    // MARK: - Support Section ☀️

    /// サポートセクション
    private var supportSection: some View {
        VStack(spacing: 0) {
            sectionHeader(title: "サポート", icon: "questionmark.circle")

            settingsCard {
                // ウィジェットの追加方法（ログイン不要・誰でも見られる）
                SettingsRow(
                    title: "ウィジェットの追加方法",
                    icon: "square.grid.2x2.fill",
                    iconColor: .blue
                ) {
                    showingWidgetGuide = true
                }

                Divider()
                    .padding(.leading, 44)

                // 広角撮影のコツ（合成画面に入る前でも読める・ログイン不要）
                SettingsRow(
                    title: "広角撮影のコツ",
                    icon: "pano",
                    iconColor: .orange
                ) {
                    showingStitchGuide = true
                }

                Divider()
                    .padding(.leading, 44)

                // ご意見・ご要望（アプリ内フィードバック → Firestore。ログイン時のみ）
                if authViewModel.currentUser != nil {
                    SettingsRow(
                        title: "ご意見・ご要望",
                        icon: "bubble.left.and.text.bubble.right.fill",
                        iconColor: .purple
                    ) {
                        showingFeedback = true
                    }

                    Divider()
                        .padding(.leading, 44)
                }

                // お問い合わせ
                SettingsRow(
                    title: "お問い合わせ",
                    icon: "envelope.fill",
                    iconColor: .orange
                ) {
                    openMailApp()
                }

                Divider()
                    .padding(.leading, 44)

                // レビューをお願いする
                SettingsRow(
                    title: "アプリを評価する",
                    icon: "star.fill",
                    iconColor: .yellow
                ) {
                    requestReview()
                }
            }
        }
    }

    // MARK: - Account Section ☀️

    /// アカウントセクション
    private var accountSection: some View {
        VStack(spacing: 0) {
            sectionHeader(title: "アカウント", icon: "person.circle")

            settingsCard {
                // ログアウト
                SettingsRow(
                    title: "ログアウト",
                    icon: "rectangle.portrait.and.arrow.right",
                    iconColor: .red,
                    showChevron: false
                ) {
                    showingLogoutConfirmation = true
                }

                Divider()
                    .padding(.leading, 44)

                // アカウント削除
                SettingsRow(
                    title: "アカウントを削除",
                    icon: "trash.fill",
                    iconColor: .red,
                    showChevron: false
                ) {
                    showingDeleteAccountConfirmation = true
                }
            }
        }
    }

    // MARK: - Version Section ☀️

    /// バージョン情報セクション
    private var versionSection: some View {
        Text(appVersion)
            .font(.system(size: 12, weight: .regular, design: .rounded))
            .foregroundColor(DesignTokens.Colors.textTertiary)
            .padding(.top, DesignTokens.Spacing.lg)
    }

    // MARK: - Helper Views ☀️

    /// セクションヘッダー
    private func sectionHeader(title: String, icon: String) -> some View {
        HStack {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundColor(DesignTokens.Colors.textSecondary)

            Text(title)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundColor(DesignTokens.Colors.textSecondary)

            Spacer()
        }
        .padding(.horizontal, DesignTokens.Spacing.sm)
        .padding(.bottom, DesignTokens.Spacing.xs)
    }

    /// 設定カード
    private func settingsCard(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DesignTokens.Radius.lg)
                    .fill(.ultraThinMaterial)

                RoundedRectangle(cornerRadius: DesignTokens.Radius.lg)
                    .stroke(DesignTokens.Colors.glassBorderSecondary, lineWidth: 1)
            }
        )
    }

    // MARK: - Actions ☀️

    /// メールアプリを開く
    private func openMailApp() {
        let email = SupportContact.email
        let subject = "そらもようアプリへのお問い合わせ"
        let body = """

        ---
        アプリ情報
        \(appVersion)
        iOS \(UIDevice.current.systemVersion)
        \(UIDevice.current.model)
        """

        let encodedSubject = subject.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let encodedBody = body.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""

        if let url = URL(string: "mailto:\(email)?subject=\(encodedSubject)&body=\(encodedBody)") {
            UIApplication.shared.open(url)
        }
    }

    /// App Storeレビューをリクエスト
    private func requestReview() {
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
            SKStoreReviewController.requestReview(in: scene)
        }
    }
}

// MARK: - Settings Row ☀️

/// 設定項目の行
struct SettingsRow: View {
    let title: String
    let icon: String
    var iconColor: Color = .blue
    var showChevron: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: {
            let impact = UIImpactFeedbackGenerator(style: .light)
            impact.impactOccurred()
            action()
        }) {
            HStack(spacing: DesignTokens.Spacing.md) {
                // アイコン
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(iconColor)
                    .frame(width: 28, height: 28)

                // タイトル
                Text(title)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundColor(DesignTokens.Colors.textPrimary)

                Spacer()

                // 矢印
                if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(DesignTokens.Colors.textTertiary)
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.md)
            .padding(.vertical, DesignTokens.Spacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Privacy Policy View ☀️

/// プライバシーポリシー表示画面
struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            ZStack {
                LinearGradient(
                    colors: DesignTokens.Colors.daySkyGradient,
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                        Text(privacyPolicyText)
                            .font(.system(size: 14, design: .rounded))
                            .foregroundColor(DesignTokens.Colors.textPrimary)
                            .padding()
                            .background(
                                RoundedRectangle(cornerRadius: DesignTokens.Radius.lg)
                                    .fill(.ultraThinMaterial)
                            )
                    }
                    .padding()
                }
            }
            .navigationTitle("プライバシーポリシー")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("閉じる") {
                        dismiss()
                    }
                    .foregroundColor(.white)
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        }
        .navigationViewStyle(.stack)
    }

    /// プライバシーポリシーの本文
    private var privacyPolicyText: String {
        """
        プライバシーポリシー

        最終更新日: 2026年12月28日

        「そらもよう」（以下、「本アプリ」）は、ユーザーのプライバシーを尊重し、個人情報の保護に努めています。本プライバシーポリシーは、本アプリが収集する情報とその利用方法について説明します。本ポリシーは iOS 版（App Store）と Android 版（Google Play）の両方に適用されます。両者で異なる点は、その都度記載します。

        ■ 収集する情報

        1. アカウント情報
        - メールアドレス
        - 表示名
        - プロフィール画像

        2. 投稿コンテンツ
        - 写真
        - キャプション
        - ハッシュタグ
        - 気分と、額縁の種類・文字の色と形（投稿で気分を選んだ場合）
        - 額縁に入れるひとこと（任意。写真にも入るため、写真を見られる人に表示されます）

        3. 位置情報
        - 投稿に位置情報を付ける場合、撮影地の緯度・経度（正確な位置情報）を保存します
        - アプリ上での表示は市区町村・ランドマーク名などに丸めて行います
        - 位置情報の使用はユーザーの許可が必要で、付けるかどうかは投稿ごとに選べます
        - Android 版には投稿に位置情報を付ける機能がなく、アプリが端末の位置情報を取得することはありません。ただし、広告と分析のサービス（Google AdMob・Google Analytics for Firebase・PostHog）は、通信の IP アドレスからおおよその地域を推定します

        4. 写真のメタデータ
        - 撮影日時（EXIF 情報。EXIF 情報の無い写真では、写真ライブラリに保存された作成日時）と、HDR・Live Photo・パノラマ・編集の有無（iOS 版で、写真へのアクセスを許可している場合）
        - カメラ情報
        - Android 版は撮影日時だけを使い、写真に含まれる撮影位置・カメラ情報などの EXIF 情報は、送信する前に画像から取り除きます

        5. 利用状況データ
        - アプリの使用状況
        - デバイス情報

        6. 広告関連データ
        - 広告識別子（iOS 版：IDFA。ユーザーの許可がある場合のみ／Android 版：広告 ID。端末の設定から削除・再設定できます）
        - 広告の表示・クリック情報

        7. 購入情報（iOS 版のみ）
        - App内課金（「空を動かす」の回数パック）の取引ID・商品ID・購入日時
        - 残りの利用回数
        ※ クレジットカード番号などの決済情報は、Apple が処理するため本アプリでは
        　 一切受け取らず、保存もしません

        8. そらとも（iOS 版のみ。招待コードで参加する非公開のグループ）
        - グループに投稿した空の写真・キャプション（100文字まで）・写真の幅と高さ
        - ほかのメンバーの投稿に付けたリアクション（決まった7種類の絵文字から選んだ1つ）と、付けた日時
        - 表示名（プロフィールの表示名を、グループのメンバー一覧と投稿者名に使います）
        - 参加しているグループ、グループ内の役割（オーナー・メンバー）、参加日時
        - そらともの利用ガイドラインに同意した版と日時
        - 通報の記録（通報した人と投稿した人の内部 ID、通報の理由、受け付けた時刻、開発者が確かめた日時と結果）
        ※ そらともの投稿と写真は、同じグループのメンバーにだけ表示されます。表示名は、プロフィールの表示名と同じです
        ※ リアクションは、付けた人の表示名・プロフィール画像と選んだ絵文字が、同じグループのメンバーに表示されます。新しくリアクションが付いたときは、投稿した人へ通知します（通知には、グループ名・付けた人の表示名・絵文字が入り、キャプションは入りません。設定の「そらとも通知」をオフにすると届きません）

        9. 通報の記録
        - 投稿を通報したときの記録（通報した人と投稿した人の内部 ID、通報された投稿の内部 ID、通報の理由、受け付けた時刻、開発者が確かめた日時と結果）

        10. ご意見・ご要望（アプリの「フィードバック」）
        - 種別・本文・アプリのバージョン・端末の情報
        - 返信用のメールアドレス（任意。iOS 版で入力した場合のみ）

        11. 空の写真を写真アプリのアルバムへ（iOS 版のみ）
        - 写真が空かどうかの判定は、お使いの端末の中だけで行い、写真は送信しません
        - 判定の結果は端末の中に記録し、アプリの画面から消せます
        - 利用状況の分析と不具合の調査のため、判定した枚数・結果ごとの枚数・アルバムに入れた枚数と外した枚数・処理にかかった時間・判定の始め方と終わり方（アプリを離れている間に進んだかを含む）・機能のオンとオフ・写真へのアクセスの許可の状態・エラーの種類を送信します。写真を特定する情報は送信しません

        ■ 情報の利用目的

        収集した情報は以下の目的で利用します：
        - アカウントの作成と管理
        - 投稿の保存と表示
        - アプリの機能改善と利用状況の分析
        - ユーザーサポートの提供
        - ご意見・ご要望への返信（返信用のメールアドレスへ。空欄のときは、アカウントのメールアドレスへ返信することがあります）
        - 広告の表示（Google AdMob）
        - アプリのクラッシュ分析と品質向上（Firebase Crashlytics）
        - 通報された投稿の確認と、不適切な投稿への対応
        - そらともでのグループ内の投稿の表示と、不適切な投稿への対応（通報の確認・利用の停止）
        - そらともでのリアクションの表示と、リアクションが付いたことの投稿した人への通知
        - App内課金で購入された利用回数の付与と管理

        ■ 第三者サービスへのデータ提供

        本アプリは以下のサービスを利用しています：

        1. Firebase（Google LLC）
        - 認証、データベース、ストレージ、クラッシュレポートに使用
        - プライバシーポリシー: https://firebase.google.com/support/privacy

        2. Google AdMob（Google LLC）
        - 広告配信に使用
        - プライバシーポリシー: https://policies.google.com/privacy

        3. fal.ai（fal, Inc.／米国）※iOS 版のみ
        - 「空を動かす」（空の写真から動画を生成するベータ機能）をご利用の場合に限り、選択された写真を動画生成のため fal.ai（米国）のサーバーへ送信します
        - この機能をご利用にならない限り、写真が fal.ai へ送信されることはありません
        - プライバシーポリシー: https://fal.ai/legal/privacy-policy

        4. Apple（Apple Inc.）※iOS 版のみ
        - App内課金の決済処理に使用します
        - 決済情報（クレジットカード番号など）は Apple が直接処理し、本アプリは受け取りません
        - 本アプリは Apple から受け取った取引の署名を検証し、取引ID・商品IDのみを保存します
        - プライバシーポリシー: https://www.apple.com/legal/privacy/

        5. PostHog（PostHog, Inc.／米国）
        - アプリの利用状況の分析に使用します
        - 送信するのは、アカウントの内部 ID と、アプリの操作の記録です。メールアドレスや投稿の写真は送信しません
        - プライバシーポリシー: https://posthog.com/privacy

        6. Discord（Discord Inc.／米国）
        - アプリの「フィードバック」から送られた内容を開発者が確かめるため、種別・本文・アプリのバージョン・端末の情報・アカウントの内部 ID を、開発者の通知用の Discord へ送ります。返信用のメールアドレスは送らず、入力があったかどうかだけを送ります
        - 投稿が通報されたとき、開発者が確かめるため、通報の理由と通報された投稿の内部 ID を、開発者の通知用の Discord へ送ります。キャプション・表示名・写真・通報した人の情報は送りません
        - そらとも（iOS 版のみ）で投稿が通報されたとき、開発者が確かめるため、通報・投稿・グループ・投稿者・通報者の内部 ID と、通報の理由・受け付けた時刻を、開発者の通知用の Discord へ送ります。キャプション・グループ名・表示名・招待コード・写真は送りません
        - プライバシーポリシー: https://discord.com/privacy

        7. Gmail（Google LLC）
        - アプリの「フィードバック」から送られた内容に開発者が返信するため、種別・本文・アプリのバージョン・端末の情報・アカウントの内部 ID と、返信先のメールアドレス（返信用のメールアドレス。空欄のときはアカウントのメールアドレスと、その確認の有無・最後にアプリを使った日時）を、開発者の Gmail のメールボックスへ送ります
        - 返信は、開発者が内容を確かめてから、Gmail から送ります
        - プライバシーポリシー: https://policies.google.com/privacy

        上記以外の第三者に対して、ユーザーの個人情報を提供することはありません。

        ■ データの保護

        ユーザーのデータは、Firebase のセキュリティ機能により保護されています。
        - 通信の暗号化（SSL/TLS）
        - データベースのアクセス制御
        - Firestoreセキュリティルールの適用

        ■ データの保存期間

        - アカウント情報・投稿データ：アカウントの削除まで保存。Android 版、または iOS 版 1.18.4 以降のアプリで削除した場合は、投稿の写真とアイコン画像も削除します。iOS 版 1.18.3 以前のアプリで削除した場合、投稿の写真とアイコン画像はサーバーに残ります。
        - そらとも（iOS 版のみ）の投稿（写真を含む）・ほかのメンバーの投稿に付けたリアクション・グループへの参加・ガイドラインへの同意の記録：アカウントの削除で削除します（iOS 版のアプリで削除した場合も、そらともの写真は削除します）。「グループを抜ける」を選んだ場合は、そのグループでの自分の投稿（写真を含む）・自分が付けたリアクション・参加の記録を削除します。投稿が削除されたときは、その投稿に付いていたリアクションも削除します
        - 削除した写真など（差し替えで置き換わった古い写真を含む）：誤った削除に備えて、削除から7日間はサーバーに残ります。この間、アプリやほかのユーザーからは見えず、開発者だけが元に戻せます。その後に完全に削除されます
        - 通報の記録（そらともの通報を含む）：不正利用を防ぐため、通報した人や投稿した人がアカウントを削除した後も、通報を受け付けた日から3年間保持し、その後に削除します
        - 通報などの対応のために非公開にした投稿（写真を含む）と、元に戻すための控え：対応が終わるまで保存し、終わったら元に戻すか削除します。写真と控えは、その間、開発者だけが見られる場所に置きます。対応の間にアカウントが削除された場合も、対応が終わったときに削除します。専門の窓口に相談している場合は、窓口の案内に従う時期まで保存します
        - 利用状況データ：収集から最大26ヶ月間保存
        - クラッシュレポート：収集から90日間保存

        ■ ユーザーの権利

        ユーザーは以下の権利を有します：
        - アカウント情報の閲覧・編集
        - 投稿の編集・削除
        - そらとも（iOS 版のみ）の自分の投稿の削除、自分が付けたリアクションを外すこと、グループから抜けること
        - 位置情報の使用許可の取り消し（端末の設定から変更可能）
        - 広告トラッキングの拒否（端末の設定から変更可能）
        - アカウントとデータの削除（アプリの設定から、またはアカウント削除のページ https://soramoyou-ios.web.app/delete-account/ から申し込み）

        ■ 児童のプライバシー

        本アプリは、13歳未満のお子様を対象としていません。

        ■ お問い合わせ

        プライバシーに関するお問い合わせは、以下のメールアドレスまでご連絡ください。
        メール: \(SupportContact.email)

        ■ ポリシーの変更

        本ポリシーは予告なく変更されることがあります。重要な変更がある場合は、アプリ内で通知します。
        """
    }
}

// MARK: - Terms of Service View ☀️

/// 利用規約表示画面
struct TermsOfServiceView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            ZStack {
                LinearGradient(
                    colors: DesignTokens.Colors.daySkyGradient,
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                        Text(termsOfServiceText)
                            .font(.system(size: 14, design: .rounded))
                            .foregroundColor(DesignTokens.Colors.textPrimary)
                            .padding()
                            .background(
                                RoundedRectangle(cornerRadius: DesignTokens.Radius.lg)
                                    .fill(.ultraThinMaterial)
                            )
                    }
                    .padding()
                }
            }
            .navigationTitle("利用規約")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("閉じる") {
                        dismiss()
                    }
                    .foregroundColor(.white)
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        }
        .navigationViewStyle(.stack)
    }

    /// 利用規約の本文
    private var termsOfServiceText: String {
        """
        利用規約

        最終更新日: 2026年2月10日

        本利用規約（以下、「本規約」）は、「そらもよう」（以下、「本アプリ」）の利用条件を定めるものです。ユーザーの皆様には、本規約に同意いただいた上で、本アプリをご利用いただきます。

        ■ 第1条（適用）

        本規約は、ユーザーと本アプリの運営者との間の本アプリの利用に関わる一切の関係に適用されます。

        ■ 第2条（利用登録）

        1. 登録希望者が本規約に同意の上、所定の方法により利用登録を申請し、運営者がこれを承認することによって、利用登録が完了するものとします。

        2. 運営者は、以下の場合には利用登録の申請を承認しないことがあります：
        - 虚偽の事項を届け出た場合
        - 本規約に違反したことがある者からの申請である場合
        - その他、運営者が利用登録を相当でないと判断した場合

        ■ 第3条（禁止事項）

        ユーザーは、本アプリの利用にあたり、以下の行為をしてはなりません：

        1. 法令または公序良俗に違反する行為
        2. 犯罪行為に関連する行為
        3. 運営者、他のユーザー、または第三者の知的財産権を侵害する行為
        4. 他のユーザーに対する誹謗中傷、嫌がらせ行為
        5. わいせつな表現を含むコンテンツの投稿
        6. 虚偽の情報を投稿する行為
        7. 本アプリの運営を妨害する行為
        8. 不正アクセス、または不正アクセスを試みる行為
        9. 他のユーザーに成りすます行為
        10. 反社会的勢力等への利益供与
        11. その他、運営者が不適切と判断する行為

        ■ 第4条（コンテンツの権利）

        1. ユーザーが投稿したコンテンツの著作権は、ユーザーに帰属します。

        2. ユーザーは、投稿したコンテンツについて、運営者に対し、本アプリの運営に必要な範囲で利用することを許諾するものとします。

        3. 運営者は、本規約に違反するコンテンツを削除する権利を有します。

        ■ 第5条（利用停止等）

        運営者は、ユーザーが本規約に違反した場合、または以下の事由に該当する場合、事前の通知なく、当該ユーザーに対して本アプリの利用を制限、または登録を抹消することができるものとします：

        1. 本規約のいずれかの条項に違反した場合
        2. 登録事項に虚偽の事実があることが判明した場合
        3. その他、運営者が本アプリの利用を適当でないと判断した場合

        ■ 第6条（免責事項）

        1. 運営者は、本アプリに事実上または法律上の瑕疵がないことを明示的にも黙示的にも保証しません。

        2. 運営者は、本アプリに起因してユーザーに生じたあらゆる損害について、一切の責任を負いません。

        3. 運営者は、ユーザー間の紛争について、一切関与しません。

        ■ 第7条（サービス内容の変更等）

        運営者は、ユーザーに通知することなく、本アプリの内容を変更、または提供を中止することができるものとします。

        ■ 第8条（利用規約の変更）

        運営者は、必要と判断した場合には、ユーザーに通知することなく本規約を変更することができるものとします。変更後の利用規約は、本アプリ内に掲示した時点から効力を生じるものとします。

        ■ 第9条（準拠法・管轄裁判所）

        本規約の解釈にあたっては、日本法を準拠法とします。本アプリに関して紛争が生じた場合には、東京地方裁判所を第一審の専属的合意管轄裁判所とします。

        以上
        """
    }
}

// MARK: - Preview ☀️

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
            .environmentObject(AuthViewModel())
            .environmentObject(SoratomoFeatureGate())
    }
}
