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
//  - 例外は「編集日時を測る」だけ：覚えた素材の識別子・編集日時・履歴の印を、この端末の UserDefaults に置く
//    （写真アプリで切り抜く間にアプリが落ちても続けられるように）。画面には枚数だけを出し、「忘れる」で消す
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

    /// 履歴の出方を測る手（この順に流す・判定の重さの直しの段 1）
    enum SkyHistoryProbeStep: Int, CaseIterable, Sendable {
        case readMaterial, create, addMost, waitOnly, addOne, removeOne

        var title: String {
            switch self {
            case .readMaterial: "1. 素材のアルバムを窓口で読む"
            case .create: "2. 測るアルバムを作る"
            case .addMost: "3. 1 枚残して加える（空のアルバムへ）"
            case .waitOnly: "4. 書かずに待つだけ（比べるため）"
            case .addOne: "5. 残りの 1 枚を加える"
            case .removeOne: "6. 1 枚外す"
            }
        }
    }

    /// 1 回の書き込みで、アルバムの写真の「更新」が履歴のどこに出たか（数だけ・識別子は持たない）
    ///
    /// アルバムのほかの写真の更新が、書き込みの窓の中だけに出るのか、直後の印の後にも出るのかを見分ける。
    /// 窓の中だけなら、窓の写真を広げれば判定し直しが減る。後にも出るなら、広げても減らない
    struct SkyWriteHistoryCount: Equatable, Sendable {
        /// 窓の中にだけ更新が出た写真（書いた写真・ほかの写真）
        let insideOnlyWritten: Int
        let insideOnlyOthers: Int
        /// 直後の印の後に更新が出た写真（窓の中にも出た写真を含む。書いた写真・ほかの写真）
        let afterWritten: Int
        let afterOthers: Int
        /// 窓の中とも後とも言えない写真。0 でなければ、窓の端が履歴の列に見つからなかった疑い
        let unplaced: Int

        /// 窓の写真を、書いた写真とアルバムの中身ぜんぶに広げた窓（測るためだけに作る。記録には残さない）
        static func widened(_ window: SkySelfWriteWindow, members: Set<SkyPhotoID>) -> SkySelfWriteWindow {
            SkySelfWriteWindow(before: window.before, after: window.after, ids: window.ids.union(members))
        }

        /// 数える
        /// - Parameters:
        ///   - window: 広げた窓（widened）
        ///   - written: 書いた写真
        ///   - fromBefore: 直前の印から、広げた窓を渡して読んだ差分
        ///   - fromAfter: 直後の印から、窓を渡さずに読んだ差分
        init(
            window: SkySelfWriteWindow,
            written: Set<SkyPhotoID>,
            fromBefore: SkyLibraryChanges,
            fromAfter: SkyLibraryChanges
        ) {
            // 測っている間に出た、関係の無い写真の更新は数えない
            let inside = fromBefore.updatedInsideSelfWrites.intersection(window.ids)
            let after = fromAfter.updated.intersection(window.ids)
            insideOnlyWritten = inside.intersection(written).count
            insideOnlyOthers = inside.subtracting(written).count
            afterWritten = after.intersection(written).count
            afterOthers = after.subtracting(written).count
            unplaced = fromBefore.updated.intersection(window.ids).subtracting(after).count
        }

        /// 画面に出す文
        var detail: String {
            "窓の中だけ: 書いた写真 \(insideOnlyWritten)・ほか \(insideOnlyOthers)／"
                + "直後の印の後: 書いた写真 \(afterWritten)・ほか \(afterOthers)／"
                + "どちらとも言えない: \(unplaced)"
        }
    }

    /// ある時点で読んだ、写真の編集日時（識別子と日時を持つので、画面には出さない）
    struct SkyPhotoDateReading: Codable, Equatable, Sendable {
        /// 読んだ写真。日時の無い写真も入る（「読めない」と「日時が無い」を分けるため）
        let found: Set<SkyPhotoID>
        let dates: [SkyPhotoID: Date]
    }

    /// 2 回の読みの間で、編集日時が変わったかを数える
    struct SkyPhotoDateCount: Equatable, Sendable {
        /// 編集日時が変わった写真（日時が付いた・無くなったも含む）
        let changed: Set<SkyPhotoID>
        /// 前と後の両方で読めた写真の数。これが足りないと「変わった 0 枚」は証拠にならない
        let readable: Int
        /// 前も後も日時が無い写真の数。比べていないのと同じなので、「変わらない」に紛れさせない
        let withoutDate: Int

        init(ids: Set<SkyPhotoID>, before: SkyPhotoDateReading, after: SkyPhotoDateReading) {
            let both = ids.intersection(before.found).intersection(after.found)
            readable = both.count
            withoutDate = both.filter { before.dates[$0] == nil && after.dates[$0] == nil }.count
            changed = both.filter { before.dates[$0] != after.dates[$0] }
        }
    }

    /// 切り抜きの前後で比べるために覚えておくもの（この端末の UserDefaults に置き、「忘れる」で消す）
    struct SkyPhotoDateMemory: Codable, Equatable, Sendable {
        struct Point: Codable, Equatable, Sendable {
            /// 履歴の印（SkyChangeToken の中身）
            let token: Data
            let reading: SkyPhotoDateReading
        }

        /// 最初に覚えた時点
        let first: Point
        /// 前回比べた時点（元に戻した後に、切り抜いた後の日時と比べるため）
        var last: Point

        private static let key = "debug.skyAlbumLab.photoDateMemory"

        static func load(from defaults: UserDefaults = .standard) -> SkyPhotoDateMemory? {
            defaults.data(forKey: key).flatMap { try? PropertyListDecoder().decode(SkyPhotoDateMemory.self, from: $0) }
        }

        func save(to defaults: UserDefaults = .standard) throws {
            try defaults.set(PropertyListEncoder().encode(self), forKey: Self.key)
        }

        static func forget(in defaults: UserDefaults = .standard) {
            defaults.removeObject(forKey: key)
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
        @Published private(set) var dateLines: [SkyGatewayProbeLine] = []
        /// 編集日時を覚えているか（アプリが落ちても残る）
        @Published private(set) var hasDateMemory = SkyPhotoDateMemory.load() != nil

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

        /// 履歴の出方を順に測る。最初の × で止める（1〜8 を通す回とは、どちらか 1 つだけ）
        func runHistory() {
            guard !isWorking, !hasRun else { return }
            isWorking = true
            Task {
                await runHistorySteps()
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

        /// 履歴の出方を測る手を順に流す。空のアルバムへまとめて加える手は、1 枚ずつの手と比べるために入れる
        private func runHistorySteps() async {
            var material: [SkyPhotoID] = []
            for step in SkyHistoryProbeStep.allCases {
                do {
                    let detail: String
                    switch step {
                    case .readMaterial:
                        let read = try await readMaterial()
                        guard read.ids.count >= 3 else {
                            throw SkyGatewayProbeStop(detail: "素材が \(read.ids.count) 枚（3 枚以上が要る）")
                        }
                        material = read.ids
                        detail = read.detail
                    case .create:
                        detail = try await create()
                    case .addMost:
                        detail = try await measure(Array(material.dropLast())) { try await self.albums.add($0, to: $1) }
                    case .waitOnly:
                        detail = try await measureWithoutWriting()
                    case .addOne:
                        detail = try await measure(Array(material.suffix(1))) { try await self.albums.add($0, to: $1) }
                    case .removeOne:
                        // 加えた 1 枚とは別の写真を外す（前の手の更新と混ざらないように）
                        detail = try await measure(Array(material.prefix(1))) { try await self.albums.remove($0, from: $1) }
                    }
                    lines.append(SkyGatewayProbeLine(id: step.rawValue, title: step.title, passed: true, detail: detail))
                } catch {
                    let detail = (error as? SkyGatewayProbeStop)?.detail ?? Self.describe(error)
                    lines.append(SkyGatewayProbeLine(id: step.rawValue, title: step.title, passed: false, detail: detail))
                    return
                }
            }
        }

        /// 1 回書いて、遅れて出る更新を待ってから、更新がどこに出たかを数える
        private func measure(
            _ ids: [SkyPhotoID],
            write: (_ ids: [SkyPhotoID], _ album: SkyAlbumID) async throws -> SkySelfWriteWindow
        ) async throws -> String {
            let album = try requireCreated()
            // 書く直前の中身（直しの案で窓に足す写真と同じ）
            let members = try await members(of: album)
            let targets = members.union(ids)
            let datesBefore = Self.readDates(of: targets)
            let window = try await SkyWriteHistoryCount.widened(write(ids, album), members: members)
            // 直後の印の後の更新は遅れて出るかもしれないので待つ。次の手の窓に混ぜないためでもある
            try await Task.sleep(nanoseconds: 5_000_000_000)
            let fromBefore = try await history.changes(since: window.before, selfWrites: [window])
            let fromAfter = try await history.changes(since: window.after, selfWrites: [])
            let count = SkyWriteHistoryCount(window: window, written: Set(ids), fromBefore: fromBefore, fromAfter: fromAfter)
            let dates = SkyPhotoDateCount(ids: targets, before: datesBefore, after: Self.readDates(of: targets))
            return "書く前の中身 \(members.count) 枚・書いた写真 \(ids.count) 枚。\(count.detail)／"
                + "編集日時が変わった: 書いた写真 \(dates.changed.intersection(ids).count)・"
                + "ほか \(dates.changed.subtracting(ids).count)（読めた \(dates.readable)/\(targets.count)・日時なし \(dates.withoutDate)）"
        }

        // MARK: 編集日時（写真アプリの切り抜きの前後）

        /// 素材の今の編集日時と、履歴の今の印を覚える。アルバムは作らない
        func rememberDates() {
            runDateStep("覚える") {
                let ids = try await Set(self.readMaterial().ids)
                // 印を先に読む（逆だと、間に入った編集が日時にだけ載り、履歴に無いように見えるため）
                let token = try await self.history.currentToken().archived
                let reading = Self.readDates(of: ids)
                let point = SkyPhotoDateMemory.Point(token: token, reading: reading)
                try SkyPhotoDateMemory(first: point, last: point).save()
                return "素材 \(ids.count) 枚・読めた \(reading.found.count)・日時なし \(reading.found.count - reading.dates.count)"
            }
        }

        /// 覚えた時点と前回の時点の、両方と比べる。日時が遅れて付くこともあるので、何度でも押せる
        func compareDates() {
            runDateStep("比べる") {
                guard var memory = SkyPhotoDateMemory.load() else {
                    throw SkyGatewayProbeStop(detail: "覚えた値が無い（先に「覚える」）")
                }
                let ids = memory.first.reading.found
                let sinceFirst = try await self.history.changes(since: SkyChangeToken(archived: memory.first.token), selfWrites: [])
                let sinceLast = try await self.history.changes(since: SkyChangeToken(archived: memory.last.token), selfWrites: [])
                let now = Self.readDates(of: ids)
                let detail = Self.dateDetail("覚えた時から", ids: ids, before: memory.first.reading, after: now, updated: sinceFirst.updated)
                    + "\n" + Self.dateDetail("前回から", ids: ids, before: memory.last.reading, after: now, updated: sinceLast.updated)
                memory.last = SkyPhotoDateMemory.Point(token: sinceLast.latestToken.archived, reading: now)
                try memory.save()
                return detail
            }
        }

        /// 覚えた値を端末から消す（測り終えたら押す）
        func forgetDates() {
            runDateStep("忘れる") {
                SkyPhotoDateMemory.forget()
                return "覚えた値を消した"
            }
        }

        private func runDateStep(_ title: String, _ step: @escaping @MainActor () async throws -> String) {
            guard !isWorking else { return }
            isWorking = true
            Task {
                let passed: Bool
                let detail: String
                do {
                    detail = try await step()
                    passed = true
                } catch {
                    detail = (error as? SkyGatewayProbeStop)?.detail ?? Self.describe(error)
                    passed = false
                }
                dateLines.append(SkyGatewayProbeLine(id: dateLines.count + 1, title: title, passed: passed, detail: detail))
                hasDateMemory = SkyPhotoDateMemory.load() != nil
                isWorking = false
            }
        }

        /// 直し方の決まり（履歴に更新が出て、日時も変わった写真だけを判定し直す）で拾える枚数も出す
        private static func dateDetail(
            _ label: String,
            ids: Set<SkyPhotoID>,
            before: SkyPhotoDateReading,
            after: SkyPhotoDateReading,
            updated: Set<SkyPhotoID>
        ) -> String {
            let count = SkyPhotoDateCount(ids: ids, before: before, after: after)
            return "\(label): 日時が変わった \(count.changed.count)・履歴に更新が出た \(updated.intersection(ids).count)・"
                + "両方 \(count.changed.intersection(updated).count)（読めた \(count.readable)/\(ids.count)・日時なし \(count.withoutDate)）"
        }

        /// 編集日時を読む。PHAsset は取ったときの写しなので、毎回取り直す
        private static func readDates(of ids: Set<SkyPhotoID>) -> SkyPhotoDateReading {
            var found: Set<SkyPhotoID> = []
            var dates: [SkyPhotoID: Date] = [:]
            PHAsset.fetchAssets(withLocalIdentifiers: ids.map(\.rawValue), options: nil).enumerateObjects { asset, _, _ in
                let id = SkyPhotoID(rawValue: asset.localIdentifier)
                found.insert(id)
                dates[id] = asset.modificationDate
            }
            return SkyPhotoDateReading(found: found, dates: dates)
        }

        /// 何も書かずに、書く手と同じだけ待って数える（比べるための手）
        ///
        /// ここで更新が出るなら、書く手の後に出た更新にも、OS が裏で出した分が混じっている疑いがある
        private func measureWithoutWriting() async throws -> String {
            let members = try await members(of: requireCreated())
            let start = try await history.currentToken()
            try await Task.sleep(nanoseconds: 5_000_000_000)
            let updated = try await history.changes(since: start, selfWrites: []).updated
            return "中身 \(members.count) 枚。待つ間に更新が出た写真 \(updated.intersection(members).count) 枚"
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
                    Button(model.isWorking ? "流している…" : "履歴の出方を測る") {
                        model.runHistory()
                    }
                    .disabled(model.isWorking || model.hasRun)
                } header: {
                    Text("書き込みの後の履歴")
                } footer: {
                    Text("結果は上の「確かめ」に出る。素材は 3 枚以上。どちらか 1 つだけ流せる（もう一度は画面を開き直す）。約 25 秒かかる。")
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

                Section {
                    // 覚え直すと最初の値を失うので、覚えている間は押せない（やり直すときは先に忘れる）
                    Button("編集日時を覚える") {
                        model.rememberDates()
                    }
                    .disabled(model.isWorking || model.hasDateMemory)
                    Button("覚えた値と比べる") {
                        model.compareDates()
                    }
                    .disabled(model.isWorking || !model.hasDateMemory)
                    Button("覚えた値を忘れる") {
                        model.forgetDates()
                    }
                    .disabled(model.isWorking || !model.hasDateMemory)
                    ForEach(model.dateLines) { line in
                        lineRow(line)
                    }
                } header: {
                    Text("編集日時を測る")
                } footer: {
                    Text("覚える → 写真アプリで素材の 1 枚を切り抜く → 比べる → 元に戻す → 比べる → 忘れる。アルバムは作らない。上の測りで作ったアルバムは、先に消しておく。")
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
