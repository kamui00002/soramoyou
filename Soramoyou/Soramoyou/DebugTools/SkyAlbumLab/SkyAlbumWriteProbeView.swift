//
//  SkyAlbumWriteProbeView.swift
//  Soramoyou
//
//  空写真の自動アルバム（段階0）の書き込みの試作の画面 ⭐️
//  （Kiro sky-photo-auto-album タスク 3・要件 1.20〜1.25）
//
//  - 入口は PoC の画面（SkyClassifierPoCView）の中の行だけ。設定画面には足さない
//  - 手は決まった順に 1 つずつ押す（作る → 足す → 外す → もう一度足す ×2 → お気に入り → 片付け）。
//    次の手のボタンだけを押せるようにする
//  - OS の確認の表示が出たかは、開発者が手ごとの「OS の確認の表示」で付ける（コードからは分からない）
//  - お気に入りの手は「前の印を取る」→ 写真アプリで素材のお気に入りを切り替えて戻る →「後の印を取る」
//  - 許可を求めるボタンは置かない。全写真の許可は、前の画面の「全写真の許可を求める」で得る
//  - 写真の識別子・アルバムの中身・日時の値を出さない（結果の型がそもそも持たない）。
//    共有・書き出しの口・print・計測は置かない。結果のファイルはアプリの中（Application Support/SkyAlbumLab/）だけ
//  - 数字は実機（タスク 5.2）のものだけを使う。シミュレーターで押すのは、落ちないことの確かめだけ
//  - ファイル全体を DEBUG だけにする（App Store に出す版には入らない）
//

#if DEBUG
    import Photos
    import PhotosUI
    import SwiftUI

    // MARK: - 表示用の関数（入出力を持たない）

    enum SkyLabWriteProbePresentation {
        static func stepTitle(_ step: SkyLabWriteStep) -> String {
            switch step {
            case .create: "1. 専用アルバムを作る"
            case .add: "2. 素材を足す"
            case .remove: "3. 素材を外す"
            case .addAgainFirst: "4. もう一度足す（1 回目）"
            case .addAgainSecond: "5. 同じ写真をもう一度足す（2 回目）"
            case .favorite: "6. お気に入りを切り替える（写真アプリで）"
            case .cleanup: "7. 作ったアルバムを片付ける"
            }
        }

        static func confirmationTitle(_ mark: SkyLabConfirmationMark) -> String {
            switch mark {
            case .notRecorded: "未記録"
            case .shown: "出た"
            case .notShown: "出なかった"
            }
        }

        static func albumTitle(_ reading: SkyLabAlbumReading) -> String {
            switch reading {
            case .notApplicable: "まだ作っていない"
            case .missing: "ライブラリに無い"
            case let .present(counts):
                "件数 \(counts.count)・異なる写真 \(counts.distinctCount)・素材 \(counts.materialsPresent)"
            }
        }

        static func optionalIndex(_ index: Int?) -> String {
            index.map { "\($0) 番目" } ?? "見つからない"
        }

        static func optionalBool(_ value: Bool?) -> String {
            switch value {
            case true?: "同じ"
            case false?: "違う"
            case nil: "比べられない"
            }
        }

        static func failureTitle(_ failure: SkyLabHistoryFailure) -> String {
            switch failure {
            case .tokenExpired: "印が古い（3105）"
            case .detailsUnavailable: "詳細が無い（3210）"
            case .tokenUnreadable: "印を戻せない"
            case let .other(code): "そのほか（\(code)）"
            }
        }

        /// 変更履歴の記録を、画面の行にする
        static func historyLines(_ history: SkyLabHistoryObservation) -> [String] {
            var lines = [String(format: "操作の %.1f 秒後に読んだ", history.secondsAfterOperation)]
            if let failure = history.failure {
                lines.append("直前の印から読めなかった：\(failureTitle(failure))")
            } else {
                lines.append("直前の印からの変更 \(history.changesSinceBefore) 件")
            }
            if let after = history.changesSinceAfter {
                lines.append("直後の印からの変更 \(after) 件")
            } else if let failure = history.failureSinceAfter {
                lines.append("直後の印から読めなかった：\(failureTitle(failure))")
            }
            lines.append(
                "素材：足された \(history.materialInsertedChanges)・更新 \(history.materialUpdatedChanges)・"
                    + "消えた \(history.materialDeletedChanges)（変更の件数）"
            )
            lines.append(
                "作ったアルバム：足された \(history.probeAlbumInsertedChanges)・更新 \(history.probeAlbumUpdatedChanges)・"
                    + "消えた \(history.probeAlbumDeletedChanges)（変更の件数）"
            )
            lines.append("ほかの写真 \(history.otherAssetsChanged) 枚・ほかのアルバム \(history.otherAlbumsChanged) 個")
            lines.append(
                "直後の印の位置：Data で \(optionalIndex(history.afterTokenIndexByData))・"
                    + "isEqual で \(optionalIndex(history.afterTokenIndexByObject))"
            )
            if history.assetDetailsUnavailable + history.albumDetailsUnavailable + history.objectComparisonUnavailable > 0 {
                lines.append(
                    "取れなかった：写真の詳細 \(history.assetDetailsUnavailable)・アルバムの詳細 \(history.albumDetailsUnavailable)・"
                        + "印の比べ \(history.objectComparisonUnavailable)"
                )
            }
            return lines
        }

        static func totalsTitle(_ totals: SkyLabLibraryTotals?) -> String {
            guard let totals else { return "—" }
            return "写真 \(totals.assetCount) 件・アルバム \(totals.albumCount) 個"
        }
    }

    // MARK: - 画面の状態

    @MainActor
    final class SkyAlbumWriteProbeModel: ObservableObject {
        @Published private(set) var authorization: SkyLibraryAuthorization = .notDetermined
        @Published private(set) var isWorking = false
        @Published private(set) var preparation: SkyLabWritePreparation?
        /// 準備や手の前後の読み取りで止まった理由（SkyLabWriteError.recordCode など）
        @Published private(set) var lastError: String?
        @Published private(set) var nextStep: SkyLabWriteStep?
        @Published private(set) var isFavoritePending = false
        /// 手ごとの記録。OS の確認の表示は画面で付ける。変わるたびに結果のファイルへ自動で保存する
        /// （画面を離れたりアプリが落ちたりしても、それまでの記録がアプリの中に残るように）
        @Published var observations: [SkyLabWriteObservation] = [] {
            didSet { autosave() }
        }

        @Published private(set) var totalsAfterCleanup: SkyLabLibraryTotals? {
            didSet { autosave() }
        }

        @Published private(set) var savedFileName: String?
        @Published private(set) var saveFailed = false

        let configuration: SkyLabWriteProbeConfiguration
        let device: SkyLabPoCDeviceInfo
        let startedAt: Date
        private let session: SkyLabWriteProbeSession

        init(configuration: SkyLabWriteProbeConfiguration = .default) {
            self.configuration = configuration
            device = SkyLabPoCDevice.live()
            startedAt = Date()
            session = SkyLabWriteProbeSession.live(configuration: configuration)
            refreshAuthorization()
        }

        var isSimulator: Bool {
            #if targetEnvironment(simulator)
                return true
            #else
                return false
            #endif
        }

        /// この回に作ったアルバムが、まだ片付いていないか。その間はこの画面を閉じられないようにする
        /// （閉じると、作ったアルバムの識別子が画面と一緒に消え、試作から片付けられなくなるため）
        var hasOpenAlbum: Bool {
            observations.contains { $0.step == .create && $0.succeeded }
                && !observations.contains { $0.step == .cleanup && $0.succeeded }
        }

        /// 許可の状態を読むだけ（OS の画面は出さない）
        func refreshAuthorization() {
            authorization = SkyLibraryAuthorization(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        }

        /// 素材を読み、同じ名前のアルバムが無いことを確かめる
        func prepare() {
            work {
                self.preparation = try await self.session.prepare()
            }
        }

        /// お気に入りのほかの手を 1 つ進める
        func perform(_ step: SkyLabWriteStep) {
            work {
                let observation = try await self.session.perform(step)
                self.observations.append(observation)
                if step == .cleanup, observation.succeeded {
                    self.totalsAfterCleanup = try await self.session.totals()
                }
            }
        }

        /// お気に入りの手の前の印を取る
        func beginFavorite() {
            work {
                try await self.session.beginFavorite()
                self.isFavoritePending = true
            }
        }

        /// お気に入りの手の後の印を取る
        func finishFavorite() {
            work {
                let observation = try await self.session.finishFavorite()
                self.observations.append(observation)
                self.isFavoritePending = false
            }
        }

        /// 最後の手の変更履歴を読み直す（時間を置いてから押す）
        func rereadLast() {
            guard !observations.isEmpty else { return }
            work {
                let history = try await self.session.rereadLastHistory()
                guard !self.observations.isEmpty else { return }
                self.observations[self.observations.count - 1].historyLater = history
            }
        }

        /// 今までの記録を 1 つのファイルに書く（何度押してもよい。名前は始めた日時なので同じファイルを上書きする）
        func save() {
            do {
                let directory = try SkyLabPoCResultWriter.liveDirectory()
                savedFileName = try SkyLabWriteProbeResultWriter.write(result, to: directory).lastPathComponent
                saveFailed = false
            } catch {
                // エラーの文は場所を含みうるので出さない
                savedFileName = nil
                saveFailed = true
            }
        }

        /// 記録が 1 つ以上あるときだけ保存する
        private func autosave() {
            guard !observations.isEmpty else { return }
            save()
        }

        var result: SkyLabWriteProbeResult {
            var notes = [
                "OS の確認の表示は、開発者が画面で見て付けた値（未記録は付けていない）",
                "数字は実機（タスク 5.2）のものだけを使う",
            ]
            if isSimulator { notes.append("シミュレーターで流した（落ちないことの確かめ用・数字は使わない）") }
            return SkyLabWriteProbeResult(
                device: device,
                startedAt: startedAt,
                materialCount: preparation?.materialCount,
                totalsAtStart: preparation?.totalsAtStart,
                totalsAfterCleanup: totalsAfterCleanup,
                observations: observations,
                notes: notes
            )
        }

        /// 1 つずつ流す。止まった理由は lastError に出し、最後に次の手と許可を読み直す
        private func work(_ body: @escaping @MainActor () async throws -> Void) {
            guard !isWorking else { return }
            isWorking = true
            lastError = nil
            Task {
                do {
                    try await body()
                } catch {
                    self.lastError = SkyLabWriteAnalysis.failureRecord(error)
                }
                self.nextStep = await self.session.nextStep
                self.refreshAuthorization()
                self.isWorking = false
            }
        }
    }

    // MARK: - 画面

    /// 書き込みの試作の画面（タスク 3）。入口は PoC の画面の行だけ
    struct SkyAlbumWriteProbeView: View {
        @StateObject private var model = SkyAlbumWriteProbeModel()
        @Environment(\.scenePhase) private var scenePhase
        /// 全画面を閉じる（出された側のこの画面で宣言する。出す側で宣言すると閉じない）
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            List {
                deviceSection
                permissionSection
                orderEntrySection
                identityEntrySection
                prepareSection
                stepsSection
                ForEach(model.observations.indices, id: \.self) { index in
                    observationSection(index)
                }
                rereadSection
                totalsSection
                saveSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("書き込みの試作")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // 全画面で出しているので、閉じる道はこのボタンだけ。作ったアルバムを片付けるまでと、
                    // 手が走っている間（作成の途中を含む）は押せなくする（model.hasOpenAlbum の説明）
                    Button("閉じる") {
                        dismiss()
                    }
                    .disabled(model.hasOpenAlbum || model.isWorking)
                }
            }
            .onAppear {
                model.refreshAuthorization()
            }
            .onChange(of: scenePhase) { phase in
                // 写真アプリや設定アプリから戻ってきたときに読み直す（求めはしない）
                if phase == .active { model.refreshAuthorization() }
            }
        }

        // MARK: この端末

        private var deviceSection: some View {
            Section {
                LabeledContent("機種", value: model.device.modelIdentifier)
                LabeledContent("iOS の版", value: model.device.systemVersion)
                if model.isSimulator {
                    Text("シミュレーター。落ちないことの確かめだけに使い、数字は使わない。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("この端末")
            }
        }

        // MARK: 許可

        private var permissionSection: some View {
            Section {
                LabeledContent("全写真の許可", value: SkyLabPoCPresentation.authorizationTitle(model.authorization))
                if model.authorization != .authorized {
                    Text("全写真の許可が無いと、どの手も写真ライブラリに触らずに止まる。前の画面の「全写真の許可を求める」か、設定アプリの、このアプリの「写真」で「フルアクセス」にする。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("写真ライブラリ")
            }
        }

        // MARK: 並びの手へ（要件 8.23 の門・タスク 17.11）

        private var orderEntrySection: some View {
            Section {
                NavigationLink("並びの手を開く") {
                    SkyAlbumOrderProbeView()
                }
                // 今の手でアルバムを作っている間は開かない（行き来して、片付け忘れを作らないため）
                .disabled(model.hasOpenAlbum || model.isWorking)
            } header: {
                Text("並びの手（8.23 の門）")
            } footer: {
                Text("今の 7 つの手とは別の並び。後から入れた写真を、アルバムの先頭に差し込めるかを見る（素材はちょうど 3 枚）。")
            }
        }

        // MARK: 識別子の手へ（タスク 18.2・未決事項の 22）

        private var identityEntrySection: some View {
            Section {
                NavigationLink("識別子の手を開く") {
                    SkyAlbumIdentityProbeView()
                }
                // 今の手でアルバムを作っている間は開かない（行き来して、片付け忘れを作らないため）
                .disabled(model.hasOpenAlbum || model.isWorking)
            } header: {
                Text("識別子の手（18.2）")
            } footer: {
                Text("写真アプリで消して「最近削除した項目」から戻した写真の識別子が、前と同じかだけを見る。読むだけで、写真ライブラリには書かない。")
            }
        }

        // MARK: 準備

        private var prepareSection: some View {
            Section {
                LabeledContent("素材のアルバム", value: model.configuration.materialAlbumTitle)
                    .font(.footnote)
                LabeledContent("作るアルバム", value: model.configuration.probeAlbumTitle)
                    .font(.footnote)
                Button(model.preparation == nil ? "素材を読む" : "読んだ") {
                    model.prepare()
                }
                .disabled(model.isWorking || model.preparation != nil)
                if let preparation = model.preparation {
                    LabeledContent("素材", value: "\(preparation.materialCount) 枚")
                    LabeledContent("始めの数", value: SkyLabWriteProbePresentation.totalsTitle(preparation.totalsAtStart))
                        .font(.footnote)
                }
                if let error = model.lastError {
                    Text("止まった：\(error)")
                        .font(.footnote)
                        .foregroundColor(.red)
                }
            } header: {
                Text("準備")
            } footer: {
                Text("写真アプリに「\(model.configuration.materialAlbumTitle)」というアルバムを作り、試作のために入れた写真だけを 1〜\(model.configuration.maximumMaterialCount) 枚入れる。「\(model.configuration.probeAlbumTitle)」という名前のアルバムが既にあれば、写真アプリで消してから読む。")
            }
        }

        // MARK: 手順

        private var stepsSection: some View {
            Section {
                ForEach(SkyLabWriteStep.order, id: \.self) { step in
                    stepRow(step)
                }
                if let error = model.lastError {
                    // 手が始まる前に止まったとき（許可が途中で変わったなど）も、押した所の近くに出す
                    Text("止まった：\(error)")
                        .font(.footnote)
                        .foregroundColor(.red)
                }
            } header: {
                Text("手順（上から 1 つずつ）")
            } footer: {
                Text("手を押している間に OS の確認の表示が出たら、それに答えてから、下のその手の記録で「OS の確認の表示」を付ける。作ったアルバムを片付けるまで、この画面は閉じられない。記録は手のたびにアプリの中のファイルへ自動で保存する。途中でアプリが落ちたら、作ったアルバムは写真アプリで手で消す。")
            }
        }

        @ViewBuilder
        private func stepRow(_ step: SkyLabWriteStep) -> some View {
            let isNext = model.nextStep == step
            let isDone = model.observations.contains { $0.step == step && $0.succeeded }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(SkyLabWriteProbePresentation.stepTitle(step))
                    Spacer()
                    if isDone {
                        Text("済み").font(.footnote).foregroundColor(.secondary)
                    }
                }
                if isNext {
                    if step == .favorite {
                        favoriteControls
                    } else {
                        Button(model.isWorking ? "流している…" : "この手を押す") {
                            model.perform(step)
                        }
                        .disabled(model.isWorking)
                    }
                }
            }
        }

        @ViewBuilder
        private var favoriteControls: some View {
            if model.isFavoritePending {
                Text("写真アプリを開き、素材の写真のお気に入りを切り替えて、このアプリに戻る。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Button("後の印を取る") {
                    model.finishFavorite()
                }
                .disabled(model.isWorking)
            } else {
                Button("前の印を取る") {
                    model.beginFavorite()
                }
                .disabled(model.isWorking)
            }
        }

        // MARK: 手ごとの記録

        private func observationSection(_ index: Int) -> some View {
            let observation = model.observations[index]
            return Section {
                LabeledContent("成否", value: observation.succeeded ? "成功" : "失敗（\(observation.failure ?? "—")）")
                Picker("OS の確認の表示", selection: $model.observations[index].confirmation) {
                    ForEach(SkyLabConfirmationMark.allCases, id: \.self) { mark in
                        Text(SkyLabWriteProbePresentation.confirmationTitle(mark)).tag(mark)
                    }
                }
                if let milliseconds = observation.operationMilliseconds {
                    LabeledContent("所要時間", value: String(format: "%.0f ms", milliseconds))
                }
                LabeledContent(
                    "編集日時が変わった素材",
                    value: "\(observation.modificationDateChanged) / \(observation.materialCount)"
                )
                LabeledContent("お気に入りが変わった素材", value: "\(observation.favoriteChanged) / \(observation.materialCount)")
                if observation.assetStateUnreadable > 0 {
                    LabeledContent("読めなかった素材", value: "\(observation.assetStateUnreadable)")
                }
                LabeledContent("アルバム（前）", value: SkyLabWriteProbePresentation.albumTitle(observation.albumBefore))
                    .font(.footnote)
                LabeledContent("アルバム（後）", value: SkyLabWriteProbePresentation.albumTitle(observation.albumAfter))
                    .font(.footnote)
                LabeledContent(
                    "直前と直後の印",
                    value: "Data で\(observation.beforeAndAfterTokensEqualByData ? "同じ" : "違う")・"
                        + "isEqual で\(SkyLabWriteProbePresentation.optionalBool(observation.beforeAndAfterTokensEqualByObject))"
                )
                .font(.footnote)
                historyRows(title: "変更履歴（直後）", observation.historyRightAfter)
                if let later = observation.historyLater {
                    historyRows(title: "変更履歴（読み直し）", later)
                }
            } header: {
                Text(SkyLabWriteProbePresentation.stepTitle(observation.step))
            }
        }

        @ViewBuilder
        private func historyRows(title: String, _ history: SkyLabHistoryObservation) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.footnote.weight(.semibold))
                ForEach(Array(SkyLabWriteProbePresentation.historyLines(history).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.footnote)
                }
            }
        }

        // MARK: 読み直し・片付けの後・保存

        private var rereadSection: some View {
            Section {
                Button("最後の手の変更履歴を読み直す") {
                    model.rereadLast()
                }
                .disabled(model.isWorking || model.observations.isEmpty)
            } header: {
                Text("時間を置いた読み直し")
            } footer: {
                Text("最後の手の直前の印から、もう一度読む。次の手を押す前に、少し時間を置いてから押す（完了の直後に履歴へ出ているかを確かめるため）。")
            }
        }

        private var totalsSection: some View {
            Section {
                LabeledContent("始め", value: SkyLabWriteProbePresentation.totalsTitle(model.preparation?.totalsAtStart))
                LabeledContent("片付けの後", value: SkyLabWriteProbePresentation.totalsTitle(model.totalsAfterCleanup))
                if let start = model.preparation?.totalsAtStart, let end = model.totalsAfterCleanup {
                    Text(start == end ? "始めと同じ" : "始めと違う（写真アプリで確かめる）")
                        .foregroundColor(start == end ? .secondary : .red)
                }
            } header: {
                Text("ライブラリ全体の数")
            }
            .font(.footnote)
        }

        private var saveSection: some View {
            Section {
                Button("結果をファイルに保存") {
                    model.save()
                }
                .disabled(model.isWorking)
                if let name = model.savedFileName {
                    LabeledContent("結果のファイル", value: name)
                        .font(.footnote)
                } else if model.saveFailed {
                    Text("結果のファイルを保存できなかった")
                        .foregroundColor(.red)
                }
            } header: {
                Text("結果")
            } footer: {
                Text("OS の確認の表示を付けてから保存する。ファイルはアプリの中だけに置く（識別子・アルバムの名前・日時の値は書かない）。")
            }
        }
    }

    // MARK: - 並びの手の画面（要件 8.23 の門・タスク 17.11）

    //  - 入口は、上の書き込みの試作の画面の「並びの手を開く」の行だけ（押し込む形で開く）
    //  - 手は決まった順に 1 つずつ押す。押す前に「始めた」を結果のファイルへ保存する
    //    （落ちうる手で落ちたときに、押したのか押していないのかを分けるため）
    //  - 番号は素材の撮影日時の新しい順に 1・2・3（素材でない写真は 0）。識別子・日時の値は出さない
    //  - 作ったアルバムを片付けるまでと、手が走っている間は、戻るボタンを出さない
    //    （戻ると、作ったアルバムの識別子が画面と一緒に消え、試作から片付けられなくなるため）

    enum SkyLabOrderProbePresentation {
        static func stepTitle(_ step: SkyLabOrderStep) -> String {
            switch step {
            case .create: "1. 専用アルバムを作る"
            case .appendFirst: "2. 素材 1 を後ろに足す"
            case .appendSecond: "3. 素材 3 を後ろに足す"
            case .insertThirdAtFront: "4. 素材 2 を先頭に差し込む"
            case .removeFirstTwo: "5. 素材 1 と 3 を外す"
            case .insertTwoAtFront: "6. 素材 3・1 をまとめて先頭に差し込む"
            case .insertExistingAtFront: "7. もうある素材 2 を先頭に差し込む（落ちうる）"
            case .cleanup: "8. 作ったアルバムを片付ける"
            }
        }

        /// 番号の並びを「3・1・2」の形にする（並びが無ければ —）
        static func orderTitle(_ order: [Int]?) -> String {
            guard let order else { return "—" }
            return order.isEmpty ? "（空）" : order.map(String.init).joined(separator: "・")
        }

        static func placementTitle(_ value: Bool?) -> String {
            switch value {
            case true?: "そのままある"
            case false?: "無い"
            case nil: "—"
            }
        }
    }

    @MainActor
    final class SkyAlbumOrderProbeModel: ObservableObject {
        @Published private(set) var authorization: SkyLibraryAuthorization = .notDetermined
        @Published private(set) var isWorking = false
        @Published private(set) var preparation: SkyLabWritePreparation?
        /// 準備や手の前後の読み取りで止まった理由
        @Published private(set) var lastError: String?
        @Published private(set) var nextStep: SkyLabOrderStep?
        /// 押して、まだ記録が返っていない手（押す前に保存する）
        @Published private(set) var inProgress: SkyLabOrderStep?
        /// 手ごとの記録。OS の確認の表示は画面で付ける。変わるたびに結果のファイルへ自動で保存する
        @Published var observations: [SkyLabOrderObservation] = [] {
            didSet { save() }
        }

        @Published private(set) var totalsAfterCleanup: SkyLabLibraryTotals? {
            didSet { save() }
        }

        @Published private(set) var savedFileName: String?
        @Published private(set) var saveFailed = false

        let configuration: SkyLabWriteProbeConfiguration
        let device: SkyLabPoCDeviceInfo
        let startedAt: Date
        private let session: SkyLabOrderProbeSession

        init(configuration: SkyLabWriteProbeConfiguration = .orderProbe) {
            self.configuration = configuration
            device = SkyLabPoCDevice.live()
            startedAt = Date()
            session = SkyLabOrderProbeSession.live(configuration: configuration)
            refreshAuthorization()
        }

        var isSimulator: Bool {
            #if targetEnvironment(simulator)
                return true
            #else
                return false
            #endif
        }

        /// この回に作ったアルバムが、まだ片付いていないか
        var hasOpenAlbum: Bool {
            observations.contains { $0.step == .create && $0.succeeded }
                && !observations.contains { $0.step == .cleanup && $0.succeeded }
        }

        /// 許可の状態を読むだけ（OS の画面は出さない）
        func refreshAuthorization() {
            authorization = SkyLibraryAuthorization(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        }

        /// 素材を読み、3 枚ちょうどで同じ名前のアルバムが無いことを確かめ、番号を付ける
        func prepare() {
            work {
                self.preparation = try await self.session.prepare()
                self.save()
            }
        }

        /// 手を 1 つ進める。押す前に「始めた」を保存し、記録が返ったら消す
        /// （アプリが落ちたら、「始めた」だけがファイルに残る）
        func perform(_ step: SkyLabOrderStep) {
            work {
                self.inProgress = step
                self.save()
                defer {
                    self.inProgress = nil
                    self.save()
                }
                let observation = try await self.session.perform(step)
                self.observations.append(observation)
                if step == .cleanup, observation.succeeded {
                    self.totalsAfterCleanup = try await self.session.totals()
                }
            }
        }

        /// 最後の手の変更履歴を読み直す（時間を置いてから押す）
        func rereadLast() {
            guard !observations.isEmpty else { return }
            work {
                let history = try await self.session.rereadLastHistory()
                guard !self.observations.isEmpty else { return }
                self.observations[self.observations.count - 1].historyLater = history
            }
        }

        /// 今までの記録を 1 つのファイルに書く（名前は始めた日時なので同じファイルを上書きする）
        func save() {
            do {
                let directory = try SkyLabPoCResultWriter.liveDirectory()
                savedFileName = try SkyLabOrderProbeResultWriter.write(result, to: directory).lastPathComponent
                saveFailed = false
            } catch {
                // エラーの文は場所を含みうるので出さない
                savedFileName = nil
                saveFailed = true
            }
        }

        var result: SkyLabOrderProbeResult {
            var notes = [
                "番号は素材の撮影日時の新しい順（1 がいちばん新しい）。素材でない写真は 0",
                "OS の確認の表示は、開発者が画面で見て付けた値（未記録は付けていない）",
                "写真アプリの見た目の並びは、このファイルには無い（開発者が別に見る）",
            ]
            if isSimulator { notes.append("シミュレーターで流した（タスク 17.11 の試作）") }
            return SkyLabOrderProbeResult(
                device: device,
                startedAt: startedAt,
                materialCount: preparation?.materialCount,
                totalsAtStart: preparation?.totalsAtStart,
                totalsAfterCleanup: totalsAfterCleanup,
                inProgress: inProgress,
                observations: observations,
                notes: notes
            )
        }

        /// 1 つずつ流す。止まった理由は lastError に出し、最後に次の手と許可を読み直す
        private func work(_ body: @escaping @MainActor () async throws -> Void) {
            guard !isWorking else { return }
            isWorking = true
            lastError = nil
            Task {
                do {
                    try await body()
                } catch {
                    self.lastError = SkyLabOrderAnalysis.failureRecord(error)
                }
                self.nextStep = await self.session.nextStep
                self.refreshAuthorization()
                self.isWorking = false
            }
        }
    }

    /// 並びの手の画面（タスク 17.11）。入口は書き込みの試作の画面の行だけ
    struct SkyAlbumOrderProbeView: View {
        @StateObject private var model = SkyAlbumOrderProbeModel()
        @Environment(\.scenePhase) private var scenePhase

        var body: some View {
            List {
                deviceSection
                prepareSection
                stepsSection
                ForEach(model.observations.indices, id: \.self) { index in
                    observationSection(index)
                }
                rereadSection
                totalsSection
                saveSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("並びの手")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(model.hasOpenAlbum || model.isWorking)
            .onAppear {
                model.refreshAuthorization()
            }
            .onChange(of: scenePhase) { phase in
                // 写真アプリから戻ってきたときに読み直す（求めはしない）
                if phase == .active { model.refreshAuthorization() }
            }
        }

        // MARK: この端末と許可

        private var deviceSection: some View {
            Section {
                LabeledContent("機種", value: model.device.modelIdentifier)
                LabeledContent("iOS の版", value: model.device.systemVersion)
                LabeledContent("全写真の許可", value: SkyLabPoCPresentation.authorizationTitle(model.authorization))
                if model.authorization != .authorized {
                    Text("全写真の許可が無いと、どの手も写真ライブラリに触らずに止まる。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("この端末")
            }
        }

        // MARK: 準備

        private var prepareSection: some View {
            Section {
                LabeledContent("素材のアルバム", value: model.configuration.materialAlbumTitle)
                    .font(.footnote)
                LabeledContent("作るアルバム", value: model.configuration.probeAlbumTitle)
                    .font(.footnote)
                Button(model.preparation == nil ? "素材を読む" : "読んだ") {
                    model.prepare()
                }
                .disabled(model.isWorking || model.preparation != nil)
                if let preparation = model.preparation {
                    LabeledContent("素材", value: "\(preparation.materialCount) 枚")
                    LabeledContent("始めの数", value: SkyLabWriteProbePresentation.totalsTitle(preparation.totalsAtStart))
                        .font(.footnote)
                }
                if let error = model.lastError {
                    Text("止まった：\(error)")
                        .font(.footnote)
                        .foregroundColor(.red)
                }
            } header: {
                Text("準備")
            } footer: {
                Text("「\(model.configuration.materialAlbumTitle)」に、撮影日時がそれぞれ違う写真をちょうど \(SkyLabOrderAnalysis.requiredMaterialCount) 枚入れる。番号は撮影日時の新しい順に 1・2・3。「\(model.configuration.probeAlbumTitle)」が既にあれば、写真アプリで消してから読む。")
            }
        }

        // MARK: 手順

        private var stepsSection: some View {
            Section {
                ForEach(SkyLabOrderStep.order, id: \.self) { step in
                    stepRow(step)
                }
                if let error = model.lastError {
                    Text("止まった：\(error)")
                        .font(.footnote)
                        .foregroundColor(.red)
                }
            } header: {
                Text("手順（上から 1 つずつ）")
            } footer: {
                Text("手を押している間に OS の確認の表示が出たら、それに答えてから、下のその手の記録で「OS の確認の表示」を付ける。作ったアルバムを片付けるまで、この画面から戻れない。")
            }
        }

        @ViewBuilder
        private func stepRow(_ step: SkyLabOrderStep) -> some View {
            let isNext = model.nextStep == step
            let isDone = model.observations.contains { $0.step == step && $0.succeeded }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(SkyLabOrderProbePresentation.stepTitle(step))
                    Spacer()
                    if isDone {
                        Text("済み").font(.footnote).foregroundColor(.secondary)
                    }
                }
                if isNext {
                    if step == .insertExistingAtFront {
                        Text("落ちうる手。押す前に、上の手の「OS の確認の表示」を付け、写真アプリで「\(model.configuration.probeAlbumTitle)」の見た目の並びを見ておく。落ちたら、作ったアルバムは写真アプリで手で消す（アルバムだけ）。")
                            .font(.footnote)
                            .foregroundColor(.orange)
                    }
                    Button(model.isWorking ? "流している…" : "この手を押す") {
                        model.perform(step)
                    }
                    .disabled(model.isWorking)
                }
            }
        }

        // MARK: 手ごとの記録

        private func observationSection(_ index: Int) -> some View {
            let observation = model.observations[index]
            return Section {
                LabeledContent("成否", value: observation.succeeded ? "成功" : "失敗（\(observation.failure ?? "—")）")
                Picker("OS の確認の表示", selection: $model.observations[index].confirmation) {
                    ForEach(SkyLabConfirmationMark.allCases, id: \.self) { mark in
                        Text(SkyLabWriteProbePresentation.confirmationTitle(mark)).tag(mark)
                    }
                }
                LabeledContent("所要時間", value: String(format: "%.0f ms", observation.operationMilliseconds))
                LabeledContent("頼んだ素材", value: SkyLabOrderProbePresentation.orderTitle(observation.requested))
                LabeledContent("並び（前）", value: SkyLabOrderProbePresentation.orderTitle(observation.orderBefore))
                LabeledContent("並び（後）", value: SkyLabOrderProbePresentation.orderTitle(observation.orderAfter))
                LabeledContent("頼んだ並びが先頭に", value: SkyLabOrderProbePresentation.placementTitle(observation.requestedAtHead))
                LabeledContent("頼んだ並びが末尾に", value: SkyLabOrderProbePresentation.placementTitle(observation.requestedAtTail))
                LabeledContent("アルバム（前）", value: SkyLabWriteProbePresentation.albumTitle(observation.albumBefore))
                    .font(.footnote)
                LabeledContent("アルバム（後）", value: SkyLabWriteProbePresentation.albumTitle(observation.albumAfter))
                    .font(.footnote)
                LabeledContent(
                    "編集日時が変わった素材",
                    value: "\(observation.modificationDateChanged) / \(SkyLabOrderAnalysis.requiredMaterialCount)"
                )
                if observation.assetStateUnreadable > 0 {
                    LabeledContent("読めなかった素材", value: "\(observation.assetStateUnreadable)")
                }
                LabeledContent(
                    "直前と直後の印",
                    value: "Data で\(observation.beforeAndAfterTokensEqualByData ? "同じ" : "違う")・"
                        + "isEqual で\(SkyLabWriteProbePresentation.optionalBool(observation.beforeAndAfterTokensEqualByObject))"
                )
                .font(.footnote)
                historyRows(title: "変更履歴（直後）", observation.historyRightAfter)
                if let later = observation.historyLater {
                    historyRows(title: "変更履歴（読み直し）", later)
                }
            } header: {
                Text(SkyLabOrderProbePresentation.stepTitle(observation.step))
            }
        }

        @ViewBuilder
        private func historyRows(title: String, _ history: SkyLabHistoryObservation) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.footnote.weight(.semibold))
                ForEach(Array(SkyLabWriteProbePresentation.historyLines(history).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.footnote)
                }
            }
        }

        // MARK: 読み直し・片付けの後・保存

        private var rereadSection: some View {
            Section {
                Button("最後の手の変更履歴を読み直す") {
                    model.rereadLast()
                }
                .disabled(model.isWorking || model.observations.isEmpty)
            } header: {
                Text("時間を置いた読み直し")
            }
        }

        private var totalsSection: some View {
            Section {
                LabeledContent("始め", value: SkyLabWriteProbePresentation.totalsTitle(model.preparation?.totalsAtStart))
                LabeledContent("片付けの後", value: SkyLabWriteProbePresentation.totalsTitle(model.totalsAfterCleanup))
                if let start = model.preparation?.totalsAtStart, let end = model.totalsAfterCleanup {
                    Text(start == end ? "始めと同じ" : "始めと違う（写真アプリで確かめる）")
                        .foregroundColor(start == end ? .secondary : .red)
                }
            } header: {
                Text("ライブラリ全体の数")
            }
            .font(.footnote)
        }

        private var saveSection: some View {
            Section {
                Button("結果をファイルに保存") {
                    model.save()
                }
                .disabled(model.isWorking)
                if let name = model.savedFileName {
                    LabeledContent("結果のファイル", value: name)
                        .font(.footnote)
                } else if model.saveFailed {
                    Text("結果のファイルを保存できなかった")
                        .foregroundColor(.red)
                }
            } header: {
                Text("結果")
            } footer: {
                Text("記録は手のたびに、押す前と後に自動で保存する。ファイルはアプリの中だけに置く（識別子・アルバムの名前・日時の値は書かない）。")
            }
        }
    }

    // MARK: - 識別子の手の画面（タスク 18.2・未決事項の 22）

    //  - 入口は、書き込みの試作の画面の「識別子の手を開く」の行だけ（押し込む形で開く）
    //  - 写真を選ぶのは OS の写真選び（PHPicker）。写真ライブラリを渡して作り、選んだ写真の識別子だけを受け取る
    //    （画像は読まない）。識別子は画面に出さず、セッションのメモリの上だけに置く
    //  - 読むだけで、写真ライブラリに書かない。この画面を閉じると、覚えた写真を忘れる（片付けは要らない）
    //  - 出すのは「取れる・取れない」「同じ・違う」と件数だけ（識別子・日時の値は出さない）

    enum SkyLabIdentityProbePresentation {
        static func verdictTitle(_ verdict: SkyLabIdentityVerdict) -> String {
            switch verdict {
            case .notComparable: "比べられない（まだ覚えていない）"
            case .missingNotSeen: "答えにならない（覚えた後に、取れないのを見ていない）"
            case .same: "同じ"
            case .different: "違う"
            case .notFound: "見つからない（まだ戻していないか、選び直していない）"
            }
        }

        static func presenceTitle(_ present: Bool?) -> String {
            switch present {
            case true?: "取れる"
            case false?: "取れない"
            case nil: "—"
            }
        }

        /// 変更履歴の件数を、画面の行にする
        static func historyLines(_ history: SkyLabIdentityHistory) -> [String] {
            if let failure = history.failure {
                return ["変更履歴を読めなかった：\(SkyLabWriteProbePresentation.failureTitle(failure))"]
            }
            var lines = [
                "前からの変更 \(history.changes) 件",
                "覚えた写真：足された \(history.inserted)・更新 \(history.updated)・消えた \(history.deleted)（変更の件数）",
                "ほかの写真 \(history.otherAssetsChanged) 枚",
            ]
            if history.detailsUnavailable > 0 {
                lines.append("写真の詳細が取れなかった変更 \(history.detailsUnavailable) 件")
            }
            return lines
        }
    }

    @MainActor
    final class SkyAlbumIdentityProbeModel: ObservableObject {
        /// 写真選びを開く目的
        enum PickPurpose: Int, Identifiable {
            /// 写真を選んで覚える
            case remember
            /// 戻した写真を選び直して比べる
            case repick

            var id: Int {
                rawValue
            }
        }

        @Published private(set) var authorization: SkyLibraryAuthorization = .notDetermined
        @Published private(set) var isWorking = false
        /// 止まった理由（SkyLabIdentityAnalysis.failureRecord など。値は含まない）
        @Published private(set) var lastError: String?
        @Published private(set) var isRemembering = false
        @Published private(set) var sawMissing = false
        /// 覚えたときに、本体と同じ条件で取れたか（取れなければ、探し方が合っていない）
        @Published private(set) var presentAtRemember: Bool?
        @Published private(set) var checks: [SkyLabIdentityCheck] = []
        @Published private(set) var comparisons: [SkyLabIdentityComparison] = []
        /// 開いている写真選びの目的（閉じたら nil）
        @Published var pickPurpose: PickPurpose?

        let device: SkyLabPoCDeviceInfo
        private let session: SkyLabIdentityProbeSession

        init() {
            device = SkyLabPoCDevice.live()
            session = SkyLabIdentityProbeSession.live()
            refreshAuthorization()
        }

        var isSimulator: Bool {
            #if targetEnvironment(simulator)
                return true
            #else
                return false
            #endif
        }

        /// 許可の状態を読むだけ（OS の画面は出さない）
        func refreshAuthorization() {
            authorization = SkyLibraryAuthorization(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        }

        /// 写真選びで 1 枚選んだとき。識別子が取れなかったら、止まった理由に出す（値は出さない）
        func picked(_ id: SkyPhotoID?, for purpose: PickPurpose) {
            guard let id else {
                lastError = "選んだ写真の識別子が取れなかった"
                return
            }
            switch purpose {
            case .remember: remember(id)
            case .repick: compare(repicked: id)
            }
        }

        /// 選んだ写真を覚える。前の記録は消す（覚え直すと、前の写真の記録は意味を失うため）
        func remember(_ id: SkyPhotoID) {
            work {
                self.presentAtRemember = nil
                self.checks = []
                self.comparisons = []
                self.presentAtRemember = try await self.session.remember(id)
            }
        }

        /// 覚えた識別子で今を確かめる
        func check() {
            work {
                try await self.checks.append(self.session.check())
            }
        }

        /// 比べる（選び直さないときは nil）
        func compare(repicked: SkyPhotoID?) {
            work {
                try await self.comparisons.append(self.session.compare(repicked: repicked))
            }
        }

        /// 1 つずつ流す。止まった理由は lastError に出し、最後に覚えているかと許可を読み直す
        private func work(_ body: @escaping @MainActor () async throws -> Void) {
            guard !isWorking else { return }
            isWorking = true
            lastError = nil
            Task {
                do {
                    try await body()
                } catch {
                    self.lastError = SkyLabIdentityAnalysis.failureRecord(error)
                }
                self.isRemembering = await self.session.isRemembering
                self.sawMissing = await self.session.sawMissing
                self.refreshAuthorization()
                self.isWorking = false
            }
        }
    }

    /// 1 枚だけ選ぶ OS の写真選び。写真ライブラリを渡して作り、選んだ写真の識別子だけを返す（画像は読まない）
    struct SkyLabSinglePhotoPicker: UIViewControllerRepresentable {
        /// 選んで閉じたときだけ呼ぶ（取り消したときは呼ばない）。識別子が無ければ nil。
        /// 写真選びの受け口は main actor の上で呼ばれる（PHPicker.h の NS_SWIFT_UI_ACTOR）ので、同じ所で呼ぶ
        let onPicked: @MainActor (SkyPhotoID?) -> Void

        func makeUIViewController(context: Context) -> PHPickerViewController {
            // 写真ライブラリを渡すと、結果に識別子（assetIdentifier）が入る。渡さない作り方では入らない（PHPicker.h）
            var configuration = PHPickerConfiguration(photoLibrary: .shared())
            configuration.selectionLimit = 1
            configuration.filter = .images
            let picker = PHPickerViewController(configuration: configuration)
            picker.delegate = context.coordinator
            return picker
        }

        func updateUIViewController(_: PHPickerViewController, context _: Context) {
            // 更新は不要
        }

        func makeCoordinator() -> Coordinator {
            Coordinator(onPicked: onPicked)
        }

        final class Coordinator: NSObject, PHPickerViewControllerDelegate {
            private let onPicked: @MainActor (SkyPhotoID?) -> Void

            init(onPicked: @escaping @MainActor (SkyPhotoID?) -> Void) {
                self.onPicked = onPicked
            }

            func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
                picker.dismiss(animated: true)
                // 取り消したときは結果が空。何もしない
                guard let first = results.first else { return }
                onPicked(first.assetIdentifier.map(SkyPhotoID.init(rawValue:)))
            }
        }
    }

    /// 識別子の手の画面（タスク 18.2）。入口は書き込みの試作の画面の行だけ
    struct SkyAlbumIdentityProbeView: View {
        @StateObject private var model = SkyAlbumIdentityProbeModel()
        @Environment(\.scenePhase) private var scenePhase

        var body: some View {
            List {
                deviceSection
                stepsSection
                checksSection
                comparisonsSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("識別子の手")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $model.pickPurpose) { purpose in
                SkyLabSinglePhotoPicker { id in
                    model.picked(id, for: purpose)
                }
            }
            .onAppear {
                model.refreshAuthorization()
            }
            .onChange(of: scenePhase) { phase in
                // 写真アプリから戻ってきたときに読み直す（求めはしない）
                if phase == .active { model.refreshAuthorization() }
            }
        }

        // MARK: この端末と許可

        private var deviceSection: some View {
            Section {
                LabeledContent("機種", value: model.device.modelIdentifier)
                LabeledContent("iOS の版", value: model.device.systemVersion)
                LabeledContent("全写真の許可", value: SkyLabPoCPresentation.authorizationTitle(model.authorization))
                if model.authorization != .authorized {
                    Text("全写真の許可が無いと、どの手も写真ライブラリに触らずに止まる。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                if model.isSimulator {
                    Text("シミュレーター。落ちないことの確かめだけに使い、答えは使わない。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("この端末")
            }
        }

        // MARK: 手順

        private var stepsSection: some View {
            Section {
                Button("1. 写真を選んで覚える") {
                    model.pickPurpose = .remember
                }
                .disabled(model.isWorking)
                if let present = model.presentAtRemember {
                    LabeledContent("覚えたとき", value: SkyLabIdentityProbePresentation.presenceTitle(present))
                    if !present {
                        Text("覚えたばかりの写真が取れない。探し方が合っていないので、この先の答えは使わない。")
                            .font(.footnote)
                            .foregroundColor(.orange)
                    }
                }
                Button(model.isWorking ? "流している…" : "2. 今を確かめる") {
                    model.check()
                }
                .disabled(model.isWorking || !model.isRemembering)
                LabeledContent("覚えた後に取れないのを見た", value: model.sawMissing ? "見た" : "まだ")
                Button("3. 選び直して比べる") {
                    model.pickPurpose = .repick
                }
                .disabled(model.isWorking || !model.isRemembering)
                Button("3. 選び直さずに比べる") {
                    model.compare(repicked: nil)
                }
                .disabled(model.isWorking || !model.isRemembering)
                if let error = model.lastError {
                    Text("止まった：\(error)")
                        .font(.footnote)
                        .foregroundColor(.red)
                }
            } header: {
                Text("手順")
            } footer: {
                Text("写真アプリで消す・「最近削除した項目」から戻す・非表示にする・非表示を戻す、のたびに、このアプリに戻って「今を確かめる」を押す。識別子の値は出さない（同じ・違うだけ）。覚えた写真はこの画面のメモリの上だけにあり、閉じると忘れる。写真ライブラリには書かない。")
            }
        }

        // MARK: 記録

        private var checksSection: some View {
            Section {
                if model.checks.isEmpty {
                    Text("まだ確かめていない").foregroundColor(.secondary)
                }
                ForEach(Array(model.checks.enumerated()), id: \.offset) { index, check in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(index + 1) 回目：覚えた写真は\(SkyLabIdentityProbePresentation.presenceTitle(check.presentNow))")
                            .font(.footnote.weight(.semibold))
                        ForEach(Array(SkyLabIdentityProbePresentation.historyLines(check.history).enumerated()), id: \.offset) { _, line in
                            Text(line).font(.footnote)
                        }
                    }
                }
            } header: {
                Text("今を確かめた記録")
            }
        }

        private var comparisonsSection: some View {
            Section {
                if model.comparisons.isEmpty {
                    Text("まだ比べていない").foregroundColor(.secondary)
                }
                ForEach(Array(model.comparisons.enumerated()), id: \.offset) { index, comparison in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(index + 1) 回目：\(SkyLabIdentityProbePresentation.verdictTitle(comparison.verdict))")
                            .font(.footnote.weight(.semibold))
                        Text(
                            "覚えた写真は\(SkyLabIdentityProbePresentation.presenceTitle(comparison.presentNow))・"
                                + (comparison.repicked ? "選び直した" : "選び直していない")
                        )
                        .font(.footnote)
                    }
                }
            } header: {
                Text("比べた記録")
            }
        }
    }

    // Release に入らないことを確かめる目印（タスク 3・1.21。決まりは SkyAlbumLabMarks の説明）
    extension SkyAlbumLabMarks {
        static let writeScreen = "SKYALBUMLAB-MARK-WRITESCREEN"
    }
#endif
