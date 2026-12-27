//
//  SkyAlbumManageViewModel.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの、追加済みと除外の一覧の画面の状態（Kiro sky-photo-auto-album タスク15.8・要件9.1〜9.3・9.11・9.12）
//
//  - 一覧は 2 種類（Kind）：追加済み（手でも自動でも・アルバムから外せる）と除外（候補に戻せる）。最初の画面の件数の画面から、
//    1 枚以上ある種類だけ入口を出す（最初の画面の overviewContent）
//  - 画面に出すものは 3 つ：読み込み中・一覧（写真の並び・新しい順）・読めない（理由。nil は何もしなかった＝スキャン中・OFF）
//  - 開いたら係の manageLists で読む（open は 1 回だけ）。読み方は候補の確認の画面と同じ（並びはスキャンと同じ読み＝新しい順で、
//    ライブラリに無い写真は出ない・係が決める＝案で利用者が承認した）
//  - 操作は種類で 1 つに決まる（action(of:)）：追加済みは「アルバムから外す」（係の removeFromAlbum・画面が確認の吹き出しを挟む）、
//    除外は「候補に戻す」（係の restoreExclusion・確認なし）。口を 1 つ（operate）にして決め方に寄せたのは、remove と restore を
//    別の口にすると種類の取り違えに場面が要るため（相談役の指摘で Claudeが決めた）
//  - 操作の間（押してから係が返るまで）は印（isOperating）を立て、2 回目は走っている Task を返す（別の写真を押しても係を呼ばない）。
//    係は強く持ち、自分は弱く持つ（画面を閉じても操作は終える・確認の画面の書き込みと同じ）
//  - 操作が返ったら印を下ろし、閉じる印が立っていれば何もしない（閉じる画面に窓を出さない・読み直さない）。立っていなければ、
//    失敗があれば窓（題は種類で決める・理由は係の返り値）を出し、読み直す。読み直して 0 枚なら閉じる印を立てる
//    （開いたときの読みの 0 枚では立てない＝非表示の追加済みだけのときに、入ってすぐ閉じない）
//  - 閉じる印（shouldClose）は、係の状態が idle でなくなったときにも立てる（OFF・許可の変化・アルバムが消えた・記録が読めない など。
//    最初の画面がその状態の画面に替わるので、一覧は戻す）。係の $state は今の値も受ける（dropFirst しない）：作ったときに idle でなければ
//    すぐ立つ。購読は receive(on:) を挟まず、流れてきた値を使う（係の操作が返る前に印が立ち、上の「閉じる印が立っていれば何もしない」が効く）
//  - 戻すの失敗は全部記録の失敗（係が storeUnavailable にする＝閉じる）なので、restoreFailedTitle の窓は実際には出ない見込み
//    （作りは外すと同じにしておく）
//  - アルバムの名前（albumName）は作ったときに 1 回だけ決める（最初の画面と同じ決め方。外す確認の題に使う。購読しない）
//  - 縮小画像は係の thumbnail をそのまま呼ぶ（持つのは画面の 1 枚ごとの状態だけ。見えなくなったら手放す）
//  - 追加済みの一覧は、自動で入れた写真があるときだけ、見出しで 2 つに分ける（sections・タスク21.4・要件11.9。
//    2026-12-26 に利用者が選んだ）。display の並びは分けずに持ち、外し方は変えない
//  - 本番の係（SkyAlbumCoordinator.shared）に触るのは、convenience init(kind:) の中だけ（画面は @StateObject の autoclosure で
//    この init を呼ぶので、件数の画面を描いただけでは係に触らない。最初の画面・確認の画面と同じ形）
//

import Combine
import Foundation
import UIKit

/// 空写真の自動アルバムの、追加済みと除外の一覧の画面の状態（タスク15.8）
@MainActor
final class SkyAlbumManageViewModel: ObservableObject {
    // MARK: - Types

    /// 一覧の種類（SwiftUI の List と名前がぶつからないよう Kind にした）
    enum Kind: Equatable, CaseIterable {
        /// 追加済み（手でも自動でも。アルバムから外せる・要件9.1〜9.3）
        case added
        /// 除外（候補に戻せる・要件9.11・9.12）
        case excluded
    }

    /// 1 枚の操作（種類で 1 つに決まる。画面のボタンの文と確認の有無もこれで決める）
    enum Action: Equatable {
        /// アルバムから外す（確認の吹き出しを挟む）
        case remove
        /// 候補に戻す（確認なし）
        case restore
    }

    /// 画面に出すもの
    enum Display: Equatable {
        /// 読み込み中（開いたときの読みがまだ終わっていない）
        case loading
        /// 一覧（写真の並び・新しい順）
        case list([SkyPhotoID])
        /// 読めない（nil は何もしなかった＝スキャン中・OFF。エラーは読めなかった理由）
        case unavailable(SkyAlbumError?)
    }

    /// 一覧の区画（見出しと写真の並び・タスク21.4・要件11.9）
    struct Section: Equatable {
        /// 見出しのキー（nil なら見出しを出さない）
        let title: SkyAlbumCopy.Key?
        /// 写真の並び（新しい順）
        let ids: [SkyPhotoID]
    }

    /// 操作の失敗（画面が窓を出す）
    struct Failure: Equatable {
        /// 窓の題（種類で決める＝failureTitle(of:)）
        let title: SkyAlbumCopy.Key
        /// 理由（窓の文は errorKey で引く）
        let reason: SkyAlbumError
    }

    // MARK: - Properties

    /// 今出すもの
    @Published private(set) var display: Display = .loading

    /// 一覧のうち、自動で入れた写真（見出しを分けるため・タスク21.4）。display より先に入れる
    @Published private(set) var autoAdded: Set<SkyPhotoID> = []

    /// 操作の失敗（nil なら窓を出さない）。次の操作で下ろす
    @Published private(set) var failure: Failure?

    /// 操作の間か（押してから係が返るまで。画面はボタンを押せなくする）
    @Published private(set) var isOperating = false

    /// 閉じる印（立ったら画面が自分で閉じる。一度立てたら下ろさない）
    @Published private(set) var shouldClose = false

    /// 一覧の種類
    let kind: Kind

    /// 外す確認の題に渡すアルバムの名前（作ったときに 1 回だけ決める。係の今の名前、無ければ設定の名前）
    let albumName: String

    /// 本機能の係
    private let coordinator: SkyAlbumCoordinator
    /// 開いたときの読みの Task（2 回目の open は、これを返すだけにする）
    private var openTask: Task<Void, Never>?
    /// 走っている操作の Task（操作の間の 2 回目は、これを返すだけにする）
    private var operateTask: Task<Void, Never>?
    /// 係の購読
    private var subscriptions: Set<AnyCancellable> = []

    // MARK: - Init

    /// 本番の係と、今の端末の設定の決まった名前で作る（画面が @StateObject の autoclosure で呼ぶ）
    /// - Parameter kind: 一覧の種類
    convenience init(kind: Kind) {
        self.init(kind: kind, coordinator: .shared, configuredAlbumTitle: SkyAlbumConfiguration.current.albumTitle)
    }

    /// 種類と係と設定の決まった名前で作る（係の口は呼ばない。読むのは open から。作るときに読むのは係の今の名前と状態だけ）
    /// - Parameters:
    ///   - kind: 一覧の種類
    ///   - coordinator: 本機能の係（テストは偽物の部品で組んだ係を渡す）
    ///   - configuredAlbumTitle: 設定の決まった名前
    init(kind: Kind, coordinator: SkyAlbumCoordinator, configuredAlbumTitle: String) {
        self.kind = kind
        self.coordinator = coordinator
        albumName = SkyAlbumHomeViewModel.decideAlbumName(current: coordinator.albumTitle, configured: configuredAlbumTitle)

        // 係の状態を追う。dropFirst しない（購読した瞬間に流れる今の値も受け、作ったときに idle でなければすぐ閉じる印を立てる）。
        // @Published は値が入る「前」に流れるので、中で coordinator.state を読み直さず、流れてきた値を使う。receive(on:) を付けない
        // （係の操作の中で状態が変わったら、操作が返る前に印を立てる＝閉じる画面に窓を出さない）
        coordinator.$state
            .sink { [weak self] state in
                MainActor.assumeIsolated {
                    self?.follow(state: state)
                }
            }
            .store(in: &subscriptions)
    }

    // MARK: - 操作

    /// 画面を開いた（onAppear から呼ぶ）。係の manageLists を 1 回だけ呼び、一覧か読めない文を出す
    ///
    /// 2 回目からは、1 回目の Task を返すだけで、係を呼ばない。開いたときの 0 枚では閉じない
    /// - Returns: 読みの終わりを待つ Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func open() -> Task<Void, Never> {
        if let openTask {
            return openTask
        }
        let coordinator = coordinator
        let task = Task { [weak self] in
            let outcome = await coordinator.manageLists()
            self?.show(outcome, closesWhenEmpty: false)
        }
        openTask = task
        return task
    }

    /// 1 枚を操作する（追加済みはアルバムから外す・除外は候補に戻す＝action(of: kind)。外すの確認は画面が先に挟む）
    ///
    /// - 操作の間なら、走っている Task を返すだけ（別の写真を押しても係を呼ばない）。一覧に無い写真なら何もしない
    /// - 印を立て、前の失敗を下ろしてから係を呼ぶ。返ったら印を下ろし、閉じる印が立っていれば何もしない。
    ///   立っていなければ、失敗があれば窓を出し、読み直す（読み直して 0 枚なら閉じる印を立てる）
    /// - Parameter id: 写真
    /// - Returns: 操作の終わり（読み直しまで）を待つ Task（画面は待たない。テストはこれで終わりを待つ）
    @discardableResult
    func operate(_ id: SkyPhotoID) -> Task<Void, Never> {
        if let operateTask {
            return operateTask
        }
        guard case let .list(ids) = display, ids.contains(id) else {
            return Task {}
        }
        isOperating = true
        failure = nil
        let action = Self.action(of: kind)
        // 係は強く持ち、自分は弱く持つ（閉じても操作は終え、結果を写す先が無ければ写さない）
        let coordinator = coordinator
        let task = Task { [weak self] in
            let error: SkyAlbumError? = switch action {
            case .remove:
                await coordinator.removeFromAlbum(id)
            case .restore:
                await coordinator.restoreExclusion(id)
            }
            await self?.finishOperate(error)
        }
        operateTask = task
        return task
    }

    /// 操作の失敗の窓を閉じた
    func dismissFailure() {
        failure = nil
    }

    /// 縮小画像を取り出す（係の thumbnail をそのまま呼ぶ。持つのは画面）
    /// - Parameters:
    ///   - id: 写真
    ///   - pixelSize: 欲しい大きさ（ピクセル）
    /// - Returns: 縮小画像（取り出せなければ nil）
    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        await coordinator.thumbnail(for: id, pixelSize: pixelSize)
    }

    // MARK: - 決め方（入出力の無い関数）

    /// 一覧の画面の題（ナビの題）
    /// - Parameter kind: 一覧の種類
    /// - Returns: 追加済みは「アルバムに入れた写真」、除外は「アルバムに入れない写真」
    static func title(of kind: Kind) -> SkyAlbumCopy.Key {
        switch kind {
        case .added:
            .addedListTitle
        case .excluded:
            .excludedListTitle
        }
    }

    /// VoiceOver で読む、区画の写真の呼び名（SkyAlbumCopy.photoLabel の頭・2026-12-27 に利用者が承認した言い方）
    /// - Parameters:
    ///   - section: 区画
    ///   - kind: 一覧の種類
    /// - Returns: 区画の見出し。見出しで分けていなければ、一覧の画面の題
    static func photoName(of section: Section, kind: Kind) -> SkyAlbumCopy.Key {
        section.title ?? title(of: kind)
    }

    /// 1 枚の操作（種類で 1 つに決まる）
    /// - Parameter kind: 一覧の種類
    /// - Returns: 追加済みは外す、除外は戻す
    static func action(of kind: Kind) -> Action {
        switch kind {
        case .added:
            .remove
        case .excluded:
            .restore
        }
    }

    /// 操作の失敗の窓の題
    /// - Parameter kind: 一覧の種類
    /// - Returns: 追加済みは「アルバムから外せませんでした」、除外は「候補に戻せませんでした」
    static func failureTitle(of kind: Kind) -> SkyAlbumCopy.Key {
        switch kind {
        case .added:
            .removeFailedTitle
        case .excluded:
            .restoreFailedTitle
        }
    }

    /// 係の状態で、一覧の画面を閉じるか
    ///
    /// default を書かない（状態の種類が増えたら、ここが組めなくなる＝閉じるかを決める合図）
    /// - Parameter state: 係の状態
    /// - Returns: idle（件数の画面）なら false、ほかは true（最初の画面がその状態の画面に替わるので、一覧は戻す）
    static func closes(on state: SkyAlbumFeatureState) -> Bool {
        switch state {
        case .idle:
            false
        case .off, .needsPermission, .readyForInitialScan, .scanning, .albumMissing, .storeUnavailable:
            true
        }
    }

    /// 係の読みの結果から、出すものを決める
    /// - Parameters:
    ///   - outcome: 係の manageLists の返り値
    ///   - kind: 一覧の種類
    /// - Returns: 読めたら種類の並び（追加済みか除外）、読めなければその理由
    static func display(from outcome: SkyManageReadOutcome, kind: Kind) -> Display {
        switch outcome {
        case let .read(added, _, excluded):
            switch kind {
            case .added:
                .list(added)
            case .excluded:
                .list(excluded)
            }
        case let .notRead(error):
            .unavailable(error)
        }
    }

    /// 一覧を、見出しの付いた区画に分ける（タスク21.4・要件11.9）
    ///
    /// - 追加済みに自動の写真が 1 枚以上あれば、「自動で入れた写真」→「確かめて入れた写真」の順（0 枚の区画は出さない）
    /// - 自動の写真が無い・除外の一覧なら、見出しの無い区画 1 つ（分ける前と同じ見た目）
    /// - Parameters:
    ///   - ids: 一覧の写真（新しい順。区画の中もこの順のまま）
    ///   - autoAdded: 自動で入れた写真
    ///   - kind: 一覧の種類
    /// - Returns: 区画（画面はこの順に並べる）
    static func sections(of ids: [SkyPhotoID], autoAdded: Set<SkyPhotoID>, kind: Kind) -> [Section] {
        let automatic = kind == .added ? ids.filter(autoAdded.contains) : []
        // 一覧に出ている自動の写真で決める（autoAdded が空でなくても、一覧に 1 枚も無ければ分けない）
        guard !automatic.isEmpty else {
            return [Section(title: nil, ids: ids)]
        }
        let confirmed = ids.filter { !autoAdded.contains($0) }
        return [Section(title: .autoAddedSectionTitle, ids: automatic)]
            + (confirmed.isEmpty ? [] : [Section(title: .confirmedSectionTitle, ids: confirmed)])
    }

    // MARK: - Private Methods

    /// 係の状態が流れてきた（idle でなければ閉じる印を立てる。下ろさない）
    private func follow(state: SkyAlbumFeatureState) {
        if Self.closes(on: state) {
            shouldClose = true
        }
    }

    /// 操作が返った（印を下ろし、閉じる印が立っていなければ、失敗を写して読み直す）
    /// - Parameter error: 係の返り値（nil＝外した・戻した・何もしなかった）
    private func finishOperate(_ error: SkyAlbumError?) async {
        isOperating = false
        operateTask = nil
        // 閉じる画面には窓を出さず、読み直さない
        guard !shouldClose else {
            return
        }
        if let error {
            failure = Failure(title: Self.failureTitle(of: kind), reason: error)
        }
        let outcome = await coordinator.manageLists()
        show(outcome, closesWhenEmpty: true)
    }

    /// 読んだ結果を出す
    /// - Parameters:
    ///   - outcome: 係の manageLists の返り値
    ///   - closesWhenEmpty: 読めて 0 枚なら閉じる印を立てるか（操作の後の読み直しだけ true）
    private func show(_ outcome: SkyManageReadOutcome, closesWhenEmpty: Bool) {
        let next = Self.display(from: outcome, kind: kind)
        // 一覧より先に入れる（一覧が先だと、見出しの無い並びが一瞬出うるため・タスク21.4）
        if case let .read(_, automatic, _) = outcome {
            autoAdded = automatic
        }
        display = next
        if closesWhenEmpty, case let .list(ids) = next, ids.isEmpty {
            shouldClose = true
        }
    }
}
