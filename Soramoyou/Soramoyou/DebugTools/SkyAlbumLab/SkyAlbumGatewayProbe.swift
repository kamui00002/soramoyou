//
//  SkyAlbumGatewayProbe.swift
//  Soramoyou
//
//  空写真の自動アルバムの、出荷版の PhotoKit の窓口を端末で確かめる画面 ⭐️
//  （Kiro sky-photo-auto-album タスク 8.5・8.4 の結果の行の持ち越し）
//
//  - 出荷版の窓口（SkyPhotoLibraryAssembly の組み立ての口）を、そのまま呼ぶ。試作の書き込みのコードは使わない
//  - 見ること：作った直後にアルバムを ID で読めるか（アプリの作ったアルバムが通常のアルバムの種類で返るか）・
//    名前で探して見つかるか・条件つきの中身の取り出し・加える・もう一度加えても重ならないか・外しても写真が残るか・
//    今の印が読めるか
//  - 手は決まった順に 1 つの「通す」で流し、最初の × で止める（端末を触る回を 1 回で済ませるため）
//  - 片付けは別のボタン。消すのは、この画面がこの回に作って持っているアルバムの ID だけ（名前では消さない）。
//    OS の確認の表示が出るので、断ったときのエラーのドメインと番号を出す（取り消しのドメインを見るため）
//  - 写真とアルバムの識別子・アルバムの名前・日時を出さない（出すのは○×・件数・はい/いいえ・ドメインと番号）。
//    共有・書き出しの口・print・計測は置かない。結果のファイルも書かない
//  - 入口は PoC の画面（SkyClassifierPoCView）の中の行だけ。全画面で出し、作ったアルバムを片付けるまで閉じられない
//  - ファイル全体を DEBUG だけにする（App Store に出す版には入らない）
//

#if DEBUG
    import Photos
    import SwiftUI

    // MARK: - 手と結果

    /// 確かめる手（この順に流す）
    enum SkyGatewayProbeStep: Int, CaseIterable, Sendable {
        case readMaterial, create, readRightAfter, findByTitle, add, addAgain, remove, readToken

        var title: String {
            switch self {
            case .readMaterial: "1. 素材のアルバムを窓口で読む"
            case .create: "2. 専用アルバムを窓口で作る"
            case .readRightAfter: "3. 作った直後に ID で読む"
            case .findByTitle: "4. 名前で探す"
            case .add: "5. 素材を加える"
            case .addAgain: "6. もう一度加える"
            case .remove: "7. 外す"
            case .readToken: "8. 今の印を読む"
            }
        }
    }

    /// 1 手の結果（○×と短い説明だけ。識別子・名前・日時は持たない）
    struct SkyGatewayProbeLine: Identifiable, Sendable {
        let id: Int
        let title: String
        let passed: Bool
        let detail: String
    }

    /// 確かめで止まった理由（画面に出す短い文だけを持つ）
    private struct SkyGatewayProbeStop: Error {
        let detail: String
    }

    // MARK: - 流れ

    @MainActor
    final class SkyAlbumGatewayProbeModel: ObservableObject {
        /// 素材のアルバムの名前（書き込みの試作と同じ素材を使う）
        let materialAlbumTitle = "書き込みの試作・素材"
        /// この画面が作るアルバムの名前（書き込みの試作のアルバムと分ける）
        let probeAlbumTitle = "窓口の確かめ・作ったアルバム"

        @Published private(set) var authorization: SkyLibraryAuthorization = .notDetermined
        @Published private(set) var lines: [SkyGatewayProbeLine] = []
        @Published private(set) var isWorking = false
        @Published private(set) var cleanUpLines: [SkyGatewayProbeLine] = []

        /// この回に作ったアルバム。消すのはこれだけ。画面を閉じると失うので、残っている間は閉じられない
        @Published private(set) var createdAlbum: SkyAlbumID?

        private let albums = SkyPhotoLibraryAssembly.liveAlbums()
        private let reader = SkyPhotoLibraryAssembly.liveReader()
        private let history = SkyPhotoLibraryAssembly.liveHistory()
        private let permission = PhotoKitSkyLibraryPermission()

        /// 通し終えたか、途中で止まったか
        var hasRun: Bool { !lines.isEmpty }

        func refreshAuthorization() {
            authorization = permission.currentStatus()
        }

        /// 1〜8 を順に流す。最初の × で止める
        func runAll() {
            guard !isWorking, !hasRun else { return }
            isWorking = true
            Task {
                await runSteps()
                isWorking = false
            }
        }

        /// この回に作ったアルバムだけを消す（OS の確認の表示が出る）
        func cleanUp() {
            guard !isWorking, let album = createdAlbum else { return }
            isWorking = true
            Task {
                await deleteCreatedAlbum(album)
                isWorking = false
            }
        }

        // MARK: 手

        private func runSteps() async {
            var material: [SkyPhotoID] = []
            var lastWindow: SkySelfWriteWindow?
            for step in SkyGatewayProbeStep.allCases {
                do {
                    let detail: String
                    switch step {
                    case .readMaterial:
                        let read = try await readMaterial()
                        material = read.ids
                        detail = read.detail
                    case .create:
                        detail = try await create()
                    case .readRightAfter:
                        detail = try await readRightAfter()
                    case .findByTitle:
                        detail = try await findByTitle()
                    case .add:
                        let (window, text) = try await add(material, again: false)
                        lastWindow = window
                        detail = text
                    case .addAgain:
                        let (window, text) = try await add(material, again: true)
                        lastWindow = window
                        detail = text
                    case .remove:
                        let (window, text) = try await remove(material)
                        lastWindow = window
                        detail = text
                    case .readToken:
                        detail = try await readToken(after: lastWindow)
                    }
                    record(step, passed: true, detail)
                } catch let stop as SkyGatewayProbeStop {
                    record(step, passed: false, stop.detail)
                    return
                } catch {
                    record(step, passed: false, Self.describe(error))
                    return
                }
            }
        }

        /// 素材のアルバムが 1 つだけあり、写真が入っていて、作るアルバムと同じ名前が残っていないこと
        private func readMaterial() async throws -> (ids: [SkyPhotoID], detail: String) {
            let found = try await albums.albums(titled: materialAlbumTitle)
            guard found.count == 1, let summary = found.first else {
                throw SkyGatewayProbeStop(detail: "素材のアルバムが \(found.count) 個（1 個でない）")
            }
            guard let snapshot = try await albums.album(id: summary.id) else {
                throw SkyGatewayProbeStop(detail: "名前で見つけた素材のアルバムを ID で読めない")
            }
            guard !snapshot.memberIDs.isEmpty else {
                throw SkyGatewayProbeStop(detail: "素材のアルバムに写真が無い")
            }
            let leftovers = try await albums.albums(titled: probeAlbumTitle)
            guard leftovers.isEmpty else {
                throw SkyGatewayProbeStop(detail: "作るアルバムと同じ名前が \(leftovers.count) 個残っている（写真アプリで先に消す）")
            }
            let countMatches = summary.photoCount == snapshot.memberIDs.count
            return (
                Array(snapshot.memberIDs),
                "素材 \(snapshot.memberIDs.count) 枚・名前で探した枚数と中身の枚数が同じ: \(Self.yesNo(countMatches))"
            )
        }

        private func create() async throws -> String {
            let id = try await albums.createAlbum(titled: probeAlbumTitle)
            createdAlbum = id
            return "作れた（ID を画面に持った）"
        }

        /// 8.4 の持ち越し①：アプリの作ったアルバムが、作った直後に ID で読めるか（通常のアルバムの種類で返るか）
        private func readRightAfter() async throws -> String {
            let album = try requireCreated()
            guard let snapshot = try await albums.album(id: album) else {
                throw SkyGatewayProbeStop(detail: "読めない（nil＝通常のアルバムの種類で返らない、か、まだ無い）")
            }
            return "読めた・名前が同じ: \(Self.yesNo(snapshot.title == probeAlbumTitle))・中身 \(snapshot.memberIDs.count) 枚"
        }

        private func findByTitle() async throws -> String {
            let album = try requireCreated()
            let found = try await albums.albums(titled: probeAlbumTitle)
            guard found.map(\.id) == [album] else {
                throw SkyGatewayProbeStop(detail: "見つかった数 \(found.count)・作った ID と同じ: \(Self.yesNo(found.contains { $0.id == album }))")
            }
            return "1 個見つかり、作った ID と同じ"
        }

        private func add(_ material: [SkyPhotoID], again: Bool) async throws -> (SkySelfWriteWindow, String) {
            let album = try requireCreated()
            let window = try await albums.add(material, to: album)
            let members = try await members(of: album)
            guard members == Set(material) else {
                throw SkyGatewayProbeStop(detail: "中身 \(members.count) 枚（素材 \(material.count) 枚と同じでない）")
            }
            let moved = window.before != window.after
            let note = again ? "（重ならない）" : ""
            return (window, "中身 \(members.count) 枚\(note)・印が前後で変わった: \(Self.yesNo(moved))")
        }

        private func remove(_ material: [SkyPhotoID]) async throws -> (SkySelfWriteWindow, String) {
            let album = try requireCreated()
            let window = try await albums.remove(material, from: album)
            let members = try await members(of: album)
            guard members.isEmpty else {
                throw SkyGatewayProbeStop(detail: "外した後も中身 \(members.count) 枚")
            }
            // 外すだけで、写真ライブラリには残っていること（9.3）
            let remaining = try await reader.existingIDs(among: Set(material))
            guard remaining == Set(material) else {
                throw SkyGatewayProbeStop(detail: "写真ライブラリに残っている素材 \(remaining.count) 枚（\(material.count) 枚でない）")
            }
            return (window, "中身 0 枚・素材は写真ライブラリに \(remaining.count) 枚残っている・印が前後で変わった: \(Self.yesNo(window.before != window.after))")
        }

        private func readToken(after window: SkySelfWriteWindow?) async throws -> String {
            let token = try await history.currentToken()
            let sameAsLast = window.map { $0.after == token }
            return "読めた・最後の窓の直後の印と同じ: \(sameAsLast.map(Self.yesNo) ?? "比べる窓が無い")"
        }

        // MARK: 片付け

        /// この回に作ったアルバムだけを、ID で取り出して消す（名前では探さない）
        private func deleteCreatedAlbum(_ album: SkyAlbumID) async {
            let line = cleanUpLines.count + 1
            guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [album.rawValue], options: nil).firstObject else {
                cleanUpLines.append(SkyGatewayProbeLine(id: line, title: "片付け", passed: false, detail: "ID で見つからない（写真アプリで確かめる）"))
                return
            }
            guard collection.canPerform(.delete) else {
                cleanUpLines.append(SkyGatewayProbeLine(id: line, title: "片付け", passed: false, detail: "消せない種類のアルバム"))
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    // アルバムだけを消す（中の写真は消えない）。この回に作ったアルバムの ID で取り出したものだけ
                    PHAssetCollectionChangeRequest.deleteAssetCollections([collection] as NSArray)
                }
            } catch {
                // 断ったときは、エラーのドメインと番号だけを出す（7.1 の持ち越し：取り消しがどのドメインで返るか）
                cleanUpLines.append(SkyGatewayProbeLine(id: line, title: "片付け", passed: false, detail: Self.describe(error)))
                return
            }
            // 消えたことを、出荷版の窓口で ID で読んで確かめる（読めないエラーを「消えた」にしない）
            let stillThere: SkyAlbumSnapshot?
            do {
                stillThere = try await albums.album(id: album)
            } catch {
                cleanUpLines.append(SkyGatewayProbeLine(
                    id: line,
                    title: "片付け",
                    passed: false,
                    detail: "消した後の読み直しが失敗: \(Self.describe(error))（写真アプリで確かめる）"
                ))
                return
            }
            if stillThere == nil { createdAlbum = nil }
            cleanUpLines.append(SkyGatewayProbeLine(
                id: line,
                title: "片付け",
                passed: stillThere == nil,
                detail: stillThere == nil ? "消した（窓口で ID で読んで無いことを確かめた）" : "消したのに ID で読める"
            ))
        }

        // MARK: 道具

        private func requireCreated() throws -> SkyAlbumID {
            guard let album = createdAlbum else { throw SkyGatewayProbeStop(detail: "作ったアルバムの ID が無い") }
            return album
        }

        private func members(of album: SkyAlbumID) async throws -> Set<SkyPhotoID> {
            guard let snapshot = try await albums.album(id: album) else {
                throw SkyGatewayProbeStop(detail: "作ったアルバムを ID で読めない")
            }
            return snapshot.memberIDs
        }

        private func record(_ step: SkyGatewayProbeStep, passed: Bool, _ detail: String) {
            lines.append(SkyGatewayProbeLine(id: step.rawValue, title: step.title, passed: passed, detail: detail))
        }

        private static func yesNo(_ value: Bool) -> String {
            value ? "はい" : "いいえ"
        }

        /// エラーを短い文にする（識別子・名前・説明の文は出さない）
        private static func describe(_ error: Error) -> String {
            if let feature = error as? SkyAlbumError {
                return "本機能のエラー: \(feature)"
            }
            let ns = error as NSError
            let domain = switch ns.domain {
            case PHPhotosErrorDomain: "PhotoKit"
            case NSCocoaErrorDomain: "Cocoa"
            default: "ほか"
            }
            return "ドメイン \(domain)・番号 \(ns.code)"
        }
    }

    // MARK: - 画面

    struct SkyAlbumGatewayProbeView: View {
        @StateObject private var model = SkyAlbumGatewayProbeModel()
        @Environment(\.scenePhase) private var scenePhase
        /// 全画面を閉じる（出された側のこの画面で宣言する）
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            List {
                Section {
                    LabeledContent("全写真の許可", value: SkyLabPoCPresentation.authorizationTitle(model.authorization))
                    LabeledContent("素材のアルバム", value: model.materialAlbumTitle)
                    LabeledContent("作るアルバム", value: model.probeAlbumTitle)
                } header: {
                    Text("写真ライブラリ")
                } footer: {
                    Text("出荷版の窓口をそのまま呼ぶ。全写真の許可が無いと、どの手も写真ライブラリに触らずに止まる。")
                }

                Section {
                    Button(model.isWorking ? "流している…" : "1〜8 を通す") {
                        model.runAll()
                    }
                    .disabled(model.isWorking || model.hasRun)
                    ForEach(model.lines) { line in
                        lineRow(line)
                    }
                } header: {
                    Text("確かめ")
                } footer: {
                    Text("最初の × で止まる。通すのは 1 回だけ（もう一度は画面を開き直す）。")
                }

                Section {
                    Button("作ったアルバムを消す") {
                        model.cleanUp()
                    }
                    .disabled(model.isWorking || model.createdAlbum == nil)
                    ForEach(model.cleanUpLines) { line in
                        lineRow(line)
                    }
                } header: {
                    Text("片付け")
                } footer: {
                    Text("消すのは、この画面が作ったアルバムだけ。OS の確認が出る。断ったときは、エラーのドメインと番号が出る。")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("窓口の確かめ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // 作ったアルバムを消すまでと、手が走っている間は閉じられない（ID を失うため）
                    Button("閉じる") {
                        dismiss()
                    }
                    .disabled(model.createdAlbum != nil || model.isWorking)
                }
            }
            .onAppear {
                model.refreshAuthorization()
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active { model.refreshAuthorization() }
            }
        }

        private func lineRow(_ line: SkyGatewayProbeLine) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(line.passed ? "○" : "×") \(line.title)")
                Text(line.detail)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // Release に入らないことを確かめる目印（タスク 8.5・1.21。決まりは SkyAlbumLabMarks の説明）
    extension SkyAlbumLabMarks {
        static let gatewayProbe = "SKYALBUMLAB-MARK-GATEWAYPROBE"
    }
#endif
