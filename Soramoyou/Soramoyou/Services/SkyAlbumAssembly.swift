//
//  SkyAlbumAssembly.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの本番の組み立て（Kiro sky-photo-auto-album タスク15.1・要件8.2・要件10.16）
//
//  - 本番の係（SkyAlbumCoordinator.shared）は、ここで 1 回だけ組む。最初に触ったときに作られる（static let）
//  - 組み立ての口（SkyAlbumAssembly.coordinator）は、設定の値と葉の部品を受け取る。shared は、この口に
//    今の端末の設定（SkyAlbumConfiguration.current）と本物の葉（SkyAlbumAssemblyParts.live()）を渡すだけ。
//    テストは同じ口に偽物の葉を渡す（Vision の段で差すので、本物の判定の組み方とエラーの写し方まで流れる）
//  - 作るときは何も読まない（要件10.16）。Vision のラベルの一覧も、端末の記録も、写真の許可も読まない。
//    判定はスキャンが初めて要るときに組む（判定の部品は作るときに Vision のラベルの一覧を読んで投げうるため。
//    14.5 の案の問1 で利用者が決めた）。本物の葉も、作るときは何も読まない
//    （PhotoKit の口は持ち物の無い型を門に包むだけ・記録の係は置き場を開かずに作る・端末の状態は聞く口をしまうだけ）
//  - 出口（PhotosAlbumExit）は、設定の今の名前（albumTitle）で作って係に渡す（要件8.2。係は名前を知らない）
//  - 写真ライブラリを読む口と記録の口は、係・スキャン・出口で同じ 1 つを使う
//

import Foundation

// MARK: - 葉の部品

/// 本番の組み立てに渡す葉の部品（本物は live()。テストは偽物の葉を渡す・タスク15.1）
struct SkyAlbumAssemblyParts {
    /// 許可の口
    let permission: any SkyLibraryPermissionProviding
    /// 端末の記録（係・スキャン・出口で同じ 1 つを使う）
    let store: any SkyAlbumRecordStoring
    /// 写真ライブラリを読む口（係・スキャン・出口で同じ 1 つを使う）
    let reader: any SkyPhotoLibraryReading
    /// アルバムの口（出口だけが使う）
    let albums: any SkyAlbumAccessing
    /// 変更履歴の口
    let history: any SkyPhotoChangeHistoryReading
    /// 端末の状態
    let conditions: any SkyDeviceConditionsProviding
    /// Vision の分類を呼ぶ口（判定を組むときに、スキャンの中で使う）
    let vision: any SkyLabVisionClassifying
    /// 空の領域の部品を作る口（判定を組むときに、スキャンの中で呼ぶ。部品は Sendable でないので、作る口で持つ）
    let makeCoverageProvider: @Sendable () -> any SkyMaskProviderProtocol
    /// 背面に回った知らせを受ける知らせの係
    let notificationCenter: NotificationCenter
    /// 計測を送る口
    let logEvent: (SkyAlbumEvent) -> Void
    /// ログの行を書く口
    let recordError: (SkyAlbumError, Int) -> Void
    /// アプリを離れても判定を続ける許可を頼む口（既定は何もしない口＝離れたら止まる。本物は live() が版で選ぶ・要件17.4）
    var continuing: any SkyScanContinuing = SkyScanNoContinuing()

    /// 本物の葉。作るだけで、何も読まない・開かない
    static func live() -> SkyAlbumAssemblyParts {
        SkyAlbumAssemblyParts(
            permission: PhotoKitSkyLibraryPermission(),
            store: CoreDataSkyAlbumRecordStore(directory: SkyAlbumRecordFiles.defaultDirectory),
            reader: SkyPhotoLibraryAssembly.liveReader(),
            albums: SkyPhotoLibraryAssembly.liveAlbums(),
            history: SkyPhotoLibraryAssembly.liveHistory(),
            conditions: SystemDeviceConditions(),
            vision: VNSkyLabVisionClassifier(),
            makeCoverageProvider: { HeuristicSkyMaskProvider() },
            notificationCenter: .default,
            // 係の init の既定と同じ送り先（既存の窓口へ送る・端末のログと Crashlytics の記録の行へ渡す）
            logEvent: { event in
                #if DEBUG && targetEnvironment(simulator)
                    // 偽の判定で起動した間は、本機能の計測を本番へ送らない
                    // （偽の件数と、待ちでふくらんだ 1 枚あたりの時間が本番の数字に混ざらないため。SkyAlbumDebugScan.swift）
                    if SkyAlbumDebugScan.requested != nil {
                        return
                    }
                #endif
                SkyAlbumAnalytics.log(event)
            },
            recordError: { SkyAlbumAnalytics.record($0, count: $1) },
            continuing: liveContinuing()
        )
    }

    /// 続ける許可を頼む口を、OS の版で選ぶ（iOS 25 以下には仕組みが無いので、離れたら今までどおり止まる・要件17.4）
    static func liveContinuing() -> any SkyScanContinuing {
        if #available(iOS 26.0, *) {
            return SkyScanSystemContinuing()
        }
        return SkyScanNoContinuing()
    }
}

// MARK: - 組み立ての口

/// 本機能の係を組む口（タスク15.1）
enum SkyAlbumAssembly {
    /// 設定の値と葉の部品から、係を組む。作るときは何も読まない
    ///
    /// - スキャンには、判定を組む口だけを渡す（設定の判定の値で、渡された Vision と空の領域の部品から組む）。
    ///   組むのはスキャンが初めて判定を要るとき（スキャンの actor の上・メインの外）
    /// - 出口は設定の albumTitle で作る（要件8.2）
    /// - スキャンの範囲と進め方は設定の値
    /// - Parameters:
    ///   - configuration: 本機能の設定の値（本番は SkyAlbumConfiguration.current）
    ///   - parts: 葉の部品（本番は SkyAlbumAssemblyParts.live()）
    /// - Returns: 組んだ係（state は off・何も読んでいない）
    @MainActor
    static func coordinator(configuration: SkyAlbumConfiguration, parts: SkyAlbumAssemblyParts) -> SkyAlbumCoordinator {
        // 組む口に閉じ込める値を手元に写す（どれも Sendable。空の領域の部品は、組むときに作る）
        let settings = configuration.classifier
        let vision = parts.vision
        let makeCoverageProvider = parts.makeCoverageProvider
        let scanner = SkyPhotoScanner(
            reader: parts.reader,
            makeClassifier: {
                #if DEBUG && targetEnvironment(simulator)
                    // Debug のシミュレーターで、起動の引数で頼まれたときだけ偽の判定を使う
                    // （SkyAlbumDebugScan.swift・Release と実機には入らない。引数が無ければ本物の判定のまま）
                    if let debugScan = SkyAlbumDebugScan.requested {
                        return debugScan.classifier(inputLongSide: settings.inputLongSide)
                    }
                #endif
                return try settings.makeClassifier(vision: vision, coverageProvider: makeCoverageProvider())
            },
            store: parts.store,
            conditions: parts.conditions,
            policy: configuration.scanPolicy
        )
        let exit = PhotosAlbumExit(
            albums: parts.albums, reader: parts.reader, store: parts.store, title: configuration.albumTitle
        )
        return SkyAlbumCoordinator(
            permission: parts.permission,
            store: parts.store,
            scanner: scanner,
            reader: parts.reader,
            history: parts.history,
            configuration: configuration,
            conditions: parts.conditions,
            exit: exit,
            notificationCenter: parts.notificationCenter,
            logEvent: parts.logEvent,
            recordError: parts.recordError,
            continuing: parts.continuing
        )
    }
}

// MARK: - 本番の係

extension SkyAlbumCoordinator {
    /// 本番の係（最初に触ったときに 1 回だけ組む。作るときは何も読まない・要件10.16）
    static let shared: SkyAlbumCoordinator = {
        let coordinator = SkyAlbumAssembly.coordinator(configuration: .current, parts: .live())
        // 判定の間だけ、画面が自動で消えないようにする（SkyAlbumScreenAwake.swift）
        SkyAlbumScreenAwake.shared.follow(coordinator.$state)
        return coordinator
    }()
}
