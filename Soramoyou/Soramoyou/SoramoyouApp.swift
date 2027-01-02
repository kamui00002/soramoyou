//
//  SoramoyouApp.swift
//  Soramoyou
//
//  Created on 2025-12-06.
//

import FirebaseCore
import FirebaseCrashlytics
import SwiftUI
import UserNotifications

@main
struct SoramoyouApp: App {
    // APNs デバイストークンを受け取り FCM に橋渡しする最小 AppDelegate を SwiftUI ライフサイクルに接続する。
    // これが無いと APNs トークンが FirebaseMessaging に渡らず、FCM トークンが発行されない（＝通知が届かない）。
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var authViewModel = AuthViewModel()
    @StateObject private var likeManager = LikeManager()
    /// お気に入り（🔖）状態の共有 Manager ⭐️ いいねと同じく全画面で共有する
    @StateObject private var favoriteManager = FavoriteManager()
    /// そらとも（友達グループで空を共有）の入口を出すかの判定 ⭐️ ゲスト中の画面も同じものを読む。
    /// 評価（ログイン状態の確定時）とサインアウト時の reset() の呼び出しは ContentView 側（tasks 14.1）
    @StateObject private var soratomoGate = SoratomoFeatureGate()
    /// シーンの状態（フォアグラウンド復帰でゴールデンアワー通知を洗い替えするために監視）
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Firebase初期化
        // ⭐️ テストのときだけ、接続先を Emulator（手元の偽物の Firebase）へ切り替える（FirebaseEmulatorSwitch.swift）。
        //    出荷版（Release）と普段の Debug 実行は、今までどおり plist の接続先（本番）につなぐ。
        //    どちらの道でも Firebase を始めるのは 1 回だけ（2 回呼ぶと落ちる）。
        #if DEBUG
            let testSignals = FirebaseEmulatorSwitch.testSignals(
                environment: ProcessInfo.processInfo.environment,
                xctestLoaded: NSClassFromString("XCTestCase") != nil
            )
            if testSignals.isEmpty {
                FirebaseApp.configure()
            } else {
                FirebaseEmulatorSwitch.configureForTesting(signals: testSignals)
            }
        #else
            FirebaseApp.configure()
        #endif

        // プッシュ通知(FCM)の登録トークン受け取りを有効化（configure() の直後に張る）。
        // ここでは許可ダイアログは出さない（許可済みユーザーの登録は scenePhase で行う）。
        PushNotificationManager.shared.configure()

        // Crashlyticsの設定
        setupCrashlytics()

        // PostHog（行動分析）の初期化。
        // Crashlytics は「アプリが落ちたとき」しか拾えないため、
        // 落ちないまま失敗している不具合を拾う受け皿としてここで有効化する。
        LoggingService.shared.configurePostHog()

        // ゴールデンアワー通知のデリゲート設定
        // （通知タップからのコールドローンチに応答するため、起動完了前に設定する必要がある）
        UNUserNotificationCenter.current().delegate = GoldenHourNotificationManager.shared

        // 注意: AdMob/ATT初期化はContentViewのonAppearで実行
        // init()ではビューが表示されていないため、ATTダイアログが表示されない

        #if DEBUG
            // シミュレータ確認用：launchArg SEED_WIDGET でサンプルの空をウィジェットキャッシュへ投入する。
            if ProcessInfo.processInfo.arguments.contains("SEED_WIDGET") {
                WidgetCacheManager.shared.debugSeed()
            }
            // 一バケット偏り（evening 5枚）を再現し、アルバムと今の空が別写真を選ぶか検証ログを出す。
            if ProcessInfo.processInfo.arguments.contains("SEED_WIDGET_ONE_BUCKET") {
                WidgetCacheManager.shared.debugSeedOneBucket()
            }
        #endif
    }

    /// Crashlyticsの設定
    private func setupCrashlytics() {
        // CrashlyticsはFirebaseApp.configure()で自動的に有効化される。
        // ⭐️ 収集の有効／無効は Info.plist の FirebaseCrashlyticsCollectionEnabled（ビルド設定
        //    CRASHLYTICS_COLLECTION_ENABLED）で決める。Debug = NO / Release = YES。
        //    コードの setCrashlyticsCollectionEnabled() は端末に値が残って Info.plist より優先されるため、
        //    Debug で止めると、同じ端末に後から入れた TestFlight 版まで止まってしまう。だから使わない。
        #if DEBUG
            // Debug は dSYM を作らない（DEBUG_INFORMATION_FORMAT = dwarf）ので、このビルドのクラッシュは
            // Crashlytics に届いても関数名に直せない（「見つからない dSYM（必須）」として残り続ける）。
            // 収集を止めている間、レポートは端末に溜まって「送るか捨てるか」の指示を待つ。
            // 放っておくと、同じ端末で収集が有効なビルド（Release）を起動したときに溜まった分がまとめて送られる。
            // そうならないよう、Debug では起動のたびに溜まった分を捨てる。
            // ⚠️ 捨てられるのは「この起動より前」の分だけ。最後の Debug 起動中に溜まった分（クラッシュに限らず
            //    LoggingService.recordError の非致命エラーも）は、次に同じ端末で Release を起動すると送られうる。
            //    逆に、同じ端末に残っていた TestFlight 版の未送信分も、Debug を起動するとここで捨てられる
            //    （同じ bundle ID なので保存場所が共通）。どちらも開発者の端末だけの話なので許容している。
            Crashlytics.crashlytics().deleteUnsentReports()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
            #if DEBUG
                // ⭐️ 起動の引数（-SkyGazePreview・-SkyGazePhotoSample・-SkyGazeScreen・-SkyGazeSoundSample）のときだけ、ContentView の代わりに「空を仰ぐ」の見本・通しの画面を出す（sky-gaze 4.1・5.2・5.4・7.3）
                .modifier(SkyGazePreviewSwitch())
            #endif
                .environmentObject(authViewModel)
                .environmentObject(likeManager)
                .environmentObject(favoriteManager)
                .environmentObject(soratomoGate)
                // 端末の文字サイズ・太字の設定を PostHog に記録する（編集画面の「次へ」が押せない不具合の確認用）
                .modifier(TextSizeAnalyticsModifier())
            #if DEBUG
                // ⭐️ 接続先の目印（見えない）。UI テストが「Emulator に切り替わったか」を読む（FirebaseEmulatorSwitch.swift）
                .overlay(alignment: .topLeading) { FirebaseConnectionMarker() }
            #endif
        }
        .onChange(of: scenePhase) { newPhase in
            // フォアグラウンド復帰のたびに、有効ならゴールデンアワー通知の14日窓を洗い替えする
            if newPhase == .active {
                // アプリを開いた日数を数える（同じ日なら増えない・Sprint 1 計測の open_day_count）⭐️
                // 後で全画面広告を出すかの判定にも使う。バックグラウンド起動（通知の受信など）は数えない
                AppOpenDayCounter.shared.recordOpen()
                // インストール済みウィジェットの数・サイズを起動後1回だけ計測（普及度 KPI）
                WidgetCacheManager.shared.logActiveWidgetsOncePerLaunch()
                // すでに通知を許可しているユーザーは、無言で APNs 登録（＝FCMトークン発行）する。
                // 未許可ユーザーにはここではプロンプトを出さない（プッシュ系トグルON など明示操作で要求）。
                PushNotificationManager.shared.registerForPushIfAuthorized()
                Task {
                    await GoldenHourNotificationManager.shared.rescheduleIfEnabled()
                }
                // ⭐️ 空写真の自動アルバム：写真の許可を確かめ直し、本機能の表示を今の状態に合わせる（タスク16.2・要件4.11）。
                //    すぐ戻り、確かめ直しは係の列に並べて裏で済ませる（起動の画面を待たせない・要件10.16）。
                //    許可は読むだけで求めない（要件4.4）。本機能を使ったことの無い端末では、記録の置き場を開かず、何も作らず、何も送らない。
                SkyAlbumCoordinator.shared.handleBecameActive()
                // ⭐️ 空写真の自動アルバム：起動したときと、裏から戻ったときだけ、3 秒待ってから差分スキャンを始める（タスク20.1）。
                //    ここは前に出るたびに呼ぶ。コントロールセンターから戻っただけなら、引き金が何もしない。
                SkyAlbumDiffTrigger.shared.handleBecameActive()
            }
        }
    }
}

// MARK: - 文字サイズの計測 ⭐️

/// 端末の文字サイズ・太字の設定を PostHog の super property として記録する（`LoggingService.registerTextSizeProperties`）。
///
/// 2026-10-22 のお問い合わせ「編集を完了させるボタンがなく投稿できない」の見立て
/// （文字サイズが大きい端末で、右上の「次へ」が iOS 26 の「•••」メニューに折りたたまれる）を確かめるために足した。
/// 起動時に 1 回送り、アプリを開いたまま「設定」で文字サイズや太字を変えたときにも送り直す。
private struct TextSizeAnalyticsModifier: ViewModifier {
    // MARK: - Properties

    /// 端末の文字サイズ（「設定 > 画面表示と明るさ > テキストサイズ」と「さらに大きな文字」）
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// 「文字を太くする」の設定（オンのとき `.bold`）
    @Environment(\.legibilityWeight) private var legibilityWeight

    // MARK: - Body

    func body(content: Content) -> some View {
        content
            .onAppear {
                register(size: dynamicTypeSize, weight: legibilityWeight)
            }
            // 変わった後の値を引数で受け取って送る（クロージャの中で環境値を読み直さない）
            .onChange(of: dynamicTypeSize) { newSize in
                register(size: newSize, weight: legibilityWeight)
            }
            .onChange(of: legibilityWeight) { newWeight in
                register(size: dynamicTypeSize, weight: newWeight)
            }
    }

    // MARK: - Private Methods

    /// 今の設定を PostHog に登録する
    private func register(size: DynamicTypeSize, weight: LegibilityWeight?) {
        LoggingService.shared.registerTextSizeProperties(
            textSize: Self.name(of: size),
            isAccessibilitySize: size.isAccessibilitySize,
            isBoldText: weight == .bold
        )
    }

    /// PostHog の画面で読みやすい名前にする（標準は `large`）
    private static func name(of size: DynamicTypeSize) -> String {
        switch size {
        case .xSmall: return "xSmall"
        case .small: return "small"
        case .medium: return "medium"
        case .large: return "large"
        case .xLarge: return "xLarge"
        case .xxLarge: return "xxLarge"
        case .xxxLarge: return "xxxLarge"
        case .accessibility1: return "accessibility1"
        case .accessibility2: return "accessibility2"
        case .accessibility3: return "accessibility3"
        case .accessibility4: return "accessibility4"
        case .accessibility5: return "accessibility5"
        @unknown default: return "unknown"
        }
    }
}

#if DEBUG

    // MARK: - 「空を仰ぐ」の見本への切り替え ⭐️（DEBUG だけ）

    /// 起動の引数（`-SkyGazePreview` など 6 つ）があるときだけ、中身（ContentView）を「空を仰ぐ」の見本・通しの画面に差し替える
    ///
    /// sky-gaze の 4.1（めくりの形を見本の色の画面で決める）の `-SkyGazePreview`、5.2 の写真の見本 `-SkyGazePhotoSample`、
    /// 5.4 の本物の画面の通し `-SkyGazeScreen`、7.3 の曲の見本 `-SkyGazeSoundSample`、
    /// 10.2 のテスト広告の試し `-SkyGazeAdTrial`、10.6 の広告カードの見本 `-SkyGazeAdSample` の 6 つ。`-SkyGazePreview` は色の見本と既存の UI テストが使っているので、
    /// 本物の画面へは差し替えず、通しには別の引数を足した。
    /// 6 つとも、見本の画面と一緒に残す（利用者の決定 2026-12-27・8.7）。消すと、UI テストが起動先を失うため。
    /// ContentView だけを差し替えるので、外側の environmentObject・文字サイズの計測・接続先の目印はそのまま効く。
    /// 引数が無ければ中身をそのまま返すので、ふだんの Debug 実行の動きは変わらない。
    private struct SkyGazePreviewSwitch: ViewModifier {
        /// 見本を出す起動の引数
        private static let argument = "-SkyGazePreview"
        /// 写真と余白の見本を出す起動の引数（sky-gaze 5.2。描いた絵で 1 枚の中身を試す）
        private static let photoSampleArgument = "-SkyGazePhotoSample"
        /// 本物の画面の通しを出す起動の引数（sky-gaze 5.4。Emulator に置いた投稿で `SkyGazeView` を動かす）
        private static let screenArgument = "-SkyGazeScreen"
        /// 曲の見本を出す起動の引数（sky-gaze 7.3。通信しない投稿と曲で、本物の `SkyGazeView` を動かす）
        private static let soundSampleArgument = "-SkyGazeSoundSample"
        /// テスト広告 1 枚の試しを出す起動の引数（sky-gaze 10.2。Google のテスト広告を読むので通信する）
        private static let adTrialArgument = "-SkyGazeAdTrial"
        /// 広告カードの見本を出す起動の引数（sky-gaze 10.6。通信しない偽の広告で、本物の `SkyGazeView` を動かす）
        private static let adSampleArgument = "-SkyGazeAdSample"

        @ViewBuilder
        func body(content: Content) -> some View {
            if ProcessInfo.processInfo.arguments.contains(Self.argument) {
                SkyGazePagerSampleView()
            } else if ProcessInfo.processInfo.arguments.contains(Self.photoSampleArgument) {
                SkyGazePhotoSampleView()
            } else if ProcessInfo.processInfo.arguments.contains(Self.screenArgument) {
                SkyGazeScreenSampleView()
            } else if ProcessInfo.processInfo.arguments.contains(Self.soundSampleArgument) {
                SkyGazeSoundSampleView()
            } else if ProcessInfo.processInfo.arguments.contains(Self.adTrialArgument) {
                SkyGazeAdTrialView()
            } else if ProcessInfo.processInfo.arguments.contains(Self.adSampleArgument) {
                SkyGazeAdSampleView()
            } else {
                content
            }
        }
    }
#endif
