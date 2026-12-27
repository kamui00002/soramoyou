//
//  SkyAlbumFakes.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムのテストの偽物と、表のテスト・陽性対照の土台（Kiro sky-photo-auto-album タスク 10.1・要件 16.10・16.11）
//
//  - 許可・読み取り・変更履歴・アルバムの 4 つの口は、1 つの偽物の写真ライブラリ（FakeSkyLibrary）がまとめて持つ。
//    許可が途中で下がった・写真が消えた、がどの口からも同じに見えるようにするため
//  - 記録（FakeSkyRecordStore）・判定（FakeSkyClassifier）・端末の状態（FakeSkyDeviceConditions）は別の偽物
//  - 偽物は、口のコメントに書いた約束を本物と同じに守る（許可が足りないときに空の値・nil へ直さない、
//    加えるのは全部か無しか、など）。約束を緩めた偽物では、使う側のテストが空回りして緑になるため。
//    守れているかは SkyAlbumFakesTests で確かめる（記録は、同じ台本を本物にも流して比べる）
//  - 規則のテストは、表（SkyRuleRow の並び）を規則の関数に流し、期待と違った行を破れとして集める（SkyRuleTable）。
//    陽性対照は、規則を 1 つずつ破った関数を同じ表に流し、破れが壊した所の分とぴったり同じで、
//    本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る。壊した関数は、各テストのファイルの中に置く
//    （出荷版に切り替えの旗を置かないため）
//  - 写真とアルバムの識別子は見本の短い文字列（p01・a01）。ランダムに見える文字列は使わない
//  - 偽物が持つのは、今ある口だけ（確認待ちなどの絞り込みは、口を足すタスクで偽物にも足す。変更履歴の差分の口は
//    タスク 19.1 で足した）。
//    記録の件数（counts）はタスク14.1 で足した（数え方は本物と同じ SkyRecordCounts(tallying:omitting:)）
//

import CoreGraphics
import Foundation
@testable import Soramoyou
import UIKit
import XCTest

// MARK: - 見本の値

/// テストの見本の値（識別子・判定の版・日時・記録）
enum SkyFixture {
    /// 見本の写真の識別子（p01 から）。記録は識別子の文字列の順に並ぶので、2 桁にそろえる
    static func photo(_ number: Int) -> SkyPhotoID {
        SkyPhotoID(rawValue: String(format: "p%02d", number))
    }

    /// 見本の写真の識別子を、番号の順に並べる
    static func photos(_ numbers: ClosedRange<Int>) -> [SkyPhotoID] {
        numbers.map { photo($0) }
    }

    /// 見本のアルバムの識別子（a01 から）
    static func album(_ number: Int) -> SkyAlbumID {
        SkyAlbumID(rawValue: String(format: "a%02d", number))
    }

    /// 今の判定の版（値に意味は無い。古い版と比べるときに使う）
    static let currentVersion = SkyClassifierVersion(method: .combined, visionRevision: 2, rulesVersion: 2)

    /// 古い判定の版（規則の版だけが古い）
    static let olderVersion = SkyClassifierVersion(method: .combined, visionRevision: 2, rulesVersion: 1)

    /// 見本の日時。時期に意味は無く、前後を比べるときは秒を足す
    static func date(_ seconds: TimeInterval = 0) -> Date {
        Date(timeIntervalSinceReferenceDate: seconds)
    }

    /// 判定済みの結果（既定は今の版・高信頼度でない）
    static func judged(
        _ verdict: SkyVerdict,
        highConfidence: Bool = false,
        version: SkyClassifierVersion = currentVersion
    ) -> SkyJudgeOutcome {
        .judged(SkyClassification(verdict: verdict, isHighConfidence: highConfidence), version)
    }

    /// 見本の記録。指定しない所は、アルバムと関係なし・未決・判定し直しの印なし・見本の日時
    static func record(
        _ number: Int,
        _ outcome: SkyJudgeOutcome,
        membership: SkyAlbumMembership = .none,
        reviewChoice: SkyReviewChoice = .undecided,
        needsRejudge: Bool = false,
        updatedAt: Date = date(),
        deletionNoticedAt: Date? = nil
    ) -> SkyPhotoRecord {
        SkyPhotoRecord(
            id: photo(number),
            outcome: outcome,
            membership: membership,
            reviewChoice: reviewChoice,
            needsRejudge: needsRejudge,
            updatedAt: updatedAt,
            deletionNoticedAt: deletionNoticedAt
        )
    }

    /// 記録を識別子で引ける形にする（規則の入力の形）。同じ識別子が重なれば後ろのものを使う
    static func index(_ records: [SkyPhotoRecord]) -> [SkyPhotoID: SkyPhotoRecord] {
        Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
    }
}

// MARK: - 表のテストと陽性対照の土台

/// 表のテストの 1 行。名前は破れの文に出すので、行ごとに違う名前にする
struct SkyRuleRow<Input, Output: Equatable> {
    let label: String
    let input: Input
    let expected: Output
}

/// 規則の表のテストと陽性対照の道具
///
/// - 規則は関数で渡す（本物は規則の関数、陽性対照は 1 か所だけ壊した関数）
/// - 確かめは「破れの一覧」を返す形にし、本物では空、陽性対照では壊した所の分とぴったり同じになることを見る
///   （まとめて XCTExpectFailure に入れるだけだと、ほかの行の確かめが効いていなくても通ってしまうため）
enum SkyRuleTable {
    /// 表の行を規則に流し、期待と違った行の破れを、表の順に返す（空なら守れている）
    static func problems<Input, Output: Equatable>(
        _ rows: [SkyRuleRow<Input, Output>],
        _ rule: (Input) -> Output
    ) -> [String] {
        rows.compactMap { row in
            rule(row.input) == row.expected ? nil : "\(row.label)：期待と違う"
        }
    }

    /// 本物の確かめの破れ。表が空・行の名前が重なるときも破れにする
    /// （空の表は何も確かめずに緑になり、名前が重なると陽性対照の「ぴったり同じ」が行を見分けられないため）
    static func holdProblems(labels: [String], problems: [String]) -> [String] {
        var found: [String] = []
        if labels.isEmpty {
            found.append("表が空")
        }
        if Set(labels).count != labels.count {
            found.append("表の行の名前が重なる")
        }
        return found + problems
    }

    /// 陽性対照の前提の破れ。期待の破れが空なら陽性対照にならず、
    /// 破れが期待と違えば、壊した所のほかも赤になっている（または壊した所が赤になっていない）
    static func flawProblems(problems: [String], expected: [String]) -> [String] {
        var found: [String] = []
        if expected.isEmpty {
            found.append("期待の破れが空（陽性対照にならない）")
        }
        if problems != expected {
            found.append("破れが壊した所の分と違う")
        }
        return found
    }

    /// 本物の確かめ：表が空でなく、行の名前が重ならず、どの行も期待どおり
    static func assertHolds<Input, Output: Equatable>(
        _ rows: [SkyRuleRow<Input, Output>],
        _ rule: (Input) -> Output,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let found = holdProblems(labels: rows.map(\.label), problems: problems(rows, rule))
        XCTAssertEqual(found, [], file: file, line: line)
    }

    /// 陽性対照：破れが壊した所の分とぴったり同じで、本物の確かめ（破れが空）は赤になる
    static func assertFlawCaught(
        _ problems: [String],
        expected: [String],
        _ reason: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        // 外れたときに、見つけた破れと期待の破れを結果の束に残す（束からは確かめの中身が読めないため）
        XCTAssertEqual(
            flawProblems(problems: problems, expected: expected), [],
            "見つけた破れ：\(problems)／期待の破れ：\(expected)",
            file: file, line: line
        )
        XCTExpectFailure(reason) {
            XCTAssertEqual(problems, [], file: file, line: line)
        }
    }
}

// MARK: - 偽物の写真ライブラリ（許可・読み取り・変更履歴・アルバム）

/// 判定用の画像の、写真ごとの決め方
enum FakeSkyImageOutcome: Equatable, Sendable {
    /// 画像を返す（写真ごとに別の画像）。isDegraded が真なら、端末には縮小版しか無い
    case image(isDegraded: Bool)
    /// 端末に無い（iCloud にしか無い）
    case inCloudOnly
    /// 取り出せない
    case failed(SkyAlbumError)
}

/// 偽物の写真ライブラリに来た呼び出し（門で止めたものも含む）。許可の状態を読むだけの呼び出しは残さない
enum FakeSkyLibraryCall: Equatable, Sendable {
    case requestFullAccess
    case scanTargets(SkyScanScope)
    case existingIDs(Set<SkyPhotoID>)
    case classificationImage(SkyPhotoID, longSide: Int, acceptsDegraded: Bool)
    case thumbnail(SkyPhotoID)
    case currentToken
    case changes(since: SkyChangeToken, selfWrites: [SkySelfWriteWindow])
    case album(SkyAlbumID)
    case albums(titled: String)
    case createAlbum(titled: String)
    case add([SkyPhotoID], to: SkyAlbumID)
    case remove([SkyPhotoID], from: SkyAlbumID)
}

/// 本機能がアルバムへ書いたとき、書いていないほかの中身の写真の「更新」が、履歴のどこに出るか（タスク21.5）。
/// iPad で測ると、1 枚の出し入れで、アルバムのほかの写真にも更新が出た。出る所は、窓の中の回と、直後の印の後の回があった
enum FakeSkyMemberUpdates: Sendable, CaseIterable {
    /// 書いた写真だけに出る（既定）
    case writtenOnly
    /// 窓の中に、アルバムの中身ぜんぶの更新が出る
    case allMembersInsideWindow
    /// 窓の中には書いた写真だけが出て、直後の印の後の 1 件に、アルバムの中身ぜんぶ（書いた写真も）の更新が出る
    case allMembersAfterWindow
}

/// 偽物の写真ライブラリ。許可・読み取り・変更履歴・アルバムの 4 つの口を、1 つの中身でまとめて持つ
///
/// - 許可は 1 つの状態。全写真（authorized）でなければ、どの口も口のコメントのとおりに止める。
///   投げる口は permissionInsufficient(今の状態)、判定用の画像は failed(permissionInsufficient(今の状態))、縮小画像は nil。
///   空の集合・nil・空の配列に直さない。止めた口は何も変えない
/// - 許可を求めると、まだ決めていない（notDetermined）ときだけ requestResult になる（OS と同じく、決めた後は聞き直さない）。
///   求めたときに呼ぶ処理（setRequestHook）を置ける。許可の状態を変えた後・答えを返す前に呼び、返るまで答えを返さない（タスク14.2）
/// - 門のある口（スキャンの対象・今もある写真・印と、アルバムの 5 つの口）は、呼び出しの前に呼ぶ処理（setCallHook）を置ける（タスク14.4）。
///   呼び出しを受け取り、鍵の外で、許可を確かめる前に呼ぶ。返るまでその口は何もしない。ここで下げた許可・消した写真は、その呼び出しから効く
///   （「準備の直前に許可が下がる」「2 つの読みの間に写真が消える」を作るため）。判定用の画像・縮小画像・許可を求める口では呼ばない
/// - 写真は新しい順の並び。スキャンの対象は、範囲を呼び出しに残すだけで絞らずに今の並びを返す
///   （範囲で絞るのは本物の窓口の仕事で、タスク 8.2 で確かめた）
/// - 非表示の写真（タスク15.7）は、スキャンの対象に出ないが、今もある写真・加える・アルバムの中身では「ライブラリにある」とする
///   （本物は、今もある写真・加える写真の引き・アルバムの中身を、どれも非表示を含む条件〔existenceFetchOptions〕で引く。
///   スキャンの対象だけが範囲に従う）。判定用の画像・縮小画像では見ない（ライブラリに無い写真と同じ）。
///   この偽物は、非表示のアルバムの認証をオフにした端末の形。オンの端末（初期設定）では、本物は非表示の写真をどれにも返さない
///   （公式の PHAsset.isHidden の頁。その形は、deletePhotos で消した写真と同じに見える）
/// - 判定用の画像は写真ごとに別の画像を作って覚える。FakeSkyClassifier が画像から写真を引き当てる（呼ばれた順に頼らない）
/// - アルバムは通常のアルバムだけで、どれも編集できる。名前は文字列の == で比べる（合成済みと分解済みは同じ）
/// - 変更履歴の印は、ライブラリが変わるたびに 1 つ進む（本機能の書き込みと、テストが手で変えたとき）。
///   進むたびに、その変更を 1 件として残す（タスク 19.1）。写真を撮る＝写真の足された、消す＝写真の消えた、
///   写真アプリで編集した＝写真の更新、アルバムを作る＝アルバムの足された（中身があれば、その写真の更新も）、
///   写真を入れる＝アルバムと入れた写真の更新、名前を変える＝アルバムの更新、アルバムを消す＝アルバムの消えた、
///   本機能の加える・外す＝アルバムと書いた写真の更新（タスク 5.2 の実機の形）。写真を消したときに、それが入っていた
///   アルバムの更新は出さない（本物で出るかは確かめていない）。どの件も詳細を持つ（詳細なしは作らない）
/// - 印から後の変更の口は、残した件を本番の畳む規則（SkyChangeHistoryMerge）でそのまま畳む（並びの規則と同じ前例）。
///   この偽物が作っていない印・まだ来ていない番号の印は、戻せない印と同じく historyUnavailable にする。
///   印の期限切れは、まだ持たない（使うタスクで足す）。直後の印の後にもう 1 件出す形は memberUpdates で作る（タスク21.5）
/// - 編集日時（タスク21.5）は、はじめはどの写真にも無い（setModificationDates で付ける）。日時のある写真は、
///   editPhotos で進む。アルバムの出し入れ・名前の変更・アルバムを消すことでは変わらない（iPad で測った形）。
///   編集日時を読む口は、来た呼び出し（calls）と setCallHook に出さず、別の覚え（modificationDateReads）と
///   別の処理（setModificationDatesHook）に分ける（前からある場面の、呼び出しの期待を変えないため）
/// - 加える・外すは本物と同じ順に見る：許可 → 直前の印 → アルバム → 写真 → 書く → 直後の印。
///   加えるのは全部か無しか（1 枚でも無ければ addFailed(other)）。外すとき、無い写真はもう外れているものとする。
///   書くものが無ければ書かずに印だけを返す（前と後が同じ印）
/// - アルバムの中身は並び（写真アプリのアルバムの並び。先頭がいちばん上）で持ち、中身の集合は並びから作る（タスク17.12）。
///   加えるときの入れ方と並びは、渡された規則（既定は本番の SkyAlbumWriteRules.placement）で決める。アルバムはどれも並べ替えを許す。
///   規則が「書かない」と決めたら（全部もう入っている）、書かずに印も進めない（本物の窓口と同じ）。
///   テストが手で作る・入れるときは、ライブラリの並び（新しい順。非表示の写真は識別子の順で後ろ）で後ろに足す
final class FakeSkyLibrary: SkyLibraryPermissionProviding, SkyPhotoLibraryReading, SkyPhotoChangeHistoryReading,
    SkyAlbumAccessing, @unchecked Sendable
{
    /// 取り出しの前に呼ぶ処理（何枚目か〔1 から〕と写真を受け取る）。許可を下げる・写真を消すなどを、その 1 枚に効かせる
    typealias ImageFetchHook = @Sendable (_ photo: SkyPhotoID, _ fetchNumber: Int) async -> Void
    /// 許可を求めたときに呼ぶ処理（タスク14.2）。許可の状態を変えた後・答えを返す前に呼ぶ。
    /// OS の許可の画面が閉じて復帰が来るのを、答えが返る前に起こすため
    typealias RequestHook = @Sendable () async -> Void
    /// 門のある口の呼び出しの前に呼ぶ処理（タスク14.4）。来た呼び出しを受け取る。鍵の外で、許可を確かめる前に呼ぶ
    typealias CallHook = @Sendable (_ call: FakeSkyLibraryCall) async -> Void
    /// 加える写真の入れ方と並びを決める規則（アルバムの今の並び・頼まれた並び・並べ替えを許すか。タスク17.12）
    typealias PlacementRule = @Sendable (
        _ current: [SkyPhotoID], _ requested: [SkyPhotoID], _ canRearrange: Bool
    ) -> SkyAlbumWriteRules.Placement

    /// わざと失敗させる設定（使う側のテストが決める）
    struct Failures: Sendable {
        /// 作るときの PhotoKit のエラー（createFailed の種類）
        var createAlbum: SkyPhotoKitFailure?
        /// 加えるときの PhotoKit のエラー（addFailed の種類）。書くものが無いときは頼まないので出ない
        var add: SkyPhotoKitFailure?
        /// 外すときの PhotoKit のエラー（removeFailed の種類）。書くものが無いときは頼まないので出ない
        var remove: SkyPhotoKitFailure?
        /// 真なら印を読めない（今の印と、書き込みの直前の印が historyUnavailable）
        var historyUnavailable = false
        /// 真なら、加える・外すの直後の印だけを読めない（書いて印を進めた後に historyUnavailable を投げる。書いたものは残る）。
        /// 本物で「直後の印が読めないのは書けた後」になる形を作る（タスク12.2 で足した）
        var historyUnavailableAfterWrite = false
    }

    /// アルバムの中身
    private struct Album {
        var title: String
        /// 中身の並び（先頭がいちばん上。重なりは無い）
        var order: [SkyPhotoID]

        /// 中身の集合（並びから作る。並びと別に持つと、書き換えの漏れで食い違うため）
        var members: Set<SkyPhotoID> {
            Set(order)
        }
    }

    private let lock = NSLock()
    private let placement: PlacementRule
    private var state: SkyLibraryAuthorization
    private var requestResultValue: SkyLibraryAuthorization = .authorized
    private var photoOrder: [SkyPhotoID]
    /// 非表示の写真（スキャンの対象に出ない・タスク15.7）
    private var hiddenSet: Set<SkyPhotoID>
    private var albumsByID: [SkyAlbumID: Album] = [:]
    private var albumOrder: [SkyAlbumID] = []
    private var albumCount = 0
    private var tokenNumber = 0
    /// 印が進むたびに残す変更（i 番目〔0 から〕は、印 i から印 i+1 への変更・タスク 19.1）
    private var historyLog: [SkyChangeHistoryEntry] = []
    private var failuresValue = Failures()
    /// アルバムへ書いたときの、ほかの中身の写真の更新の出方（タスク21.5）
    private var memberUpdatesValue = FakeSkyMemberUpdates.writtenOnly
    /// 写真の編集日時（無い写真は、日時なし・タスク21.5）
    private var modificationDatesByID: [SkyPhotoID: Date] = [:]
    /// 編集日時を読む口に渡された写真（来た順・タスク21.5）
    private var modificationDateLog: [Set<SkyPhotoID>] = []
    private var modificationDatesHook: (@Sendable () async -> Void)?
    private var imageOutcomes: [SkyPhotoID: FakeSkyImageOutcome] = [:]
    private var images: [SkyPhotoID: CGImage] = [:]
    private var photoByImage: [ObjectIdentifier: SkyPhotoID] = [:]
    private var imageFetchCount = 0
    private var imageFetchHook: ImageFetchHook?
    private var requestHook: RequestHook?
    private var callHook: CallHook?
    private var log: [FakeSkyLibraryCall] = []

    /// - Parameters:
    ///   - photos: ライブラリの写真（新しい順。非表示でない写真）
    ///   - hiddenPhotos: 非表示の写真（既定は無し。スキャンの対象に出ない・タスク15.7）
    ///   - authorization: 許可の状態（既定は全写真）
    ///   - placement: 加える写真の入れ方と並びを決める規則（既定は本番の規則。陽性対照だけが壊した規則を渡す・タスク17.12）
    init(
        photos: [SkyPhotoID] = [],
        hiddenPhotos: [SkyPhotoID] = [],
        authorization: SkyLibraryAuthorization = .authorized,
        placement: @escaping PlacementRule = { SkyAlbumWriteRules.placement(current: $0, requested: $1, canRearrange: $2) }
    ) {
        photoOrder = photos
        hiddenSet = Set(hiddenPhotos)
        state = authorization
        self.placement = placement
    }

    // MARK: 準備（テストが手で変える）

    /// 許可の状態（読むのは許可の口と同じ値）
    var authorization: SkyLibraryAuthorization {
        get { lock.withLock { state } }
        set { lock.withLock { state = newValue } }
    }

    /// 許可を求めたときの答え（まだ決めていないときだけ使う）
    var requestResult: SkyLibraryAuthorization {
        get { lock.withLock { requestResultValue } }
        set { lock.withLock { requestResultValue = newValue } }
    }

    /// わざと失敗させる設定
    var failures: Failures {
        get { lock.withLock { failuresValue } }
        set { lock.withLock { failuresValue = newValue } }
    }

    /// アルバムへ書いたときの、ほかの中身の写真の更新の出方（既定は、書いた写真だけ・タスク21.5）
    var memberUpdates: FakeSkyMemberUpdates {
        get { lock.withLock { memberUpdatesValue } }
        set { lock.withLock { memberUpdatesValue = newValue } }
    }

    /// 写真の編集日時を付ける（nil の写真は日時なしにする）。印は進めない（タスク21.5）
    func setModificationDates(_ dates: [SkyPhotoID: Date?]) {
        lock.withLock {
            for (id, date) in dates {
                modificationDatesByID[id] = date
            }
        }
    }

    /// 写真ごとの判定用の画像の決め方（決めていない写真は、縮小版でない画像）
    func setImageOutcome(_ outcome: FakeSkyImageOutcome, for photo: SkyPhotoID) {
        lock.withLock { imageOutcomes[photo] = outcome }
    }

    /// 判定用の画像を取り出す前に呼ぶ処理（nil で外す）
    func setImageFetchHook(_ hook: ImageFetchHook?) {
        lock.withLock { imageFetchHook = hook }
    }

    /// 許可を求めたときに呼ぶ処理（nil で外す）
    func setRequestHook(_ hook: RequestHook?) {
        lock.withLock { requestHook = hook }
    }

    /// 門のある口の呼び出しの前に呼ぶ処理（nil で外す・タスク14.4）
    func setCallHook(_ hook: CallHook?) {
        lock.withLock { callHook = hook }
    }

    /// 編集日時を読む前に呼ぶ処理（nil で外す・タスク21.5）。鍵の外で、許可を確かめる前に呼ぶ
    func setModificationDatesHook(_ hook: (@Sendable () async -> Void)?) {
        lock.withLock { modificationDatesHook = hook }
    }

    /// 編集日時を読む口に渡された写真（来た順・門で止めたものも含む・タスク21.5）
    var modificationDateReads: [Set<SkyPhotoID>] {
        lock.withLock { modificationDateLog }
    }

    /// 新しい写真を撮った（並びの先頭＝いちばん新しい側に、渡した順で足す）。印を進める（写真の足された）
    func insertPhotos(_ photos: [SkyPhotoID]) {
        lock.withLock {
            let added = photos.filter { !photoOrder.contains($0) }
            photoOrder = added + photoOrder
            advanceToken(photos: SkyChangeSets(inserted: Set(added), updated: [], deleted: []))
        }
    }

    /// 写真をライブラリから消した（どのアルバムからも消える。非表示の写真も消す）。印を進める（写真の消えた）
    func deletePhotos(_ photos: Set<SkyPhotoID>) {
        lock.withLock {
            let removed = photos.intersection(libraryIDs)
            photoOrder.removeAll { photos.contains($0) }
            hiddenSet.subtract(photos)
            for id in albumOrder {
                albumsByID[id]?.order.removeAll { photos.contains($0) }
            }
            advanceToken(photos: SkyChangeSets(inserted: [], updated: [], deleted: removed))
        }
    }

    /// 写真アプリで写真を編集した・お気に入りを切り替えた（タスク 19.1）。印を進める（ライブラリにある写真の更新）。
    /// 編集日時のある写真は、日時も進む（日時の無い写真は、無いまま・タスク21.5）
    func editPhotos(_ photos: Set<SkyPhotoID>) {
        lock.withLock {
            for id in photos.intersection(libraryIDs) {
                modificationDatesByID[id]?.addTimeInterval(1.5)
            }
            advanceToken(photos: SkyChangeSets(inserted: [], updated: photos.intersection(libraryIDs), deleted: []))
        }
    }

    /// 利用者が写真アプリでアルバムを作った（ライブラリに無い写真は入らない）。印を進める
    @discardableResult
    func makeAlbum(titled title: String, members: Set<SkyPhotoID> = []) -> SkyAlbumID {
        lock.withLock { insertAlbum(titled: title, members: members) }
    }

    /// 利用者が写真アプリで写真をアルバムへ入れた（ライブラリに無い写真は入らない。非表示の写真は入る）。印を進める。
    /// まだ入っていない写真を、ライブラリの並びで後ろに足す
    func putPhotos(_ photos: Set<SkyPhotoID>, into album: SkyAlbumID) {
        lock.withLock {
            var put: [SkyPhotoID] = []
            if let present = albumsByID[album]?.members {
                put = inLibraryOrder(photos.subtracting(present))
                albumsByID[album]?.order.append(contentsOf: put)
            }
            // アルバムがあれば、アルバムと入れた写真の更新（無いアルバムなら、何も変えずに印だけ進める）
            advanceToken(
                photos: SkyChangeSets(inserted: [], updated: Set(put), deleted: []),
                albums: SkyChangeSets(inserted: [], updated: albumsByID[album] == nil ? [] : [album], deleted: [])
            )
        }
    }

    /// 利用者が写真アプリでアルバムの名前を変えた。印を進める（アルバムの更新）
    func renameAlbum(_ album: SkyAlbumID, to title: String) {
        lock.withLock {
            let exists = albumsByID[album] != nil
            albumsByID[album]?.title = title
            advanceToken(albums: SkyChangeSets(inserted: [], updated: exists ? [album] : [], deleted: []))
        }
    }

    /// 利用者が写真アプリでアルバムを消した（写真はライブラリに残る）。印を進める（アルバムの消えた）
    func deleteAlbum(_ album: SkyAlbumID) {
        lock.withLock {
            let existed = albumsByID[album] != nil
            albumsByID[album] = nil
            albumOrder.removeAll { $0 == album }
            advanceToken(albums: SkyChangeSets(inserted: [], updated: [], deleted: existed ? [album] : []))
        }
    }

    // MARK: 確かめ（テストが読む。許可に関係なく読める）

    /// 来た呼び出し（来た順）
    var calls: [FakeSkyLibraryCall] {
        lock.withLock { log }
    }

    /// 今の写真の並び（新しい順。非表示の写真は入らない）
    var photos: [SkyPhotoID] {
        lock.withLock { photoOrder }
    }

    /// 今の非表示の写真（タスク15.7）
    var hiddenPhotos: Set<SkyPhotoID> {
        lock.withLock { hiddenSet }
    }

    /// アルバムの今の中身（無ければ nil）
    func members(of album: SkyAlbumID) -> Set<SkyPhotoID>? {
        lock.withLock { albumsByID[album]?.members }
    }

    /// アルバムの今の並び（先頭がいちばん上。無ければ nil・タスク17.12）。
    /// アルバムの口には足さない（呼び出しにも残さない）。テストが読むだけ
    func order(of album: SkyAlbumID) -> [SkyPhotoID]? {
        lock.withLock { albumsByID[album]?.order }
    }

    /// 今の変更履歴の印
    var token: SkyChangeToken {
        lock.withLock { Self.token(tokenNumber) }
    }

    /// 判定用の画像から写真を引き当てる（このライブラリが作った画像でなければ nil）
    func photoID(for image: SkyClassificationImage) -> SkyPhotoID? {
        lock.withLock { photoByImage[ObjectIdentifier(image.cgImage)] }
    }

    // MARK: 許可の口

    func currentStatus() -> SkyLibraryAuthorization {
        lock.withLock { state }
    }

    func requestFullAccess() async -> SkyLibraryAuthorization {
        let (answer, hook) = lock.withLock { () -> (SkyLibraryAuthorization, RequestHook?) in
            log.append(.requestFullAccess)
            if state == .notDetermined {
                state = requestResultValue
            }
            return (state, requestHook)
        }
        // 許可の状態を変えた後・答えを返す前に呼ぶ（鍵は放してから待つ）
        if let hook {
            await hook()
        }
        return answer
    }

    // MARK: 読み取りの口

    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID] {
        await beforeCall(.scanTargets(scope))
        return try gated(.scanTargets(scope)) { photoOrder }
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        await beforeCall(.existingIDs(ids))
        // 非表示の写真も「今もある」（認証をオフにした端末の本物と同じ・タスク15.7）
        return try gated(.existingIDs(ids)) { ids.intersection(libraryIDs) }
    }

    func modificationDates(of ids: Set<SkyPhotoID>) async throws -> [SkyPhotoID: Date] {
        let hook = lock.withLock { () -> (@Sendable () async -> Void)? in
            modificationDateLog.append(ids)
            return modificationDatesHook
        }
        if let hook {
            await hook()
        }
        return try lock.withLock {
            guard state == .authorized else {
                throw SkyAlbumError.permissionInsufficient(state)
            }
            // 今もある写真と同じ範囲（非表示の写真も含む）で、日時のある写真だけを返す
            return modificationDatesByID.filter { ids.contains($0.key) && libraryIDs.contains($0.key) }
        }
    }

    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        let (fetchNumber, hook) = lock.withLock { () -> (Int, ImageFetchHook?) in
            log.append(.classificationImage(id, longSide: longSide, acceptsDegraded: acceptsDegraded))
            imageFetchCount += 1
            return (imageFetchCount, imageFetchHook)
        }
        // 取り出す前に呼ぶ（ここで下げた許可・消した写真が、この 1 枚から効く）
        if let hook {
            await hook(id, fetchNumber)
        }
        return lock.withLock {
            guard state == .authorized else {
                return .failed(.permissionInsufficient(state))
            }
            // 本物と同じく、ライブラリに無い写真は取り出しの失敗にする
            guard photoOrder.contains(id) else {
                return .failed(.loadFailed(.other))
            }
            switch imageOutcomes[id] ?? .image(isDegraded: false) {
            case let .image(isDegraded):
                // 縮小版しか無い写真は、縮小版を許さないなら「端末に無い」と同じ
                if isDegraded, !acceptsDegraded {
                    return .inCloudOnly
                }
                return .image(SkyClassificationImage(
                    cgImage: image(for: id), orientation: .up, isDegraded: isDegraded, modificationDate: modificationDatesByID[id]
                ))
            case .inCloudOnly:
                return .inCloudOnly
            case let .failed(error):
                return .failed(error)
            }
        }
    }

    func thumbnail(for id: SkyPhotoID, pixelSize _: CGSize) async -> UIImage? {
        lock.withLock {
            log.append(.thumbnail(id))
            guard state == .authorized, photoOrder.contains(id) else { return nil }
            return UIImage(cgImage: image(for: id))
        }
    }

    // MARK: 変更履歴の口

    func currentToken() async throws -> SkyChangeToken {
        await beforeCall(.currentToken)
        return try gated(.currentToken) {
            guard !failuresValue.historyUnavailable else { throw SkyAlbumError.historyUnavailable }
            return Self.token(tokenNumber)
        }
    }

    func changes(since token: SkyChangeToken, selfWrites: [SkySelfWriteWindow]) async throws -> SkyLibraryChanges {
        // 呼び出しの前に呼ぶ処理（beforeCall）は呼ばない（偽物の説明の、前に処理を挟める口の一覧に無いため）
        try gated(.changes(since: token, selfWrites: selfWrites)) {
            // 読めない設定なら、本物の期限切れ・詳細なしと同じく履歴が使えない
            guard !failuresValue.historyUnavailable else { throw SkyAlbumError.historyUnavailable }
            // この偽物が作っていない印・まだ来ていない印は、本物の「印を戻せない」と同じく履歴が使えない
            guard let start = Self.tokenNumber(of: token), start <= tokenNumber else {
                throw SkyAlbumError.historyUnavailable
            }
            // historyLog の start 番目から後が、印 start より後の変更（畳み方は本物と同じ規則）
            return try SkyChangeHistoryMerge.changes(Array(historyLog[start...]), since: token, selfWrites: selfWrites)
        }
    }

    // MARK: アルバムの口

    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        await beforeCall(.album(id))
        return try gated(.album(id)) {
            albumsByID[id].map { SkyAlbumSnapshot(id: id, title: $0.title, memberIDs: $0.members) }
        }
    }

    func albums(titled title: String) async throws -> [SkyAlbumSummary] {
        await beforeCall(.albums(titled: title))
        return try gated(.albums(titled: title)) {
            albumOrder.compactMap { id in
                guard let album = albumsByID[id], album.title == title else { return nil }
                return SkyAlbumSummary(id: id, title: album.title, photoCount: album.members.count)
            }
        }
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        await beforeCall(.createAlbum(titled: title))
        return try gated(.createAlbum(titled: title)) {
            if let failure = failuresValue.createAlbum {
                throw SkyAlbumError.createFailed(failure)
            }
            return insertAlbum(titled: title, members: [])
        }
    }

    func add(_ ids: [SkyPhotoID], to album: SkyAlbumID) async throws -> SkySelfWriteWindow {
        await beforeCall(.add(ids, to: album))
        return try gated(.add(ids, to: album)) {
            try write(ids, album: album, failure: failuresValue.add.map(SkyAlbumError.addFailed)) { order, requested, existing in
                // 1 枚でも無ければ書かない（一部だけ加えない）
                guard requested.isSubset(of: existing) else { throw SkyAlbumError.addFailed(.other) }
                // 入れ方と並びは規則で決める（偽物のアルバムはどれも並べ替えを許す・タスク17.12）
                switch placement(order, ids, true) {
                case .nothingToWrite:
                    return nil
                case let .append(list):
                    return order + list
                case let .insertAtFront(list):
                    return list + order
                }
            }
        }
    }

    func remove(_ ids: [SkyPhotoID], from album: SkyAlbumID) async throws -> SkySelfWriteWindow {
        await beforeCall(.remove(ids, from: album))
        return try gated(.remove(ids, from: album)) {
            try write(ids, album: album, failure: failuresValue.remove.map(SkyAlbumError.removeFailed)) { order, requested, existing in
                // 無い写真は、もう外れているものとする
                let chosen = requested.intersection(existing)
                return chosen.isEmpty ? nil : order.filter { !chosen.contains($0) }
            }
        }
    }

    // MARK: 中身（鍵を持って呼ぶ）

    /// 呼び出しの前に呼ぶ処理があれば、鍵の外で呼んで返るのを待つ（タスク14.4。鍵は持たずに呼ぶ）
    private func beforeCall(_ call: FakeSkyLibraryCall) async {
        let hook = lock.withLock { callHook }
        if let hook {
            await hook(call)
        }
    }

    /// 呼び出しを残し、全写真の許可のときだけ body を呼ぶ（鍵を持ったまま）
    private func gated<T>(_ call: FakeSkyLibraryCall, _ body: () throws -> T) throws -> T {
        try lock.withLock {
            log.append(call)
            guard state == .authorized else {
                throw SkyAlbumError.permissionInsufficient(state)
            }
            return try body()
        }
    }

    /// 加える・外すの共通の流れ（鍵を持って呼ぶ）。直前の印 → アルバム → 写真 → 書く → 直後の印
    /// - Parameters:
    ///   - failure: 書くときに出す PhotoKit のエラー（書くものが無ければ頼まないので出ない）
    ///   - change: アルバムの今の並びと、頼まれた写真と、そのうちライブラリにある写真から、書いた後の並びを決める
    ///     （書くものが無ければ nil。書かないなら投げる）
    private func write(
        _ ids: [SkyPhotoID],
        album: SkyAlbumID,
        failure: SkyAlbumError?,
        change: (_ order: [SkyPhotoID], _ requested: Set<SkyPhotoID>, _ existing: Set<SkyPhotoID>) throws -> [SkyPhotoID]?
    ) throws -> SkySelfWriteWindow {
        guard !failuresValue.historyUnavailable else { throw SkyAlbumError.historyUnavailable }
        let before = Self.token(tokenNumber)
        guard var target = albumsByID[album] else { throw SkyAlbumError.albumMissing }
        let requested = Set(ids)
        var lateUpdates: Set<SkyPhotoID>?
        // 非表示の写真も、ライブラリにある写真として書ける（認証をオフにした端末の本物と同じ引き方・タスク15.7）
        if let newOrder = try change(target.order, requested, requested.intersection(libraryIDs)) {
            if let failure {
                throw failure
            }
            // 書いた写真（入った・外れた写真）とアルバムの更新として残す（タスク 5.2 の実機の形・タスク 19.1）
            let written = Set(newOrder).symmetricDifference(target.members)
            // 書く前と後の中身ぜんぶ（書いた写真も、ほかの写真も・タスク21.5）
            let everyMember = target.members.union(newOrder)
            target.order = newOrder
            albumsByID[album] = target
            advanceToken(
                photos: SkyChangeSets(
                    inserted: [], updated: memberUpdatesValue == .allMembersInsideWindow ? everyMember : written, deleted: []
                ),
                albums: SkyChangeSets(inserted: [], updated: [album], deleted: [])
            )
            if memberUpdatesValue == .allMembersAfterWindow {
                lateUpdates = everyMember
            }
        }
        // 直後の印を読めない（書いた後なので、書いたものと進めた印は残す）
        guard !failuresValue.historyUnavailableAfterWrite else { throw SkyAlbumError.historyUnavailable }
        let window = SkySelfWriteWindow(before: before, after: Self.token(tokenNumber), ids: requested)
        if let lateUpdates {
            // 直後の印を読んだ後に、もう 1 件出す（窓には入らない・タスク21.5）
            advanceToken(photos: SkyChangeSets(inserted: [], updated: lateUpdates, deleted: []))
        }
        return window
    }

    /// ライブラリにある写真（非表示の写真も含む。鍵を持って読む・タスク15.7）
    private var libraryIDs: Set<SkyPhotoID> {
        Set(photoOrder).union(hiddenSet)
    }

    /// アルバムを足して印を進める（鍵を持って呼ぶ。非表示の写真も中身に入る。並びはライブラリの並び）。
    /// アルバムの足された（中身があれば、入れた写真の更新も）として残す
    private func insertAlbum(titled title: String, members: Set<SkyPhotoID>) -> SkyAlbumID {
        albumCount += 1
        let id = SkyFixture.album(albumCount)
        let order = inLibraryOrder(members)
        albumsByID[id] = Album(title: title, order: order)
        albumOrder.append(id)
        advanceToken(
            photos: SkyChangeSets(inserted: [], updated: Set(order), deleted: []),
            albums: SkyChangeSets(inserted: [id], updated: [], deleted: [])
        )
        return id
    }

    /// 印を 1 つ進め、その変更を 1 件として残す（鍵を持って呼ぶ・タスク 19.1）。渡さない種類は変更なし
    private func advanceToken(
        photos: SkyChangeSets<SkyPhotoID> = SkyChangeSets(inserted: [], updated: [], deleted: []),
        albums: SkyChangeSets<SkyAlbumID> = SkyChangeSets(inserted: [], updated: [], deleted: [])
    ) {
        tokenNumber += 1
        historyLog.append(SkyChangeHistoryEntry(token: Self.token(tokenNumber), photos: photos, albums: albums))
    }

    /// ライブラリにある写真だけを、ライブラリの並び（新しい順）にする。非表示の写真は識別子の順で後ろに置く
    /// （鍵を持って呼ぶ。テストが手で作る・入れるときの並びを決まった形にするため・タスク17.12）
    private func inLibraryOrder(_ photos: Set<SkyPhotoID>) -> [SkyPhotoID] {
        photoOrder.filter { photos.contains($0) }
            + hiddenSet.intersection(photos).sorted { $0.rawValue < $1.rawValue }
    }

    /// 写真の画像（初めてなら作って覚える。鍵を持って呼ぶ）
    private func image(for id: SkyPhotoID) -> CGImage {
        if let image = images[id] {
            return image
        }
        let image = SkyTestImages.makeCGImage()
        images[id] = image
        photoByImage[ObjectIdentifier(image)] = id
        return image
    }

    /// 番号から印を作る
    private static func token(_ number: Int) -> SkyChangeToken {
        SkyChangeToken(archived: Data("t\(number)".utf8))
    }

    /// 印から番号を戻す（この偽物が作った形でなければ nil・タスク 19.1）
    private static func tokenNumber(of token: SkyChangeToken) -> Int? {
        guard let text = String(data: token.archived, encoding: .utf8), text.hasPrefix("t"),
              let number = Int(text.dropFirst()), number >= 0, token == Self.token(number)
        else { return nil }
        return number
    }
}

// MARK: - 偽物の端末の記録

/// 偽物の端末の記録。commit の決め事は本物（CoreDataSkyAlbumRecordStore）と同じ
///
/// - 同じ識別子の書き換えが重なれば後ろのもの・取り除く写真は書き換えより優先・記録に無い写真の取り除きは何もしない・
///   状態を渡さなければ状態を変えない・records は識別子の文字列の順（見本の ASCII の識別子では本物と同じ順）
/// - 失敗は errors で決める。投げた操作は何も変えない（commit も全部か無しか）
/// - 件数（counts）は、本物と同じ SkyRecordCounts(tallying:omitting:) で今の記録から数える（タスク14.1）
/// - commit の当てる前に呼ぶ処理（setCommitHook）を置ける（タスク14.1）。処理が返るまで、その commit は何も当てない。
///   保存を待たせて、係の操作の順を確かめるため。エラーは処理が返った後に見る
/// - 置き場があるか（storeExists・タスク14.2）：本物は読む・数える・書くと置き場のフォルダを作り（投げたときも、開く段で作る）、
///   消去でフォルダごと消す。偽物も同じく、状態の行・記録・件数を読む・commit で「ある」に変わり、消去で「無い」に戻る。
///   容量の目安を数えても変わらない。はじめの値は init で決める（決めなければ、状態の行が初期値でないか記録があれば「ある」）
/// - 本物と同じ決め事かは、SkyAlbumFakesTests で同じ台本を本物にも流して比べる
final class FakeSkyRecordStore: SkyAlbumRecordStoring, @unchecked Sendable {
    /// commit の当てる前に呼ぶ処理（渡された中身と、何回目の commit か〔1 から・投げたものも数える〕を受け取る）
    typealias CommitHook = @Sendable (_ batch: SkyRecordBatch, _ attemptNumber: Int) async -> Void

    /// 操作ごとに投げるエラー（nil なら投げない）
    struct Errors: Sendable {
        var loadState: SkyAlbumError?
        var records: SkyAlbumError?
        var commit: SkyAlbumError?
        var eraseAll: SkyAlbumError?
        /// 件数を読むときのエラー（タスク14.1）
        var counts: SkyAlbumError?
    }

    private let lock = NSLock()
    private var stateValue: SkyAlbumStoreState
    private var rows: [SkyPhotoID: SkyPhotoRecord]
    private var errorsValue = Errors()
    private var committed: [SkyRecordBatch] = []
    private var attempts = 0
    private var bytes: Int64
    private var bytesReads = 0
    private var commitHook: CommitHook?
    private var exists: Bool

    /// - Parameters:
    ///   - records: はじめの記録（同じ識別子が重なれば後ろのもの）
    ///   - state: はじめの状態
    ///   - storageBytes: 容量の目安として返す値
    ///   - storeExists: はじめに置き場があるか（nil なら、状態の行が初期値でないか記録があれば「ある」）
    init(
        records: [SkyPhotoRecord] = [], state: SkyAlbumStoreState = .initial, storageBytes: Int64 = 0, storeExists: Bool? = nil
    ) {
        rows = SkyFixture.index(records)
        stateValue = state
        bytes = storageBytes
        exists = storeExists ?? (state != .initial || !records.isEmpty)
    }

    // MARK: 準備と確かめ（テストが読む・変える）

    /// 操作ごとに投げるエラー
    var errors: Errors {
        get { lock.withLock { errorsValue } }
        set { lock.withLock { errorsValue = newValue } }
    }

    /// 反映した commit の中身（来た順。投げた commit は入らない）
    var commits: [SkyRecordBatch] {
        lock.withLock { committed }
    }

    /// commit が呼ばれた回数（投げたものも数える）
    var commitAttempts: Int {
        lock.withLock { attempts }
    }

    /// 容量の目安として返す値
    var storageBytesValue: Int64 {
        get { lock.withLock { bytes } }
        set { lock.withLock { bytes = newValue } }
    }

    /// 容量の目安が読まれた回数（件数の画面の添え物の読み 1 回につき 1 回）
    var storageBytesReads: Int {
        lock.withLock { bytesReads }
    }

    /// commit の当てる前に呼ぶ処理を置く（nil で外す）
    func setCommitHook(_ hook: CommitHook?) {
        lock.withLock { commitHook = hook }
    }

    // MARK: 記録の口

    func loadState() async throws -> SkyAlbumStoreState {
        try lock.withLock {
            // 本物は開く段で置き場を作る（投げるときも）
            exists = true
            if let error = errorsValue.loadState {
                throw error
            }
            return stateValue
        }
    }

    func records(_ filter: SkyRecordFilter) async throws -> [SkyPhotoRecord] {
        try lock.withLock {
            exists = true
            if let error = errorsValue.records {
                throw error
            }
            let chosen: [SkyPhotoRecord] = switch filter {
            case .all:
                Array(rows.values)
            case let .ids(ids):
                rows.values.filter { ids.contains($0.id) }
            }
            return chosen.sorted { $0.id.rawValue < $1.id.rawValue }
        }
    }

    func counts(omitting unreachable: Set<SkyPhotoID>) async throws -> SkyRecordCounts {
        try lock.withLock {
            exists = true
            if let error = errorsValue.counts {
                throw error
            }
            return SkyRecordCounts(tallying: Array(rows.values), omitting: unreachable)
        }
    }

    func commit(_ batch: SkyRecordBatch) async throws {
        let (attemptNumber, hook) = lock.withLock { () -> (Int, CommitHook?) in
            attempts += 1
            // 本物は当てる前に開く（置き場を作る）
            exists = true
            return (attempts, commitHook)
        }
        // 当てる前に呼ぶ（返るまで、この commit は何も当てない）
        if let hook {
            await hook(batch, attemptNumber)
        }
        try lock.withLock {
            // 投げるときは何も当てない（全部か無しか・5.7）
            if let error = errorsValue.commit {
                throw error
            }
            for record in batch.upserts where !batch.removals.contains(record.id) {
                rows[record.id] = record
            }
            for id in batch.removals {
                rows[id] = nil
            }
            if let state = batch.state {
                stateValue = state
            }
            committed.append(batch)
        }
    }

    func eraseAll() async throws {
        try lock.withLock {
            if let error = errorsValue.eraseAll {
                throw error
            }
            rows = [:]
            stateValue = .initial
            // 本物は置き場のフォルダごと消すので、消した後の容量は 0 で、置き場も無い
            bytes = 0
            exists = false
        }
    }

    func storageBytes() async -> Int64 {
        lock.withLock {
            bytesReads += 1
            return bytes
        }
    }

    func storeExists() async -> Bool {
        lock.withLock { exists }
    }
}

// MARK: - 偽物の判定

/// 偽物の判定。画像から写真を引き当て（FakeSkyLibrary が作った画像だけ）、写真ごとに決めた結果を返す
///
/// - 同時に判定しても、呼ばれた順に頼らない（画像で写真を決めるため）
/// - 結果を決めていない写真は fallback を返す。fallback も無ければ unscripted を投げる（決め忘れに気づくため）
/// - ライブラリが作っていない画像は foreignImage を投げる
final class FakeSkyClassifier: SkyPhotoClassifying, @unchecked Sendable {
    /// 偽物の判定が投げるエラー
    enum Failure: Error, Equatable {
        /// テストが「この写真の判定は失敗する」と決めた
        case scripted
        /// 結果を決めていない写真が来た
        case unscripted
        /// ライブラリが作っていない画像が来た
        case foreignImage
    }

    let version: SkyClassifierVersion
    let inputLongSide: Int
    private let library: FakeSkyLibrary
    private let lock = NSLock()
    private var results: [SkyPhotoID: Result<SkyClassification, Failure>] = [:]
    private var fallbackValue: SkyClassification?
    private var classified: [SkyPhotoID] = []

    /// - Parameters:
    ///   - library: 画像を作ったライブラリ（画像から写真を引き当てる）
    ///   - version: 判定の版（既定は見本の今の版）
    ///   - inputLongSide: 判定用の画像の長辺（既定は本機能の値と同じ 768）
    init(library: FakeSkyLibrary, version: SkyClassifierVersion = SkyFixture.currentVersion, inputLongSide: Int = 768) {
        self.library = library
        self.version = version
        self.inputLongSide = inputLongSide
    }

    /// 結果を決めていない写真に返す結果（nil なら unscripted を投げる）
    var fallback: SkyClassification? {
        get { lock.withLock { fallbackValue } }
        set { lock.withLock { fallbackValue = newValue } }
    }

    /// 判定した写真（呼ばれた順。投げたものも含む・ライブラリの画像でないものは入らない）
    var classifiedPhotos: [SkyPhotoID] {
        lock.withLock { classified }
    }

    /// 写真の判定の結果を決める
    func setResult(_ classification: SkyClassification, for photo: SkyPhotoID) {
        lock.withLock { results[photo] = .success(classification) }
    }

    /// 写真の判定を失敗させる（scripted を投げる）
    func setFailure(for photo: SkyPhotoID) {
        lock.withLock { results[photo] = .failure(.scripted) }
    }

    func classify(_ image: SkyClassificationImage) async throws -> SkyClassification {
        guard let photo = library.photoID(for: image) else {
            throw Failure.foreignImage
        }
        let result = lock.withLock { () -> Result<SkyClassification, Failure> in
            classified.append(photo)
            if let result = results[photo] {
                return result
            }
            return fallbackValue.map { .success($0) } ?? .failure(.unscripted)
        }
        return try result.get()
    }
}

// MARK: - 偽物の端末の状態

/// 偽物の端末の状態。send で知らせを流し、温度と低電力の今の値も知らせの中身にそろえる
///
/// - events() は呼ぶたびに別の流れを返す。send は、そのときに読まれている流れの全部へ、同じ順に流す
/// - 読むのをやめた流れ（読む Task を止めた・流れを手放した）は外れる（activeStreamCount で見る）
final class FakeSkyDeviceConditions: SkyDeviceConditionsProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var thermalValue: SkyThermalLevel
    private var lowPowerValue: Bool
    private var continuations: [Int: AsyncStream<SkyDeviceConditionEvent>.Continuation] = [:]
    private var streamCount = 0

    init(thermal: SkyThermalLevel = .normal, isLowPowerMode: Bool = false) {
        thermalValue = thermal
        lowPowerValue = isLowPowerMode
    }

    var thermal: SkyThermalLevel {
        lock.withLock { thermalValue }
    }

    var isLowPowerMode: Bool {
        lock.withLock { lowPowerValue }
    }

    /// 今読まれている（外れていない）流れの数
    var activeStreamCount: Int {
        lock.withLock { continuations.count }
    }

    /// これまでに作った流れの数
    var streamsMade: Int {
        lock.withLock { streamCount }
    }

    func events() -> AsyncStream<SkyDeviceConditionEvent> {
        AsyncStream { continuation in
            let number = self.lock.withLock { () -> Int in
                self.streamCount += 1
                self.continuations[self.streamCount] = continuation
                return self.streamCount
            }
            continuation.onTermination = { [weak self] _ in
                self?.dropStream(number)
            }
        }
    }

    /// 知らせを流す。温度・低電力の知らせなら、今の値も中身にそろえてから流す（本物は聞き直した値を流すため）
    func send(_ event: SkyDeviceConditionEvent) {
        let targets = lock.withLock { () -> [AsyncStream<SkyDeviceConditionEvent>.Continuation] in
            switch event {
            case let .thermalChanged(level):
                thermalValue = level
            case let .lowPowerChanged(isOn):
                lowPowerValue = isOn
            case .memoryWarning:
                break
            }
            // 作った順に流す
            return continuations.keys.sorted().compactMap { continuations[$0] }
        }
        for continuation in targets {
            continuation.yield(event)
        }
    }

    /// 外れた流れを手放す
    private func dropStream(_ number: Int) {
        lock.withLock { continuations[number] = nil }
    }
}
