//
//  SkyAlbumExit.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの出口（専用アルバムへ渡す部分）（Kiro sky-photo-auto-album タスク12.1・タスク12.2・タスク12.3・設計の「出口」の節）
//
//  タスク12.1 で作ったのは、専用アルバムの準備（prepare）と、同じ名前のアルバムがあるときの選んだ結果の受け方（resolve）の 2 つ。
//  タスク12.2 で、確かめた写真を渡す口（SkyCandidateExit・その結果の SkyDeliveryResult）と、PhotosAlbumExit の deliver を足した。
//  タスク12.3 で、消えた後の作り直し（recreate）を PhotosAlbumExit に足した（SkyCandidateExit の口には入れない）。
//  タスク14.5 で、追加済みの写真をアルバムから外す口（removeFromAlbum）を PhotosAlbumExit に足した（SkyCandidateExit の口には入れない。
//  外した写真の窓と除外の記録を、deliver と同じく 1 回の commit で書く）。
//  タスク21.3 で、確認なしで渡す形（自動追加の deliverAutomatically）を PhotosAlbumExit に足した（SkyCandidateExit の口には入れない。
//  deliver と同じ道を通し、記録に「自動で追加した」と残す所だけが違う）。
//
//  - recreate は、記録に ID があってそのアルバムが消えたときだけ、利用者が作り直しを確定した後に作る（要件8.9・要件8.10）。
//    新しい ID への置き換えと、前の追加済みを確認待ちに戻した記録（タスク10.9 の規則 afterRecreate）を 1 回の保存で書き、
//    新しいアルバムには写真を入れない（要件8.11・要件8.22）
//  - 写真アプリで名前が変えられても、記録の ID のアルバムを使い続け、名前を戻さない（要件8.12）。
//    出口には名前を変える口が無く（アルバムの口にも無い）、prepare・resolve・deliver・recreate は ID で読んだアルバムを名前で見直さない
//
//  - deliver は、追加を確定したときの計画（SkyApplyPlan）を受け、記録の ID のアルバムの中身を読んで、もう入っている写真を飛ばし
//    （要件8.16）、今もある写真だけを計画の並びのまま 1 回の変更で加える。結果は、追加済みと除外を 1 回の保存で記録に残す
//    （タスク10.6 の規則 applyResult）。deliver はアルバムを作らず、名前でも探さない（記録に ID が無い・消えたときは albumMissing）
//  - 専用アルバムは、端末の記録に残したアルバム ID だけで見分ける。名前の一致だけで使わない（要件8.4）
//  - prepare は読むだけで、アルバムを作らず、記録も書かない。記録に ID が無いときに作って ID を記録に残すのは、
//    利用者が初めて追加を確定したときの resolve(.createNew) だけ（要件8.1 の「初めて追加を確定したとき」）。
//    記録の ID のアルバムが消えた後に作るのは、利用者が作り直しを確定したときの recreate だけ（要件8.9・要件8.10）。
//    画面を開いたときに prepare を呼んでも、アルバムが勝手に増えないようにするため
//  - 記録に ID が無く同じ名前のアルバムがあれば、prepare が conflict(要約の一覧) を返し、
//    利用者が選んだ結果（使う・新しく作る）を resolve で受ける（要件8.6）。画面は作らない
//  - 許可が足りずに取り出せないときは、消えたものとしても、同じ名前が無いものとしても扱わない（要件4.14）
//  - 全写真の許可があって記録の ID のアルバムが無ければ「消えた」（missing）にする。同じ名前の別のアルバムを探さず、
//    作らず、記録の ID を消さない（要件8.8・要件8.9）。自動追加を止めるのは、missing を受けた呼び手の仕事
//  - 出口は状態を持たない。毎回、記録の loadState から読む
//  - ログは出さない（アルバムの名前と ID を補間しないため・要件14.6）
//

import Foundation

// MARK: - 準備の結果と、利用者の選択

/// 専用アルバムの準備の結果（prepare が返す・要件8.3・要件8.6〜8.8・要件4.14）
///
/// - ready：記録の ID のアルバムがある。名前は写真アプリで変えられた今の名前のまま（要件8.12）
/// - needsCreation：記録に ID が無く、同じ名前のアルバムも無い。作るのは、追加を確定したときの resolve(.createNew)（要件8.1）
/// - conflict：記録に ID が無く、同じ名前のアルバムがある。使うか新しく作るかを利用者に選ばせる（要件8.6）。
///   一覧は名前で探した口が取り出した順のまま、全部を入れる（要件8.7）
/// - missing：全写真の許可があって、記録の ID のアルバムがライブラリに無い（要件8.8）
/// - unavailable：記録が読めない・許可が足りないなど、確かめられなかった（中身は本機能のエラーのまま）
enum SkyAlbumPreparation: Equatable, Sendable {
    case ready(SkyAlbumSnapshot)
    case needsCreation
    case conflict([SkyAlbumSummary])
    case missing
    case unavailable(SkyAlbumError)
}

/// 同じ名前のアルバムがあったときの、利用者の選択（要件8.6）
///
/// - use：そのアルバムを専用アルバムとして使う。渡す ID は、prepare の conflict の一覧にあった ID にする（呼び手の約束）
/// - createNew：新しい専用アルバムを作る
enum SkyAlbumChoice: Equatable, Sendable {
    case use(SkyAlbumID)
    case createNew
}

// MARK: - 渡す口と、その結果

/// 確かめた写真を渡した結果（deliver が返す・要件8.16〜8.19・タスク10.6）
///
/// - delivered：今回の 1 回の変更で加わった写真。直後の印が読めなかったときは、中身を読み直して入っていた写真
/// - alreadyPresent：渡す前からアルバムに入っていたので、飛ばした写真（重ねて加えない・要件8.16）
/// - failure：途中で止まった・記録に残せなかったときの最初のエラー（無ければ nil）。
///   失敗があっても、delivered と alreadyPresent には分かった分だけが入る
/// - 記録へ写すとき（applyResult）は、delivered と alreadyPresent を合わせて渡す
///   （もう入っていた写真も追加済みにする。2026-11-28 の利用者の決定・タスク10.6）
/// - 計測の「作った／使い回した」（SkyAlbumAction）は持たない。準備と選択の道筋を知っていて、
///   sky_album_applied を送るのは係（タスク14.5）のため（タスク12.2 の利用者の決定）
struct SkyDeliveryResult: Equatable, Sendable {
    let delivered: Set<SkyPhotoID>
    let alreadyPresent: Set<SkyPhotoID>
    let failure: SkyAlbumError?
}

/// 確かめた写真を受け取る出口の口（要件2.3・要件2.6）
///
/// - 候補の部品（判定と確認）は、この口へ計画を渡すだけで、出口の種類によって振る舞いを変えない（要件2.4）
/// - 今回の出口は専用アルバム（PhotosAlbumExit）だけ（要件2.5）。空カレンダーへの追加などの出口は、
///   同じ口の別の実装として後で足す（要件2.6）
/// - 受けるのは、確認の画面で確定した計画だけ。確認なしで渡す形（自動追加）は、この口に入れず PhotosAlbumExit に置いた（タスク21.3）
protocol SkyCandidateExit: Sendable {
    /// 追加を確定したときの計画を渡す（加える写真は計画の並びのまま。除外は記録に残す）
    /// - Parameter plan: SkyAlbumRules.applyPlan で決めた計画
    /// - Returns: 渡した結果（投げない。止まったときは failure に入れる）
    func deliver(_ plan: SkyApplyPlan) async -> SkyDeliveryResult
}

// MARK: - 出口（専用アルバム）

/// 専用アルバムの出口（設計の PhotosAlbumExit）
///
/// 準備（prepare）と選んだ結果の受け方（resolve）はタスク12.1、渡す口（deliver）はタスク12.2、
/// 消えた後の作り直し（recreate）はタスク12.3、自動追加で渡す口（deliverAutomatically）はタスク21.3 で作った
/// （recreate と deliverAutomatically は SkyCandidateExit の口に入れない）。
///
/// - 受け取るのは、アルバムの口・今もある写真を確かめる読み取りの口・記録の口・決まった名前（設定の albumTitle）・
///   記録を書き換える時刻を読む時計の 5 つ。状態は持たない
/// - 門（アルバムの口・読み取りの口）と記録のエラーは、そのまま返す。missing・needsCreation・createFailed に直さない
/// - 本機能のエラーでないもの（取り消し）は cancelled に写す
final class PhotosAlbumExit: SkyCandidateExit {
    // MARK: - Properties

    /// アルバムの口（ID で読む・名前で探す・作る・加える）
    private let albums: any SkyAlbumAccessing
    /// 写真ライブラリを読む口（渡す前に、今もある写真を確かめるだけに使う・タスク8.5 の申し送り）
    private let reader: any SkyPhotoLibraryReading
    /// 端末の記録の口（アルバム ID を読む・書く。渡した結果を書く）
    private let store: any SkyAlbumRecordStoring
    /// 専用アルバムの決まった名前（設定の albumTitle・要件8.2）
    private let title: String
    /// 記録を書き換える時刻を読む時計（applyResult の at に渡す。テストでは止まった時計に替える）
    private let now: @Sendable () -> Date

    // MARK: - Init

    /// - Parameters:
    ///   - albums: アルバムの口（本物は SkyPhotoLibraryAssembly.liveAlbums()。テストでは偽物に替える）
    ///   - reader: 写真ライブラリを読む口（本物は SkyPhotoLibraryAssembly.liveReader()。今もある写真の確かめだけに使う）
    ///   - store: 端末の記録の口
    ///   - title: 専用アルバムの決まった名前（設定の albumTitle）
    ///   - now: 記録を書き換える時刻を読む時計。既定はクロージャで包む
    ///     （`Date.init` をそのまま渡すと @Sendable への変換の警告が出るため。スキャンと同じ形）
    init(
        albums: any SkyAlbumAccessing,
        reader: any SkyPhotoLibraryReading,
        store: any SkyAlbumRecordStoring,
        title: String,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.albums = albums
        self.reader = reader
        self.store = store
        self.title = title
        self.now = now
    }

    // MARK: - 準備

    /// 専用アルバムの今の様子を読む（要件8.3・要件8.6〜8.8・要件4.14）。読むだけで、作らず、記録も書かない
    ///
    /// 1. 記録が読めなければ unavailable(そのエラー)。ライブラリは呼ばない
    /// 2. 記録に ID があれば、ID で読む口だけを呼び、名前では探さない（要件8.3・要件8.4）。
    ///    あれば ready（今の名前のまま・要件8.12）、nil なら missing（同じ名前の別のアルバムがあっても探さない・
    ///    作らない・記録の ID を消さない・要件8.8・要件8.9）。許可が足りなければ unavailable(permissionInsufficient)（要件4.14）
    /// 3. 記録に ID が無ければ、名前で探す口だけを呼ぶ。空なら needsCreation、1 つ以上なら conflict
    ///    （取り出した順のまま全部・要件8.6・要件8.7）。許可が足りなければ unavailable で、needsCreation にしない（要件4.14）
    /// - Returns: 準備の結果（投げない。確かめられなかったときは unavailable に入れる）
    func prepare() async -> SkyAlbumPreparation {
        // 1. 記録を読む（読めなければ、ライブラリを呼ばずに止める）
        let state: SkyAlbumStoreState
        do {
            state = try await store.loadState()
        } catch {
            return .unavailable(Self.featureError(error))
        }

        // 2. 記録に ID があるときは、ID だけで見分ける（名前で探さない・要件8.4）
        if let albumID = state.albumID {
            do {
                guard let snapshot = try await albums.album(id: albumID) else {
                    // 全写真の許可があって無い＝消えた（要件8.8）。探し直さず、作らず、記録の ID も残す（要件8.9）
                    return .missing
                }
                // 名前が変えられていても、同じ ID のアルバムを使い続ける（要件8.12）
                return .ready(snapshot)
            } catch {
                // 許可が足りないのは「消えた」ではない（要件4.14）。エラーのまま返す
                return .unavailable(Self.featureError(error))
            }
        }

        // 3. 記録に ID が無いときは、同じ名前のアルバムがあるかだけを見る（使うかは利用者に選ばせる・要件8.6）
        do {
            let sameTitled = try await albums.albums(titled: title)
            // 作るのは追加を確定したときの resolve(.createNew) だけ（要件8.1）。ここでは作らない
            return sameTitled.isEmpty ? .needsCreation : .conflict(sameTitled)
        } catch {
            // 許可が足りないのは「同じ名前が無い」ではない（要件4.14）。needsCreation にしない
            return .unavailable(Self.featureError(error))
        }
    }

    // MARK: - 選んだ結果を受ける

    /// 追加を確定したとき・同じ名前のアルバムから選んだときに、専用アルバムを決める（要件8.1・要件8.6・要件8.7）
    ///
    /// 1. 記録を読む。読めなければ何もせずに投げる（作らない）
    /// 2. 記録に ID があれば、選択を見ない。記録の ID のアルバムがあればそれを返し、nil なら albumMissing。
    ///    記録は書かない（二度押しで 2 つ目を作らないため。ID を置き換えるのはタスク12.3 の作り直しだけ・要件8.9・要件8.10）
    /// 3. use(id)：ID で読む口で読む。nil なら albumMissing、読めたらその ID を記録に残す（名前は見直さない・要件8.4）
    /// 4. createNew：作る口を 1 回だけ呼ぶ（探し直さない・頼み直さない）。ID を記録に残し、
    ///    （ID・決まった名前・空の中身）を返す（作った後に読み直さない）
    /// - Parameter choice: 利用者の選択
    /// - Returns: 専用アルバムの様子
    /// - Throws: 本機能のエラー。門と記録のエラーはそのまま（createFailed(.accessDenied) も直さない。
    ///   出口は許可の口を持たないため）。本機能のエラーでないもの（取り消し）は cancelled。
    ///   作れたが記録に書けなかったときは、書けなかったエラーを投げる（作ったアルバムは残る。アルバムの口にアルバムを消す口が無い・設計の写真ライブラリの窓口の注）
    func resolve(_ choice: SkyAlbumChoice) async throws -> SkyAlbumSnapshot {
        do {
            return try await resolveFeature(choice)
        } catch {
            throw Self.featureError(error)
        }
    }

    // MARK: - 渡す

    /// 確かめた写真を専用アルバムへ渡し、結果を記録に残す（要件2.3・要件8.16〜8.19・タスク10.6）
    ///
    /// 1. 記録の状態を読む。読めなければ、ライブラリを呼ばず保存もせずに、そのエラーを failure に入れて返す
    /// 2. 加える写真が無ければ（除外だけ）、アルバムも読み取りの口も呼ばずに 6 へ
    /// 3. 記録の ID でアルバムを読む。ID が無い・nil なら albumMissing、投げたらそのエラーを失敗にして 6 へ
    ///    （どれもアルバムを作らず、名前でも探さない。作るのは resolve だけ・要件8.1・要件8.4・要件8.9）
    /// 4. 中身にもう入っている写真を alreadyPresent にして飛ばし（要件8.16）、残りを今もある写真に絞る
    ///    （消えた写真は加えず、記録も書かない・タスク8.5 の申し送り）。確かめられなければ、そのエラーを失敗にして 6 へ。
    ///    飛ばした後に残りが無ければ、読み取りの口も加える口も呼ばずに 6 へ
    /// 5. 残りがあれば、計画の並びのまま 1 回の変更で加える（頼み直さない・要件8.19）。
    ///    直後の印が読めない（historyUnavailable）ときは書けた後でありうるので、中身を読み直し、入っていた写真を delivered にする
    /// 6. 計画の写真（加える写真と除外）の記録を読み、applyResult で書き換える（失敗した回も除外を残す・タスク10.6 の利用者の決定）。
    ///    書き込みの窓があれば、状態を読み直して窓を足す。書き換えた記録と状態を 1 回の commit で書く（書くものが無ければ書かない）
    /// - Parameter plan: 追加を確定したときの計画（SkyAlbumRules.applyPlan の結果）
    /// - Returns: 渡した結果。failure は最初の 1 つ（加える段のエラーが、記録の段のエラーより先）
    func deliver(_ plan: SkyApplyPlan) async -> SkyDeliveryResult {
        await deliver(plan, automatically: false)
    }

    /// 自動追加の写真を、確認なしで専用アルバムへ渡す（要件11.3・タスク21.3）
    ///
    /// deliver と同じ道を通す（アルバムを作らず・名前で探さず・もう入っている写真を飛ばし・1 回の変更で加える）。
    /// 違うのは 2 つ：除外が無い・記録に「自動で追加した」と残す。どの写真を入れてよいかは見ない（決めるのは規則 autoAddPlan）
    /// - Parameter ids: 加える写真（並びのまま加える）
    /// - Returns: 渡した結果（deliver と同じ）。もう入っていた写真は、自動で入れたのではないので「手」と記録する
    ///   （前の自動追加で記録の保存だけが失敗した写真も「手」になる＝限り。2026-12-27 に利用者が承認した）
    func deliverAutomatically(_ ids: [SkyPhotoID]) async -> SkyDeliveryResult {
        await deliver(SkyApplyPlan(toAdd: ids, toExclude: []), automatically: true)
    }

    /// deliver と deliverAutomatically の中身
    /// - Parameters:
    ///   - plan: 渡す計画
    ///   - automatically: 自動追加なら true（記録の残し方だけが変わる）
    private func deliver(_ plan: SkyApplyPlan, automatically: Bool) async -> SkyDeliveryResult {
        // 1. 記録の状態を読む（読めなければ、ライブラリを呼ばず、保存もしない）
        let state: SkyAlbumStoreState
        do {
            state = try await store.loadState()
        } catch {
            return SkyDeliveryResult(delivered: [], alreadyPresent: [], failure: Self.featureError(error))
        }

        // 2〜5. 専用アルバムへ加える（止まっても投げず、分かった分と最初のエラーを持ち帰る）
        let attempt = await addToAlbum(plan.toAdd, albumID: state.albumID)

        // 6. 結果を記録に残す（加える段で止まった回も、除外ともう入っていた写真は書く）
        let recordFailure = await recordResult(
            plan,
            delivered: attempt.delivered,
            alreadyPresent: attempt.alreadyPresent,
            automatically: automatically,
            window: attempt.window
        )
        return SkyDeliveryResult(
            delivered: attempt.delivered,
            alreadyPresent: attempt.alreadyPresent,
            failure: attempt.failure ?? recordFailure
        )
    }

    // MARK: - 消えた後の作り直し

    /// 利用者が作り直しを確定したときに、消えた専用アルバムを作り直す（要件8.9・要件8.10・要件8.11・要件8.22・タスク12.3）
    ///
    /// 記録に ID があって、そのアルバムが消えたときだけの口（ID が無いときに作るのは resolve(.createNew)）。
    /// 呼び手は prepare の missing を受けて、利用者が作り直しを確定したときだけ呼ぶ（利用者の操作なしに作らない・要件8.9）
    ///
    /// 1. 記録の状態を読む。読めなければ何も呼ばずに投げる（作らない）
    /// 2. 記録に ID が無ければ、作らずに albumMissing を投げる（準備を読み直す合図。作り直しは「ID があって消えた」ときだけ）
    /// 3. 記録の ID でアルバムを読む。あれば作らず、記録も書かずに、そのアルバムを返す
    ///    （二度押しで 2 つ目を作らない。名前が写真アプリで変えられていても、そのまま返して名前を戻さない・要件8.12）。
    ///    許可が足りずに読めなければ、消えたと扱わずに投げる（要件4.14）
    /// 4. 消えていたら、作る前に写真の記録を全部読み、前の追加済みの写真だけを、今もライブラリにあるか確かめる
    ///    （追加済みが無ければ確かめない。写真ライブラリへの問い合わせを、要らないのに 1 回増やさないため）。
    ///    読めない・確かめられなければ、作らずに投げる（作った後の失敗の口を増やさないため）
    /// 5. 決まった名前で作る口を 1 回だけ呼ぶ（同じ名前のアルバムを名前で探さない・要件8.4。失敗しても頼み直さない）
    /// 6. 前の追加済みでライブラリに残る写真を確認待ちに戻した記録（タスク10.9 の規則 afterRecreate・R11・要件8.22）と、
    ///    1. で読んだ状態の albumID だけを新しい ID に差し替えた状態を、1 回の commit で書く（要件8.10）。
    ///    作った後に状態を読み直さない（作った後の失敗の口を増やさないため）
    /// 7. 作ったアルバム（新しい ID・決まった名前・空の中身）を返す。新しいアルバムに写真は入れない
    ///    （前の追加済みを、利用者の確認なしにまとめて入れ直さない・要件8.11）
    ///
    /// - Returns: 専用アルバムの様子（3. ならそのアルバム、作ったなら空のアルバム）
    /// - Throws: 本機能のエラー。門と記録のエラーはそのまま（resolve と同じ写し方）。本機能のエラーでないもの（取り消し）は cancelled。
    ///   作れたが記録に書けなかったときは、書けなかったエラーを投げる。作ったアルバムは残り（アルバムの口にアルバムを消す口が無い・設計の写真ライブラリの窓口の注）、
    ///   記録は前の ID のままなので、次の prepare も missing になる。そこでもう一度作り直すと、同じ名前の空のアルバムが増える
    ///   （限りとして残す。利用者が決めた）
    func recreate() async throws -> SkyAlbumSnapshot {
        do {
            return try await recreateFeature()
        } catch {
            throw Self.featureError(error)
        }
    }

    // MARK: - アルバムから外す

    /// 追加済みの写真を専用アルバムから外し、除外として記録に残す（要件9.2・要件9.3・タスク14.5）
    ///
    /// 本機能の画面で利用者が「アルバムから外す」を押したときの口（SkyCandidateExit の口には入れない。
    /// 受け取る口でなく、出口の持ち主の操作のため）
    ///
    /// 1. 記録の状態と、その写真の記録を読む。読めなければ何も呼ばずに投げる。追加済みでなければ（記録が無いときも）、
    ///    アルバムも呼ばずに false を返す
    /// 2. 記録に ID が無い・記録の ID のアルバムが無い（nil）なら albumMissing を投げる（作らず、名前でも探さない・要件8.8）。
    ///    許可が足りずに読めなければ、消えたと扱わずにそのまま投げる（要件4.14）
    /// 3. 1 回の変更で外す（頼み直さない）。写真ライブラリからは消さない（要件9.3）。
    ///    直後の印が読めない（historyUnavailable）ときは書けた後でありうるので、中身を読み直し、外れていれば外せたとする（窓は無い）。
    ///    まだ入っている・読み直せない（投げた・アルバムが無い）ときは historyUnavailable を投げる（deliver と同じ考え方）
    /// 4. その写真の記録を除外にし（関係と時刻だけ。選択・判定・版・印は残す）、書き込みの窓があれば状態を読み直して後ろに足し、
    ///    1 回の commit で書く（全部か無しか・要件5.7）。書けなければ投げる（アルバムからは外れたまま。次に開いたときの比較が
    ///    写真アプリで外したとして数える＝限り）
    /// - Parameter id: 外す写真
    /// - Returns: 外して記録に書けたら true。追加済みでなければ何もせず false
    /// - Throws: 本機能のエラー。門と記録のエラーはそのまま（resolve と同じ写し方）。本機能のエラーでないもの（取り消し）は cancelled
    func removeFromAlbum(_ id: SkyPhotoID) async throws -> Bool {
        do {
            return try await removeFeature(id)
        } catch {
            throw Self.featureError(error)
        }
    }

    // MARK: - Private Methods

    /// 専用アルバムへ加える段の結果（deliver の中だけで使う）
    private struct AddAttempt {
        /// 今回の 1 回の変更で加わった写真
        var delivered: Set<SkyPhotoID> = []
        /// もう入っていたので飛ばした写真
        var alreadyPresent: Set<SkyPhotoID> = []
        /// 加えられたときの書き込みの窓（直後の印が読めなかったとき・加えなかったときは無い）
        var window: SkySelfWriteWindow?
        /// 止まったときのエラー
        var failure: SkyAlbumError?
    }

    /// 専用アルバムへ加える（deliver の 2〜5）。投げない（止まったときは failure に入れる）
    /// - Parameters:
    ///   - toAdd: 計画の加える写真（並びのまま加える）
    ///   - albumID: 記録の専用アルバムの ID
    private func addToAlbum(_ toAdd: [SkyPhotoID], albumID: SkyAlbumID?) async -> AddAttempt {
        var attempt = AddAttempt()

        // 2. 加える写真が無ければ（除外だけ）、アルバムも読み取りの口も呼ばない
        guard !toAdd.isEmpty else {
            return attempt
        }

        // 3. 記録の ID が無ければ、作らず名前でも探さない（作るのは確定のときの resolve だけ・要件8.1・要件8.4）
        guard let albumID else {
            attempt.failure = .albumMissing
            return attempt
        }
        let snapshot: SkyAlbumSnapshot
        do {
            guard let found = try await albums.album(id: albumID) else {
                // 全写真の許可があって無い＝消えた（要件8.8）。作り直すのはタスク12.3 の口だけ（要件8.9）
                attempt.failure = .albumMissing
                return attempt
            }
            snapshot = found
        } catch {
            // 許可が足りないのは「消えた」ではない（要件4.14）。エラーのまま返す
            attempt.failure = Self.featureError(error)
            return attempt
        }

        // 4. もう入っている写真は飛ばす（同じ写真を重ねない・要件8.16）。残りの並びは計画のまま
        attempt.alreadyPresent = Set(toAdd).intersection(snapshot.memberIDs)
        let notYetAdded = toAdd.filter { !snapshot.memberIDs.contains($0) }
        // 今もある写真だけに絞る（消えた写真が 1 枚でも混ざると、加える口が全部を断るため・タスク8.5 の申し送り）。
        // 並びは集合から作らず、計画の並びから絞って作る。
        // 飛ばした後に写真が残っていなければ（全部もう入っていた）、確かめる写真が無いので読み取りの口も呼ばない
        // （写真ライブラリへの問い合わせを、要らないのに 1 回増やさないため・タスク12.2）
        var remaining: [SkyPhotoID] = []
        if !notYetAdded.isEmpty {
            do {
                let existing = try await reader.existingIDs(among: Set(notYetAdded))
                remaining = notYetAdded.filter { existing.contains($0) }
            } catch {
                // 許可が足りないなど。空の集合（全部消えた）に直さず、加えずに止める
                attempt.failure = Self.featureError(error)
                return attempt
            }
        }
        // 加える写真が残っていなければ、加える口を呼ばない（書き込みの窓も作らない）
        guard !remaining.isEmpty else {
            return attempt
        }

        // 5. 1 回の変更で加える（全部か無しか。頼み直さない・要件8.19）
        do {
            attempt.window = try await albums.add(remaining, to: albumID)
            attempt.delivered = Set(remaining)
        } catch SkyAlbumError.historyUnavailable {
            // 直後の印が読めないのは、書けた後のことがある（タスク8.5）。直前の印が読めずに書いていないこともあるので、
            // 中身を読み直して、加えようとした写真のうち入っていた写真だけを届いたとする（窓は無い）
            attempt.delivered = await rereadDelivered(remaining, in: albumID)
            attempt.failure = .historyUnavailable
        } catch {
            // 加えられなかった（断られた・空き容量の不足・許可の変更など）。全部か無しかなので、何も加わっていない（要件8.17）
            attempt.failure = Self.featureError(error)
        }
        return attempt
    }

    /// 直後の印が読めなかったときに中身を読み直し、加えようとした写真のうち入っていた写真を返す
    ///
    /// 読み直せない（投げた）・消えていた（nil）ときは空にする（届いたと分からない写真は追加済みにしない・要件8.17）
    private func rereadDelivered(_ requested: [SkyPhotoID], in albumID: SkyAlbumID) async -> Set<SkyPhotoID> {
        guard let snapshot = try? await albums.album(id: albumID) else {
            return []
        }
        return Set(requested).intersection(snapshot.memberIDs)
    }

    /// 渡した結果を記録に残す（deliver の 6）
    ///
    /// - 計画の写真（加える写真と除外）の記録を読み、applyResult で書き換える。加えた写真（delivered）ともう入っていた写真
    ///   （alreadyPresent）だけを追加済みにし、除外は届き方によらず除外にする（要件8.17・タスク10.6）。時刻は時計の今
    /// - もう入っていた写真は、自動追加の回でも「手」と記録する（利用者が写真アプリで入れた写真を、自動で入れた数に混ぜないため）
    /// - 書き込みの窓があれば、状態を読み直してから窓を足す（加えている間に書かれた状態の項目を消さないため）
    /// - 書き換えた記録と状態を 1 回の commit で書く（全部か無しか・要件5.7）。書くものが無ければ commit しない
    /// - Returns: 記録や状態を読めない・保存できなかったときのエラー（読めなければ保存しない）。書けた・書くものが無ければ nil
    private func recordResult(
        _ plan: SkyApplyPlan,
        delivered: Set<SkyPhotoID>,
        alreadyPresent: Set<SkyPhotoID>,
        automatically: Bool,
        window: SkySelfWriteWindow?
    ) async -> SkyAlbumError? {
        do {
            let records = try await store.records(.ids(Set(plan.toAdd).union(plan.toExclude)))
            let index = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
            let written = SkyAlbumRules.applyResult(
                plan, delivered: delivered.union(alreadyPresent), automatically: automatically, records: index, at: now()
            ).map { record -> SkyPhotoRecord in
                guard alreadyPresent.contains(record.id) else {
                    return record
                }
                var manual = record
                manual.membership = .added(automatically: false)
                return manual
            }
            var nextState: SkyAlbumStoreState?
            if let window {
                // 状態は読み直す（最初に読んだ状態を丸ごと書き戻さない）。前の窓は残し、今回の窓を後ろに足す
                var latest = try await store.loadState()
                latest.pendingSelfWrites.append(window)
                nextState = latest
            }
            guard !written.isEmpty || nextState != nil else {
                return nil
            }
            try await store.commit(SkyRecordBatch(upserts: written, state: nextState))
            return nil
        } catch {
            return Self.featureError(error)
        }
    }

    /// resolve の中身（エラーの写しは resolve が行う）
    private func resolveFeature(_ choice: SkyAlbumChoice) async throws -> SkyAlbumSnapshot {
        // 1. 記録を読む（読めなければここで投げ、作らない）
        let state = try await store.loadState()

        // 2. 記録に ID があれば、選択を見ずに記録のアルバムを使う（二度押しで 2 つ目を作らない）
        if let recordedID = state.albumID {
            guard let snapshot = try await albums.album(id: recordedID) else {
                // 消えた後の作り直しはタスク12.3 の口だけ。ここでは作らず、記録も書かない（要件8.9）
                throw SkyAlbumError.albumMissing
            }
            return snapshot
        }

        switch choice {
        case let .use(chosenID):
            // 3. 選んだアルバムを ID で読む。名前の一覧に今も入っているかは見ない（ID で見分ける・要件8.4）
            guard let snapshot = try await albums.album(id: chosenID) else {
                throw SkyAlbumError.albumMissing
            }
            try await recordAlbumID(chosenID, onto: state)
            return snapshot

        case .createNew:
            // 4. 作る口は 1 回だけ呼ぶ（同じ名前を探し直さない・失敗しても頼み直さない＝2 つ目を作らない）
            let createdID = try await albums.createAlbum(titled: title)
            try await recordAlbumID(createdID, onto: state)
            // 作った直後のアルバムは空。読み直さずに返す（中身はタスク12.2 の deliver が読む）
            return SkyAlbumSnapshot(id: createdID, title: title, memberIDs: [])
        }
    }

    /// 読んだ状態の albumID だけを差し替えて、1 回の commit で書く（要件8.1）
    ///
    /// - 設定・変更履歴の印・書き込みの窓・初回スキャン済みは、読んだ値のまま残す
    /// - commit が投げたら、そのまま投げる（何も反映されていない）
    private func recordAlbumID(_ albumID: SkyAlbumID, onto state: SkyAlbumStoreState) async throws {
        var next = state
        next.albumID = albumID
        try await store.commit(SkyRecordBatch(state: next))
    }

    /// recreate の中身（エラーの写しは recreate が行う）
    private func recreateFeature() async throws -> SkyAlbumSnapshot {
        // 1. 記録の状態を読む（読めなければここで投げ、ライブラリを呼ばない）
        let state = try await store.loadState()

        // 2. 記録に ID が無ければ作らない（ID が無いときに作るのは、確定のときの resolve(.createNew) だけ・要件8.1）
        guard let recordedID = state.albumID else {
            throw SkyAlbumError.albumMissing
        }

        // 3. 記録の ID のアルバムがあれば、作らず書かずに返す（二度押し・名前が変えられていても、そのまま・要件8.12）。
        //    許可が足りなければ album(id:) が投げるので、消えたとは扱わずにそのまま投げる（要件4.14）
        if let snapshot = try await albums.album(id: recordedID) {
            return snapshot
        }

        // 4. 消えていた。作る前に、前の追加済みの写真を読み、今もライブラリにあるかを確かめる
        //    （作った後に読めない・確かめられないと、作ったアルバムだけが残るため、作る前に読む）
        let records = try await store.records(.all)
        // 前の追加済み（手で加えたか自動かと、判定は問わない・R11）
        let previouslyAdded = Set(records.compactMap { record -> SkyPhotoID? in
            guard case .added = record.membership else {
                return nil
            }
            return record.id
        })
        // 追加済みが無ければ、確かめる写真が無いので読み取りの口を呼ばない（タスク12.2 の渡す口と同じ考え方）。
        // afterRecreate には「追加済みを全部入れて読んだ」今もある写真を渡す（入れ忘れた追加済みは、次の照合で除外になる・タスク10.9）
        let existing: Set<SkyPhotoID> = if previouslyAdded.isEmpty {
            []
        } else {
            try await reader.existingIDs(among: previouslyAdded)
        }
        // 戻す記録は、作る前に決めておく（規則は値を返すだけで、失敗の口を持たない）
        let returned = SkyAlbumRules.afterRecreate(records, existing: existing, at: now())

        // 5. 決まった名前で 1 回だけ作る（名前で探さない・要件8.4。失敗しても頼み直さない＝2 つ目を作らない）
        let createdID = try await albums.createAlbum(titled: title)

        // 6. 戻した記録と、1. で読んだ状態の albumID だけを差し替えた状態を、1 回の commit で書く（全部か無しか・要件5.7）。
        //    分けて書くと、間で止まったときに新しい ID だけが残り、追加済みのまま残った写真が次の照合で全部除外になるため（タスク10.9 の申し送り）
        var next = state
        next.albumID = createdID
        try await store.commit(SkyRecordBatch(upserts: returned, state: next))

        // 7. 作った直後のアルバムは空。読み直さずに返す。前の追加済みは入れない（確認の画面で確定したときだけ入る・要件8.11）
        return SkyAlbumSnapshot(id: createdID, title: title, memberIDs: [])
    }

    /// removeFromAlbum の中身（エラーの写しは removeFromAlbum が行う・タスク14.5）
    private func removeFeature(_ id: SkyPhotoID) async throws -> Bool {
        // 1. 記録の状態と、その写真の記録を読む（追加済みでなければ、アルバムを呼ばない）
        let state = try await store.loadState()
        guard let record = try await store.records(.ids([id])).first, case .added = record.membership else {
            return false
        }

        // 2. 記録の ID のアルバムを読む（無ければ作らず、名前でも探さない・要件8.8。許可が足りなければ投げたまま・要件4.14）
        guard let albumID = state.albumID, try await albums.album(id: albumID) != nil else {
            throw SkyAlbumError.albumMissing
        }

        // 3. 1 回の変更で外す（頼み直さない）。窓は窓口が返したまま足す
        //    （ライブラリにもう無い写真は窓口が書かずに前後が同じ印の窓を返す。その窓も足す＝段階2 では何も覆わない）
        var window: SkySelfWriteWindow?
        do {
            window = try await albums.remove([id], from: albumID)
        } catch SkyAlbumError.historyUnavailable {
            // 直後の印が読めないのは、書けた後のことがある。直前の印が読めずに書いていないこともあるので、中身を読み直す
            guard let reread = try? await albums.album(id: albumID), !reread.memberIDs.contains(id) else {
                throw SkyAlbumError.historyUnavailable
            }
        }

        // 4. 記録を除外にし（関係と時刻だけ）、窓があれば状態を読み直して後ろに足し、1 回で書く
        var excluded = record
        excluded.membership = .excluded
        excluded.updatedAt = now()
        var nextState: SkyAlbumStoreState?
        if let window {
            // 状態は読み直す（最初に読んだ状態を丸ごと書き戻さない。deliver と同じ）
            var latest = try await store.loadState()
            latest.pendingSelfWrites.append(window)
            nextState = latest
        }
        try await store.commit(SkyRecordBatch(upserts: [excluded], state: nextState))
        return true
    }

    /// 本機能のエラーはそのまま、それ以外（取り消し）は cancelled にする（中身は捨てる・要件14.3）
    private static func featureError(_ error: Error) -> SkyAlbumError {
        (error as? SkyAlbumError) ?? .cancelled
    }
}
