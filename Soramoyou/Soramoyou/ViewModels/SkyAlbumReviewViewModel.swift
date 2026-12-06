//
//  SkyAlbumReviewViewModel.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの候補の確認の画面の状態（Kiro sky-photo-auto-album タスク15.6・要件7.1〜7.4・7.8・7.11）
//
//  - 画面に出すものは 3 つ：読み込み中・一覧（空の候補と保留の写真・それぞれの今の選択）・読めない（理由）
//  - 開いたら係の reviewCandidates で 1 回だけ読む（この ViewModel が生きている間に 1 回）。画面は入るたびに ViewModel を作り直すので、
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
//  - 確定のボタンはタスク15.7。この画面は選ぶだけ（写真はまだアルバムに入らない）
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

    // MARK: - Properties

    /// 今出すもの
    @Published private(set) var display: Display = .loading

    /// 書けなかった理由（画面が上に文を出す。nil なら出さない）。押すたびに下ろす
    @Published private(set) var writeFailure: SkyAlbumError?

    /// 本機能の係
    private let coordinator: SkyAlbumCoordinator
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

    // MARK: - Init

    /// 本番の係で作る（画面が @StateObject の autoclosure で呼ぶ）
    convenience init() {
        self.init(coordinator: .shared)
    }

    /// 係で作る（係の口は呼ばない。読むのは open から）
    /// - Parameter coordinator: 本機能の係（テストは偽物の部品で組んだ係を渡す）
    init(coordinator: SkyAlbumCoordinator) {
        self.coordinator = coordinator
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

    /// 縮小画像を取り出す（要件7.1・7.11。係の thumbnail をそのまま呼ぶ。持つのは画面）
    /// - Parameters:
    ///   - id: 写真
    ///   - pixelSize: 欲しい大きさ（ピクセル）
    /// - Returns: 縮小画像（取り出せなければ nil）
    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        await coordinator.thumbnail(for: id, pixelSize: pixelSize)
    }

    // MARK: - 決め方（入出力の無い関数）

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

    // MARK: - Private Methods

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
    /// - Returns: 書き終わりを待つ Task（一覧に無い写真なら、何もしない Task）
    private func press(_ choice: SkyReviewChoice, for id: SkyPhotoID) -> Task<Void, Never> {
        guard contains(id) else {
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
        let task = Task { [weak self] in
            await previous?.value
            let outcome = await coordinator.recordReviewChoice(choice, for: id)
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
