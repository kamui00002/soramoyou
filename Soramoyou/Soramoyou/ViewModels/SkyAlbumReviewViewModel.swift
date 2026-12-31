//
//  SkyAlbumReviewViewModel.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの候補の確認の画面の状態（Kiro sky-photo-auto-album タスク15.6・要件7.1〜7.4・7.8・7.11、
//  タスク15.7・要件7.5〜7.7・8.6・8.7・8.18〜8.20）
//
//  - 画面に出すものは 3 つ：読み込み中・一覧（空の候補と保留の写真・それぞれの今の選択）・読めない（理由）
//  - 開いたら係の reviewCandidates で読む（open は 1 回だけ。確定が失敗・何もしなかったときは読み直す＝タスク15.7）。
//    画面は入るたびに ViewModel を作り直すので、
//    閉じて開き直すと、記録の今の選択が出る（7.8）。並びはスキャンと同じ読み（新しい順）で、ライブラリに無い写真は出ない（係が決める・
//    2026-12-06 の問2 で利用者が決めた）
//  - 空の「入れない」＝外した、保留の「入れる」＝採った、「元に戻す」＝未決。押したら表示をすぐ変え、係の recordReviewChoice で
//    その 1 枚を書く（押すたびに書く・問1 で利用者が決めた）。前に押した書き込みが終わってから次を書く（押した順に書く）。
//    書くときは係を強く持つ（画面を閉じても、押した分は書き終える）
//  - 係が「何もしなかった」「書けなかった」と返したら、その写真で最後に押した手の結果のときだけ、表示を記録の値（読んだ値か、
//    最後に書けた値）に戻す（黙って捨てた選択を画面に残さない）。書けなかったら、その理由（writeFailure）も持つ（画面が上に文を出す）。
//    押すたびに理由を下ろす。書けないと係は storeUnavailable になり、最初の画面の入口が消えて、この画面は戻される見込み
//    （相談役の指摘で決めた・テストでは流れない）
//  - 区画と選択から、見た目とボタンを決める表（cell・6 マス）は入出力の無い関数にする（表のテストと陽性対照で確かめるため）。
//    規則の applyPlan と同じ決め方：空は外したときだけ「外した」見た目（薄く）と「元に戻す」、ほか（未決・採った）は「入れない」。
//    保留は採ったときだけ「採った」見た目（印）と「元に戻す」、ほか（未決・外した）は「入れる」
//    （判定し直しても選択は残るので、空の採った・保留の外したも来る・R6）
//  - 縮小画像は係の thumbnail をそのまま呼ぶ（持つのは画面の 1 枚ごとの状態だけ。見えなくなったら手放す・7.11）
//  - 確定（タスク15.7）：画面の下にいつも、入れる枚数とアルバムの名前の文と「「写真」アプリのアルバムに入れる」を出す（confirmBar）。
//    入れる枚数は 6 マスの表の見た目から数える（空は薄くない、保留は印つき）。0 枚なら帯を出さない（問1 で利用者が決めた）。
//    押したら、前に押した書き込みを待ってから、待った後の画面の選択（全部の写真）を係の apply に渡す。確定の間は、確定と選択の
//    ボタンを受けない（二度押しで 2 回渡さない）
//  - 確定の結果は SkyApplyVerdict.of で分ける（係と同じ関数）。成功なら閉じる印（finished）を立てる（一覧は読み直さない。画面は閉じ、
//    最初の画面が係の結果の覚えから結果の文を出す＝問3 で利用者が決めた）。失敗なら入らなかった枚数と理由（applyFailure）を持って
//    一覧を読み直し、帯のボタンを「もう一度アルバムに入れる」に替える（自動ではやり直さない・8.19）。同じ名前のアルバムがあれば
//    一覧（albumChoices）を持つ（画面が下から出る画面で選ばせる＝問2）。計画の前で止まった失敗の枚数は、押したときの画面の枚数
//  - 記録の失敗・記録のアルバムが消えたなどで係の表示が替わると、最初の画面の入口が消えて、この画面は戻される見込み（テストでは流れない）
//  - アルバムの名前（albumName）は作ったときに 1 回だけ決める（係の今の名前、無ければ設定の名前。購読しない）
//  - 本番の係（SkyAlbumCoordinator.shared）に触るのは、引数なしの init の中だけ（画面は @StateObject の autoclosure でこの init を
//    呼ぶので、件数の画面を描いただけでは係に触らない。最初の画面と同じ形）
//

import Combine
import Foundation
import UIKit

/// 空写真の自動アルバムの候補の確認の画面の状態（タスク15.6）
@MainActor
final class SkyAlbumReviewViewModel: ObservableObject {
    // MARK: - Types

    /// 候補の区画
    enum Section: Equatable, CaseIterable {
        /// 空（外さなければ入る）
        case sky
        /// 保留（採ったときだけ入る）
        case hold
    }

    /// 一覧の 1 枚（写真と、画面の今の選択）
    struct Candidate: Equatable, Identifiable {
        /// 写真
        let id: SkyPhotoID
        /// 今の選択（押した直後は、書き終える前の値）
        var choice: SkyReviewChoice
    }

    /// 画面に出すもの
    enum Display: Equatable {
        /// 読み込み中（開いたときの読みがまだ終わっていない）
        case loading
        /// 一覧（空の候補と保留の写真。どちらも新しい順）
        case list(sky: [Candidate], hold: [Candidate])
        /// 読めない（nil は何もしなかった＝スキャン中・OFF。エラーは読めなかった理由）
        case unavailable(SkyAlbumError?)
    }

    /// 1 枚の見た目
    enum CellLook: Equatable {
        /// 普通
        case plain
        /// 薄く（外した空＝アルバムに入れない）
        case dimmed
        /// 印つき（採った保留＝アルバムに入れる）
        case marked
    }

    /// 1 枚のボタン
    enum CellAction: Equatable {
        /// 「入れない」（空を外す）
        case drop
        /// 「入れる」（保留を採る）
        case adopt
        /// 「元に戻す」（未決にする）
        case undo
    }

    /// 1 枚の見た目とボタン（6 マスの表の 1 マス）
    struct Cell: Equatable {
        let look: CellLook
        let action: CellAction
    }

    /// 確定の失敗（タスク15.7。画面が一覧の上に文を出す）
    struct ApplyFailure: Equatable {
        /// 入らなかった写真の数（渡して止まったら SkyApplyVerdict の notAdded、計画の前で止まったら押したときの画面の枚数）
        let count: Int
        /// 止まった理由
        let reason: SkyAlbumError
    }

    /// 画面の下の帯（タスク15.7・要件7.7。文は confirmAddSummary に count とアルバムの名前を入れる）
    struct ConfirmBar: Equatable {
        /// 入れる写真の数
        let count: Int
        /// ボタンの文（confirmAddButton か、失敗の後は retryAddButton）
        let button: SkyAlbumCopy.Key
        /// 押せるか（確定の間は押せない）
        let enabled: Bool
    }

    /// 失敗の文の 1 行（タスク15.7。画面はこの順に並べる）
    enum FailureLine: Hashable {
        /// 名前も数も含まない文（SkyAlbumCopy.text(_ key:)）
        case text(SkyAlbumCopy.Key)
        /// 数を 1 つ含む文（SkyAlbumCopy.text(_:count:)）
        case countText(SkyAlbumCopy.CountKey, Int)
    }

    // MARK: - Properties

    /// 今出すもの
    @Published private(set) var display: Display = .loading

    /// 書けなかった理由（画面が上に文を出す。nil なら出さない）。押すたびに下ろす
    @Published private(set) var writeFailure: SkyAlbumError?

    /// 確定の失敗（タスク15.7。nil なら出さない）。次の確定・アルバムの選択で下ろす（選択のボタンでは下ろさない）
    @Published private(set) var applyFailure: ApplyFailure?

    /// 同じ名前のアルバムの一覧（タスク15.7。nil でなければ画面が下から出る画面で選ばせる・問2）
    @Published private(set) var albumChoices: [SkyAlbumSummary]?

    /// 確定の間か（押してから係が返るまで。確定と選択のボタンを受けない・タスク15.7）
    @Published private(set) var isConfirming = false

    /// 確定が成功したか（立ったら画面が自分で閉じる・タスク15.7・問3）
    @Published private(set) var finished = false

    /// 帯の文に渡すアルバムの名前（作ったときに 1 回だけ決める・タスク15.7。係の今の名前、無ければ設定の名前）
    let albumName: String

    /// 本機能の係
    private let coordinator: SkyAlbumCoordinator
    /// 走っている確定の Task（確定の間の 2 回目の確定・選択は、これを返すだけにする・タスク15.7）
    private var confirmTask: Task<Void, Never>?
    /// 開いたときの読みの Task（2 回目の open は、これを返すだけにする）
    private var openTask: Task<Void, Never>?
    /// 最後に押した書き込みの Task（次に押した書き込みは、これが終わってから書く）
    private var lastWrite: Task<Void, Never>?
    /// 記録の値として分かっている選択（読んだ値と、書けた値）。何もしなかった・書けなかったときに戻す先
    private var confirmed: [SkyPhotoID: SkyReviewChoice] = [:]
    /// 写真ごとの、最後に押した手の番号（古い手の結果で、新しい手の表示を戻さないため）
    private var latestPress: [SkyPhotoID: Int] = [:]
    /// 押した手の通し番号
    private var pressCount = 0
    /// 確定が前の書き込みを待つ間に、書けなかった・何もしなかったせいで、画面の選択が記録の値に戻ったか
    private var revertedWhileConfirming = false

    // MARK: - Init

    /// 本番の係と、今の端末の設定の決まった名前で作る（画面が @StateObject の autoclosure で呼ぶ）
    convenience init() {
        self.init(coordinator: .shared, configuredAlbumTitle: SkyAlbumConfiguration.current.albumTitle)
    }

    /// 係と設定の決まった名前で作る（係の口は呼ばない。読むのは open から。作るときに読むのは係の今の名前だけ）
    ///
    /// 名前は最初の画面と同じ決め方（decideAlbumName）で 1 回だけ決め、購読しない（この画面に入る前に、最初の画面を開いたときの読みで
    /// 係が名前を読んでいる。名前が変わるのは確定の中だけで、成功したらこの画面は閉じる。同じ名前を選んだ回も名前は同じ）
    /// - Parameters:
    ///   - coordinator: 本機能の係（テストは偽物の部品で組んだ係を渡す）
    ///   - configuredAlbumTitle: 設定の決まった名前
    init(coordinator: SkyAlbumCoordinator, configuredAlbumTitle: String) {
        self.coordinator = coordinator
        albumName = SkyAlbumHomeViewModel.decideAlbumName(current: coordinator.albumTitle, configured: configuredAlbumTitle)
    }

    // MARK: - 操作

    /// 画面を開いた（onAppear から呼ぶ）。係の reviewCandidates を 1 回だけ呼び、一覧か読めない文を出す
    ///
    /// 2 回目からは、1 回目の Task を返すだけで、係を呼ばない
    /// - Returns: 読みの終わりを待つ Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func open() -> Task<Void, Never> {
        if let openTask {
            return openTask
        }
        let coordinator = coordinator
        let task = Task { [weak self] in
            let outcome = await coordinator.reviewCandidates()
            self?.show(outcome)
        }
        openTask = task
        return task
    }

    /// 空の「入れない」（要件7.2）。外したにして書く
    /// - Parameter id: 写真
    /// - Returns: 書き終わりを待つ Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func drop(_ id: SkyPhotoID) -> Task<Void, Never> {
        press(.dropped, for: id)
    }

    /// 保留の「入れる」（要件7.3）。採ったにして書く
    /// - Parameter id: 写真
    /// - Returns: 書き終わりを待つ Task
    @discardableResult
    func adopt(_ id: SkyPhotoID) -> Task<Void, Never> {
        press(.adopted, for: id)
    }

    /// 「元に戻す」（要件7.4）。未決にして書く
    /// - Parameter id: 写真
    /// - Returns: 書き終わりを待つ Task
    @discardableResult
    func undo(_ id: SkyPhotoID) -> Task<Void, Never> {
        press(.undecided, for: id)
    }

    /// 追加を確定する（要件7.5・7.6・7.9・タスク15.7。下の帯のボタン）
    ///
    /// - 確定の間なら、走っている Task を返すだけ（二度押しで 2 回渡さない）。一覧でない・入れる写真が 0 枚なら何もしない
    /// - 印を立て、確定の失敗と書けなかった理由を下ろしてから、前に押した書き込み（呼んだときの最後の 1 つ）を待ち、
    ///   待った後の画面の選択（全部の写真）を係の apply に渡す。結果は SkyApplyVerdict.of で分ける（成功なら閉じる印、
    ///   失敗なら入らなかった枚数と理由を持って読み直す、どちらでもなければ読み直す）
    /// - Returns: 確定の終わり（読み直しまで）を待つ Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func confirm() -> Task<Void, Never> {
        startConfirm(albumChoice: nil)
    }

    /// 同じ名前のアルバムから選んだ（要件8.6・8.7・タスク15.7）。一覧を下ろし（下から出る画面が閉じる）、選択を付けて確定と同じ流れで渡す
    /// - Parameter choice: 今あるアルバムを使う（ID）か、新しく作るか
    /// - Returns: 確定の終わりを待つ Task（確定の間なら、走っている Task）
    @discardableResult
    func chooseAlbum(_ choice: SkyAlbumChoice) -> Task<Void, Never> {
        if let confirmTask {
            return confirmTask
        }
        // 一覧を出していなければ受けない（閉じかけのシートの 2 回目のタップで、もう一度渡さないため）
        guard albumChoices != nil else {
            return Task {}
        }
        albumChoices = nil
        return startConfirm(albumChoice: choice)
    }

    /// 同じ名前のアルバムを選ばずに閉じた（下へ引いた・タスク15.7）。一覧を下ろすだけ（何も渡さない）
    func dismissAlbumChoice() {
        albumChoices = nil
    }

    /// 縮小画像を取り出す（要件7.1・7.11。係の thumbnail をそのまま呼ぶ。持つのは画面）
    /// - Parameters:
    ///   - id: 写真
    ///   - pixelSize: 欲しい大きさ（ピクセル）
    /// - Returns: 縮小画像（取り出せなければ nil）
    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        await coordinator.thumbnail(for: id, pixelSize: pixelSize)
    }

    // MARK: - 決め方（入出力の無い関数）

    /// VoiceOver で読む、区画の写真の呼び名（SkyAlbumCopy.photoLabel の頭・2026-12-27 に利用者が承認した言い方）
    /// - Parameter section: 区画
    /// - Returns: 空は「空の写真」、保留は「保留の写真」
    static func photoName(of section: Section) -> SkyAlbumCopy.Key {
        switch section {
        case .sky:
            .skyPhotoName
        case .hold:
            .holdPhotoName
        }
    }

    /// 区画と選択から、1 枚の見た目とボタンを決める（6 マスの表・規則の applyPlan と同じ決め方）
    /// - Parameters:
    ///   - section: 区画
    ///   - choice: 今の選択
    /// - Returns: 見た目とボタン
    static func cell(_ section: Section, _ choice: SkyReviewChoice) -> Cell {
        // default を書かない（区画か選択が増えたら、ここが組めなくなる）
        switch (section, choice) {
        case (.sky, .dropped):
            // 外した空はアルバムに入らない（除外になる）
            Cell(look: .dimmed, action: .undo)
        case (.sky, .undecided), (.sky, .adopted):
            // 空は外さなければ入る（採ったも未決と同じ）
            Cell(look: .plain, action: .drop)
        case (.hold, .adopted):
            // 採った保留は入る
            Cell(look: .marked, action: .undo)
        case (.hold, .undecided), (.hold, .dropped):
            // 保留は採らなければ入らない（外したも未決と同じ）
            Cell(look: .plain, action: .adopt)
        }
    }

    /// 入れる写真の数（タスク15.7）。6 マスの表の見た目から数える（空は薄くない枚数、保留は印つきの枚数。入る・入らないの
    /// 決め方を 2 か所に書かないため。空の採ったは入り、保留の外したは入らない）
    /// - Parameters:
    ///   - sky: 空の区画の一覧
    ///   - hold: 保留の区画の一覧
    /// - Returns: 入れる写真の数
    static func addCount(sky: [Candidate], hold: [Candidate]) -> Int {
        let skyCount = sky.filter { cell(.sky, $0.choice).look != .dimmed }.count
        let holdCount = hold.filter { cell(.hold, $0.choice).look == .marked }.count
        return skyCount + holdCount
    }

    /// 画面の下の帯を決める（タスク15.7・要件7.7）
    ///
    /// 一覧で、入れる写真が 1 枚以上のときだけ出す（0 枚なら出さない＝問1 で利用者が決めた）。ボタンは失敗の後なら
    /// 「もう一度アルバムに入れる」、ほかは「「写真」アプリのアルバムに入れる」。確定の間は押せない
    /// - Parameters:
    ///   - display: 今出すもの
    ///   - failed: 確定の失敗を持っているか
    ///   - confirming: 確定の間か
    /// - Returns: 帯（出さないなら nil）
    static func confirmBar(_ display: Display, failed: Bool, confirming: Bool) -> ConfirmBar? {
        guard case let .list(sky, hold) = display else {
            return nil
        }
        let count = addCount(sky: sky, hold: hold)
        guard count >= 1 else {
            return nil
        }
        return ConfirmBar(count: count, button: failed ? .retryAddButton : .confirmAddButton, enabled: !confirming)
    }

    /// 確定の失敗の文を決める（タスク15.7・要件8.18。画面はこの順に並べる）
    ///
    /// アルバムを作れなかったときだけ、先頭に題（createFailedTitle）。次に入らなかった枚数の文。最後に理由の文（文言の errorKey。
    /// 取り消しは文が無いので出さない）
    /// - Parameter failure: 確定の失敗
    /// - Returns: 並べる行
    static func failureLines(_ failure: ApplyFailure) -> [FailureLine] {
        var lines: [FailureLine] = []
        if case .createFailed = failure.reason {
            lines.append(.text(.createFailedTitle))
        }
        lines.append(.countText(.addFailedCount, failure.count))
        if let key = SkyAlbumCopy.errorKey(failure.reason) {
            lines.append(.text(key))
        }
        return lines
    }

    /// 今の帯（confirmBar に今の持ち物を渡すだけ・タスク15.7）
    var confirmBar: ConfirmBar? {
        Self.confirmBar(display, failed: applyFailure != nil, confirming: isConfirming)
    }

    // MARK: - Private Methods

    /// 確定を始める（confirm と chooseAlbum の共通の流れ・タスク15.7）
    /// - Parameter albumChoice: 同じ名前のアルバムから選んだ結果（確定のボタンからは nil）
    /// - Returns: 確定の終わりを待つ Task
    private func startConfirm(albumChoice: SkyAlbumChoice?) -> Task<Void, Never> {
        // 確定の間：走っている Task を返すだけ（二度押しで 2 回渡さない）
        if let confirmTask {
            return confirmTask
        }
        // 成功した後は受けない（画面が閉じるまでの間に押されても、もう一度渡さないため）
        guard !finished, case let .list(sky, hold) = display, Self.addCount(sky: sky, hold: hold) >= 1 else {
            return Task {}
        }
        isConfirming = true
        revertedWhileConfirming = false
        applyFailure = nil
        writeFailure = nil
        // 前の書き込みは、呼んだときに掴む（press と同じ。確定の間は選択のボタンを受けないので、後ろに並ぶ書き込みは無い）
        let previous = lastWrite
        // 自分も強く持つ（押した確定は、閉じても渡し終える。選択は待った後の表示から写すので自分が要る。
        // 終われば confirmTask を下ろすので、持ち合いは残らない）
        let task = Task { [self] in
            await previous?.value
            await deliver(albumChoice: albumChoice)
        }
        confirmTask = task
        return task
    }

    /// 待った後の画面の選択を係に渡し、結果を写す（タスク15.7）
    /// - Parameter albumChoice: 同じ名前のアルバムから選んだ結果
    private func deliver(albumChoice: SkyAlbumChoice?) async {
        // 待つ間に表示が記録の値に戻っていたら渡さない。利用者が見て確定した選択と違い、「入れない」を押した写真まで入るため。
        // 書けなかったときは理由の文がもう出ている。何もしなかったときは理由が無いので、読み直して今の一覧を見せる
        guard !revertedWhileConfirming else {
            endConfirming()
            if writeFailure == nil {
                await reload()
            }
            return
        }
        // 外した空だけでは確定しない（問1）
        guard case let .list(sky, hold) = display else {
            endConfirming()
            return
        }
        let count = Self.addCount(sky: sky, hold: hold)
        guard count >= 1 else {
            endConfirming()
            return
        }
        var choices: [SkyPhotoID: SkyReviewChoice] = [:]
        for candidate in sky + hold {
            choices[candidate.id] = candidate.choice
        }
        // 出している写真と、そのうち保留の区画の写真も渡す（開いている間に差分スキャンが空と判定した写真を、
        // 見せないまま・「入れる」を押していないまま加えないため・要件7.5・タスク20.1）
        let outcome = await coordinator.apply(
            choices, shown: Set(choices.keys), shownAsHold: Set(hold.map(\.id)), albumChoice: albumChoice
        )
        // 印を下ろしてから結果を写す
        endConfirming()
        await receive(outcome, count: count)
    }

    /// 確定の間の印を下ろす
    private func endConfirming() {
        isConfirming = false
        confirmTask = nil
    }

    /// 確定の結果を写す（タスク15.7。どの道が来るかは案の「結果→表示の表」）
    /// - Parameters:
    ///   - outcome: 係の返り値
    ///   - count: 渡したときの画面の入れる枚数（計画の前で止まった失敗の枚数に使う）
    private func receive(_ outcome: SkyApplyOutcome, count: Int) async {
        switch outcome {
        case let .needsAlbumChoice(list):
            // 同じ名前のアルバムがある：一覧を持つ（選んだ ID が無かった回は、新しい一覧で出し直す）
            albumChoices = list
        case let .applied(result, attempted):
            switch SkyApplyVerdict.of(result, attempted: attempted) {
            case .added:
                // 成功：閉じる印を立てる（一覧は読み直さない。画面は閉じ、最初の画面が結果の文を出す）
                finished = true
            case let .failed(notAdded, reason):
                applyFailure = ApplyFailure(count: notAdded, reason: reason)
                await reload()
            case .nothing:
                await reload()
            }
        case .notApplied(nil):
            // 何もしなかった（スキャン中・OFF・加える写真も除外も無い など）：読み直すだけ
            await reload()
        case let .notApplied(error?):
            // 計画の前で止まった：何も入っていないので、渡したときの画面の枚数がそのまま入らなかった枚数
            applyFailure = ApplyFailure(count: count, reason: error)
            await reload()
        }
    }

    /// 一覧を読み直す（開いたときと同じ写し方。記録の値も覚え直す・タスク15.7）
    private func reload() async {
        await show(coordinator.reviewCandidates())
    }

    /// 読んだ結果を出す（読めたら、記録の値を覚える）
    private func show(_ outcome: SkyReviewReadOutcome) {
        switch outcome {
        case let .read(sky, hold):
            for candidate in sky + hold {
                confirmed[candidate.id] = candidate.choice
            }
            display = .list(sky: sky.map(Self.candidate), hold: hold.map(Self.candidate))
        case let .notRead(error):
            display = .unavailable(error)
        }
    }

    /// 1 枚の選択を押した（表示をすぐ変え、前の書き込みの後に係で書く）
    /// - Parameters:
    ///   - choice: 押した選択
    ///   - id: 写真
    /// - Returns: 書き終わりを待つ Task（確定の間・一覧に無い写真なら、何もしない Task）
    private func press(_ choice: SkyReviewChoice, for id: SkyPhotoID) -> Task<Void, Never> {
        // 確定の間は受けない（渡す選択が、押した後で変わらないように・タスク15.7）
        guard !isConfirming, contains(id) else {
            return Task {}
        }
        writeFailure = nil
        pressCount += 1
        let number = pressCount
        latestPress[id] = number
        set(choice, for: id)
        let previous = lastWrite
        // 係は強く持ち、自分は弱く持つ（閉じても書き終え、結果を写す先が無ければ写さない）
        let coordinator = coordinator
        // 「入れない」は、書き終わりを待たずに、押したその場で係に知らせる。続けて押した 2 枚目からは前の書き込みを待つので、
        // その間に差分スキャンの自動追加が先に入れてしまうため
        if choice == .dropped {
            coordinator.beginDropping(id)
        }
        let task = Task { [weak self] in
            await previous?.value
            let outcome = await coordinator.recordReviewChoice(choice, for: id)
            if choice == .dropped {
                coordinator.endDropping(id)
            }
            self?.settle(outcome, choice: choice, for: id, press: number)
        }
        lastWrite = task
        return task
    }

    /// 書いた結果を写す（書けたら記録の値を覚え、最後に押した手の結果なら、表示を記録の値に合わせる）
    /// - Parameters:
    ///   - outcome: 係の返り値
    ///   - choice: 押した選択
    ///   - id: 写真
    ///   - press: 押した手の番号
    private func settle(_ outcome: SkyReviewChoiceOutcome, choice: SkyReviewChoice, for id: SkyPhotoID, press: Int) {
        switch outcome {
        case .recorded:
            confirmed[id] = choice
        case .skipped:
            break
        case let .failed(error):
            writeFailure = error
        }
        // 後に押した手が待っているなら、その手の結果で合わせる（ここで戻すと、新しい手の表示を消す）
        guard latestPress[id] == press, let value = confirmed[id] else {
            return
        }
        if isConfirming, value != choice {
            revertedWhileConfirming = true
        }
        set(value, for: id)
    }

    /// 一覧の 1 枚の選択を差し替える（一覧でなければ何もしない）
    private func set(_ choice: SkyReviewChoice, for id: SkyPhotoID) {
        guard case let .list(sky, hold) = display else {
            return
        }
        display = .list(sky: Self.replacing(choice, for: id, in: sky), hold: Self.replacing(choice, for: id, in: hold))
    }

    /// 一覧に、その写真があるか
    private func contains(_ id: SkyPhotoID) -> Bool {
        guard case let .list(sky, hold) = display else {
            return false
        }
        return (sky + hold).contains { $0.id == id }
    }

    /// 並びの中の 1 枚の選択を差し替える
    private static func replacing(_ choice: SkyReviewChoice, for id: SkyPhotoID, in list: [Candidate]) -> [Candidate] {
        list.map { $0.id == id ? Candidate(id: $0.id, choice: choice) : $0 }
    }

    /// 係の 1 枚を、一覧の 1 枚にする
    private static func candidate(_ candidate: SkyReviewCandidate) -> Candidate {
        Candidate(id: candidate.id, choice: candidate.choice)
    }
}
