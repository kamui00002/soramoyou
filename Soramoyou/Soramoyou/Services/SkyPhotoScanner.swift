//
//  SkyPhotoScanner.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムのスキャン（Kiro sky-photo-auto-album タスク11.2・タスク11.3・タスク11.4・設計の「スキャン」の節）
//
//  - 渡された対象（規則が決めた並び・要件5.13 の新しい順）を、決まった枚数ずつの窓に分けて判定し、
//    窓ごとに 1 回まとめて記録へ保存する（要件12.2）。同時に判定する数と、まとめて保存する数は SkyScanPolicy で決める
//  - 持つのは、読み取りの口・判定・記録の口・端末の状態の 4 つだけ。アルバムの口も PhotoKit も持たないので、
//    アルバムと写真のどちらにも書けない（要件5.10。型で守る）
//  - 画像は 1 枚を判定する処理の中だけで持つ。保存する記録の型に画像の欄は無く、ファイルにも書き出さない（要件12.8）
//  - 通信の状態は受け取らず、見ない（要件6.6。取り出しはタスク8.3 の窓口が通信なしで行う）
//  - 窓の全部の写真に結果（判定済みか未処理）が付く。取り出せない写真と判定器が投げた写真は、理由を付けた未処理にし、
//    止めずにほかの写真の判定を続ける（要件6.2・6.3。タスク11.3・2026-12-01 の利用者の決定）。理由の写し方は：
//    端末に無い → iCloudOnly ／ 許可の不足 → permissionChanged（その 1 枚に気づいたらスキャンを止める・下の「止める」）／
//    そのほかの取り出しの失敗 → loadFailed ／ 判定器が投げた → loadFailed。
//    途中で止まった（interrupted）は、止める知らせの時点で判定中だった写真だけに付ける（タスク11.4）。
//    PhotoKit の中断（operationInterrupted）は、今までどおり loadFailed にする（利用者が承認した案）
//  - 判定の結果は、窓を判定し終えた直後にその窓の全部の写真の記録を 1 回だけ読み、規則の mergeJudgement（タスク10.3）で合わせる。
//    除外と追加済み・確認の選択を変えない（要件10.8）。スキャン中に確認の画面や出口が書いた関係を、古い値で戻さないため
//  - 判定済みの記録に未処理が来たときは書かない（規則が記録をそのまま返すので、同じ記録を書き直さない）。
//    未処理→未処理（理由と時刻が今のものになる）と、記録の無い写真の未処理（新しい未処理の記録）は書く
//  - 書く記録が無い窓は保存しない（読みはする。読まないと書くかどうかが分からない）。進み具合は窓ごとに 1 回流す
//  - 未処理の件数は、この回の結果から理由ごとに数える（判定済みの記録のまま残った写真も、この回の未処理として数える）。
//    完了のときは「判定した数＋未処理の合計＝総数」になる（要件5.4・6.4）
//  - 対象は選ばない（規則の scanTargets・rescanTargets が決める）。ライブラリも読み直さず、
//    渡された並びを 1 回回し終えたら completed を流す（判定済みの写真が取り出せずに前の判定のまま残っても、回り続けない）
//  - 記録の口が投げたら、その場で stopped(そのエラー) を流して終える。前の窓の保存は残る（2026-11-30 の利用者の決定）
//  - 始め方（タスク11.4）：start の中で同期に「走っている」の印を立てる。すでに走っていれば、2 つ目の流れは何も流さずに
//    すぐ閉じる（1 つ目は続ける）。端末の状態の流れを先に取り、その後で今の温度を読む（タスク11.1 の決まり）。
//    どの道で終わっても、端末の状態の流れを読むのをやめ（受け取りが外れる）、印を下ろしてから進み具合の流れを閉じる
//    （以上、利用者が承認した案）。低電力の知らせでは何もしない（要件12.5・12.6 は係の持ち分・利用者が承認した案）
//  - 温度が高い＝一時停止（要件12.4・利用者が承認した案）：新しい写真を始めない。判定中の写真は終わるまで待ち、判定済みとして扱う
//    （一時停止は「止まった」でないので interrupted にしない）。その窓のここまでの写真を、いつもの窓と同じ形で保存して数え、
//    running を流さずに pausedThermal だけを流して待つ。温度が下がったら、同じ並びの残りから続ける（数も続く。
//    残りは commitEvery 枚ずつの窓に分け直す）。始めから高いときは、1 枚も取り出さずに、pausedThermal を 1 回流して待つ（Claudeが決めた）。
//    走っている間の「ふつう」と、一時停止中に重ねて来た「高い」は何もしない（Claudeが決めた）
//  - 止める（係の pause()・stop()〔背面＝D11・OFF〕・メモリの警告・許可の低下・流れの手放し〔.cancelled のときだけ〕）：
//    新しい写真を始めない。取り消すのは判定の子の処理（取り出しと判定）だけで、保存の道筋は取り消さない
//    （窓口・判定・記録の口は Swift の取り消しを見ないので、子の処理が返るのを待ってから進む）。
//    止める知らせの時点で判定中だった写真は、結果が返っても interrupted にする（今の記録が判定済みなら書かない＝前の判定を残す・R6）。
//    その窓で判定し終えていた写真と interrupted の写真を、いつもの窓と同じ形で 1 回で保存する。始めていない写真は書かない（要件5.7）。
//    interrupted の写真は、この回の未処理（pending[.interrupted]）に数える（書かなかった写真も数える・Claudeが決めた）。
//    最後の段階は、pause() → pausedByUser（2026-12-01 の利用者の決定。スキャンに再開の口は置かない）／
//    許可の低下 → stopped(.permissionInsufficient(その状態))（気づいた 1 枚は permissionChanged、ほかの判定中の写真は interrupted。
//    2026-12-01 の利用者の決定）／メモリの警告・stop()・流れの手放し → stopped(nil)／止めるときの記録の読み・保存の失敗 → stopped(そのエラー)
//    （空き容量の不足もここ・要件12.7）。止める知らせは最初の 1 つだけを使う（Claudeが決めた）
//  - 温度で一時停止している間の pause() → pausedByUser、stop()・メモリの警告・流れの手放し → stopped(nil)（Claudeが決めた）。
//    走っていないときの pause()・stop() は何もしない（Claudeが決めた）
//  - 止める知らせ・温度は、新しい窓を始める前と、窓を終えた後（保存し終えた後）に見る。窓を終えた後で止める知らせがあれば、
//    残りが無くても running と completed を流さずに最後の段階を流す（最後の窓を保存し終えた直後の pause() は pausedByUser になる。
//    Claudeが決めた）。温度は、残りがあるときだけ一時停止にする（回し終えたなら completed）
//  - ログは出さない（写真の識別子を補間しないため・要件14.6）
//  - 判定は初めて要るときに組む（タスク15.1・要件10.16）。判定の部品は作るときに Vision のラベルの一覧を読んで投げうるので、
//    作るときは組まず、組む口だけを持つ。版を聞かれたとき（classifierVersion）か、まだ組んでいないのに始めたときに、
//    この actor の上（メインの外）で組む。組めたら覚えて 2 回目からは組まず、組めなかったら覚えない（次に聞かれたら組み直す。
//    2026-12-04 の利用者の決定）。部品のエラーは classifierUnavailable に直す（直すのはここ 1 か所）。
//    対象を決める版と記録に付く版は、覚えた 1 つの判定から取る（今までの「同じ判定から取る」の決まりのまま）
//  - 始めるときに組めなければ、走っている印も端末の状態の流れも取らずに、stopped(classifierUnavailable) を 1 つ流して閉じる
//    （印を立ててから失敗すると、印が残って次の start が空振りし続けるため。係はいつも先に版を聞くので、係の道では起きない。
//    スキャンを直接呼ぶ口のための守り・Claudeが決めた）。判定を渡して作る口（init(reader:classifier:...)）も残す
//  - 1 枚終えるごとに呼ぶ口（onPhotoFinished・タスク23.1・要件17.11）：判定の子の処理が 1 つ返るたびに 1 回呼ぶ
//    （未処理・途中で止まった写真も数える）。OS へ進み具合を知らせるためだけの口で、進み具合の流れ・保存・数え方は変えない。
//    保存の前に呼ぶので、呼ばれた数は「記録に残った数」ではない
//

import Foundation

// MARK: - 進み具合

/// スキャンの段階（設計の SkyScanPhase。一時停止の 2 つはタスク11.4 で足した）
enum SkyScanPhase: Equatable, Sendable {
    /// 判定を続けている（窓 1 つを終えるたびに流す。保存の無い窓でも流す・タスク11.3）。
    /// 窓を終えたときに止める知らせか温度の一時停止があれば、running の代わりにその段階を流す（タスク11.4）
    case running
    /// 利用者の中断で止めて、流れを閉じた（要件5.6・タスク11.4）。スキャンに再開の口は無い。
    /// 再開は、係が規則（タスク10.2 の scanTargets・rescanTargets）で対象を出し直して start し直す（件数は 0 から始まる。
    /// 2026-12-01 の利用者の決定）
    case pausedByUser
    /// 端末の温度が高いので一時止めている（要件12.4・タスク11.4）。流れは閉じずに待ち、温度が下がったら残りから続ける
    case pausedThermal
    /// 渡された対象を回し終えた
    case completed
    /// 止まった。メモリの警告・係の stop()（背面・OFF）・流れの手放しは nil、許可の低下は permissionInsufficient(その状態)（タスク11.4）。
    /// 記録の口が投げたときは、そのエラー（本機能のエラーに直したもの。空き容量の不足もここ・要件12.7）
    case stopped(SkyAlbumError?)
}

/// スキャンの進み具合（設計どおり）
///
/// - total は渡された対象の数。judged・sky・hold・nonSky は、判定できて記録に保存できた写真だけを数える
/// - pending（未処理の件数・理由ごと）は、この回の結果から数える（要件5.4・6.4・タスク11.3）。
///   判定済みの記録のまま残った写真（書かない写真）も、この回の未処理として数える。1 件以上の理由だけを入れる（0 件の鍵は入れない）
/// - 完了のときは「judged＋pending の合計＝total」になる
struct SkyScanProgress: Equatable, Sendable {
    var kind: SkyScanKind
    var total: Int
    var judged: Int
    var sky: Int
    var hold: Int
    var nonSky: Int
    var pending: [SkyPendingReason: Int]
    var phase: SkyScanPhase
}

// MARK: - スキャン

/// 写真を少しずつ判定して、記録に保存するスキャン（タスク11.2・タスク11.3・タスク11.4）
actor SkyPhotoScanner {
    // MARK: - Properties

    /// 写真ライブラリを読む口（画像を取り出すだけに使う。アルバムの口は持たない・要件5.10）
    private let reader: any SkyPhotoLibraryReading
    /// 判定を組む口（初めて要るときに、この actor の上で呼ぶ・タスク15.1）
    private let makeClassifier: @Sendable () throws -> any SkyPhotoClassifying
    /// 組めた判定（版つきの結果を返す）。まだ組んでいない・組めなかったときは nil（タスク15.1）
    private var classifier: (any SkyPhotoClassifying)?
    /// 端末の記録
    private let store: any SkyAlbumRecordStoring
    /// 端末の状態（温度・低電力・メモリの警告。タスク11.1 の部品・テストでは偽物）
    private let conditions: any SkyDeviceConditionsProviding
    /// 同時に判定する数・まとめて保存する数・縮小版を許すか（要件12.2・D14・D15）
    private let policy: SkyScanPolicy
    /// 記録を書き換える時刻を読む時計（テストでは止まった時計に替える）
    private let now: @Sendable () -> Date
    /// 今走っているスキャンの「止める・一時止める」の印（走っていなければ nil）。
    /// start の中で同期に立て、走り終えて端末の状態の流れを読むのをやめた後で下ろす（タスク11.4）
    private var control: SkyScanControl?

    // MARK: - Init

    /// 判定を組む口を受け取って作る（本番の組み立てが使う・タスク15.1）。作るときは組まない（何も読まない・要件10.16）
    /// - Parameters:
    ///   - reader: 写真ライブラリを読む口
    ///   - makeClassifier: 判定を組む口（初めて要るときに 1 回だけ呼ぶ。組めなかったときは、次に要るときにまた呼ぶ）
    ///   - store: 端末の記録
    ///   - conditions: 端末の状態（温度・低電力・メモリの警告の知らせと、今の温度）
    ///   - policy: スキャンの進め方
    ///   - now: 記録を書き換える時刻を読む時計（mergeJudgement の at に渡す）。
    ///     既定はクロージャで包む（`Date.init` をそのまま渡すと @Sendable への変換の警告が出るため）
    init(
        reader: any SkyPhotoLibraryReading,
        makeClassifier: @escaping @Sendable () throws -> any SkyPhotoClassifying,
        store: any SkyAlbumRecordStoring,
        conditions: any SkyDeviceConditionsProviding,
        policy: SkyScanPolicy,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.reader = reader
        self.makeClassifier = makeClassifier
        self.store = store
        self.conditions = conditions
        self.policy = policy
        self.now = now
    }

    /// 組んだ判定を渡して作る（テストと、判定をもう持っている呼び出し側の口）。渡した判定を返す組む口に包む
    /// - Parameters:
    ///   - reader: 写真ライブラリを読む口
    ///   - classifier: 判定
    ///   - store: 端末の記録
    ///   - conditions: 端末の状態（温度・低電力・メモリの警告の知らせと、今の温度）
    ///   - policy: スキャンの進め方
    ///   - now: 記録を書き換える時刻を読む時計
    init(
        reader: any SkyPhotoLibraryReading,
        classifier: any SkyPhotoClassifying,
        store: any SkyAlbumRecordStoring,
        conditions: any SkyDeviceConditionsProviding,
        policy: SkyScanPolicy,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.init(
            reader: reader, makeClassifier: { classifier }, store: store, conditions: conditions, policy: policy, now: now
        )
    }

    // MARK: - 判定の版（タスク15.1）

    /// 判定の版。係が規則で対象を決めるときに使う（対象を決める版と記録に付く版を、同じ判定から取るため）。
    /// まだ組んでいなければ、ここで組む（この actor の上・メインの外）
    /// - Throws: 組めなければ classifierUnavailable（覚えないので、次に呼ばれたら組み直す）
    func classifierVersion() throws -> SkyClassifierVersion {
        try preparedClassifier().version
    }

    /// 覚えた判定を返す。まだ組んでいなければ組み、組めたら覚える。
    /// 組む間に await を挟まない（actor の中で同期に組むので、同時に 2 回組むことはない）
    /// - Throws: 組めなければ classifierUnavailable（部品のエラーは持たない。覚えない）
    private func preparedClassifier() throws -> any SkyPhotoClassifying {
        if let classifier {
            return classifier
        }
        let made: any SkyPhotoClassifying
        do {
            made = try makeClassifier()
        } catch {
            throw SkyAlbumError.classifierUnavailable
        }
        classifier = made
        return made
    }

    // MARK: - スキャンを始める・止める

    /// 渡された対象を判定して記録に保存し、進み具合を流す
    ///
    /// - 窓（policy.commitEvery 枚ずつ）を終えるたびに running を 1 回流し（保存の無い窓でも流す）、最後に completed を流す
    /// - 取り出せない写真・判定器が投げた写真は未処理にして続ける（タスク11.3）。許可の不足に気づいたら止める（タスク11.4）
    /// - 記録の口が投げたら stopped(そのエラー) を流して終える。前の窓の保存は残る
    /// - 温度が高い間は pausedThermal を流して待ち、下がったら残りから続ける。止める知らせが来たら、
    ///   最後の段階（pausedByUser か stopped）を流して終える（タスク11.4。決め事はファイルの頭のとおり）
    /// - 流れを手放す（読む側が止めた・流れを捨てた）と止める。すでに走っていれば、何も流さずにすぐ閉じる流れを返す
    /// - Parameters:
    ///   - kind: スキャンの種類（進み具合にそのまま載せる）
    ///   - targets: 判定する写真（規則が決めた並び。この並びのまま判定する）
    /// - Returns: 進み具合の流れ（終わると閉じる）
    func start(kind: SkyScanKind, targets: [SkyPhotoID]) -> AsyncStream<SkyScanProgress> {
        start(kind: kind, targets: targets, onPhotoFinished: nil)
    }

    /// 1 枚終えるごとの知らせつきで始める（タスク23.1・要件17.11）。ほかは start(kind:targets:) と同じ
    ///
    /// 既定値の引数にせず口を分けたのは、テストの口（SkyScannerUnderTest）が start(kind:targets:) の形を求めるため
    /// - Parameters:
    ///   - kind: スキャンの種類
    ///   - targets: 判定する写真（この並びのまま判定する）
    ///   - onPhotoFinished: 判定の子の処理が 1 つ返るたびに、次の写真を始める前に 1 回呼ぶ（この actor の上で呼ぶので、すぐ戻ること）
    /// - Returns: 進み具合の流れ（終わると閉じる）
    func start(
        kind: SkyScanKind,
        targets: [SkyPhotoID],
        onPhotoFinished: (@Sendable () -> Void)?
    ) -> AsyncStream<SkyScanProgress> {
        // すでに走っていれば、2 つ目の流れは何も流さずにすぐ閉じる（1 つ目は続ける）。
        // 印はこの中で同期に立てるので、続けて呼ばれても 2 つ目が走り出すことはない（利用者が承認した案）
        guard control == nil else {
            return AsyncStream { continuation in
                continuation.finish()
            }
        }
        // まだ組んでいなければ、ここで判定を組む（タスク15.1）。組めなければ、印も端末の状態の流れも取らずに、
        // 止まったを 1 つ流して閉じる（印を立ててから失敗すると、次の start が空振りし続けるため・Claudeが決めた）
        let classifier: any SkyPhotoClassifying
        do {
            classifier = try preparedClassifier()
        } catch {
            let stopped = Tally(kind: kind, total: targets.count).progress(.stopped(.classifierUnavailable))
            return AsyncStream { continuation in
                continuation.yield(stopped)
                continuation.finish()
            }
        }
        // 先に端末の状態の流れを取り、その後で今の温度を読む（逆の順だと、読んでから流れを取るまでの間の変化を落とす・タスク11.1）
        let events = conditions.events()
        let control = SkyScanControl(thermalHigh: conditions.thermal == .high)
        self.control = control
        return AsyncStream { continuation in
            // 流れを手放したら止める（.cancelled のときだけ。こちらが閉じた .finished では何もしない・利用者が承認した案）
            continuation.onTermination = { termination in
                if case .cancelled = termination {
                    control.requestStop(.released)
                }
            }
            Task {
                await self.run(
                    kind: kind, targets: targets, classifier: classifier, events: events, control: control,
                    onPhotoFinished: onPhotoFinished, continuation: continuation
                )
            }
        }
    }

    /// 利用者の中断（要件5.6）。判定中の写真を interrupted にして保存し、pausedByUser を流して閉じる（2026-12-01 の利用者の決定）。
    /// 走っていないときは何もしない。再開は、係が規則で対象を出し直して start し直す（再開の口は置かない）
    func pause() {
        control?.requestStop(.pause)
    }

    /// 係が止める（背面に回った〔D11〕・本機能を OFF にした）。判定中の写真を interrupted にして保存し、stopped(nil) を流して閉じる。
    /// 走っていないときは何もしない
    func stop() {
        control?.requestStop(.stop)
    }

    // MARK: - Private Methods

    /// 1 枚の結果（写真と、判定済みか未処理の結果）
    private struct PhotoOutcome {
        let id: SkyPhotoID
        let outcome: SkyJudgeOutcome
        /// 判定した画像を頼む前の、写真の編集日時（未処理なら nil・タスク21.5）
        let modificationDate: Date?
    }

    /// 数え上げ（窓を読めて、要るなら保存できた後で数える）
    private struct Tally {
        let kind: SkyScanKind
        let total: Int
        var judged = 0
        var sky = 0
        var hold = 0
        var nonSky = 0
        /// 未処理の件数（理由ごと）。数えるときに足すので、1 件以上の理由だけが入る
        var pending: [SkyPendingReason: Int] = [:]

        /// 1 枚の結果を数える
        /// - 判定済みは、判定した数と区分に数える
        /// - 未処理は、理由ごとに数える。判定済みの記録のまま残った写真（書かない写真）も、
        ///   この回の未処理として数える（記録から数えると、前の判定のまま残った写真が入らないため。タスク11.2 からの申し送り①）
        mutating func count(_ outcome: SkyJudgeOutcome) {
            switch outcome {
            case let .judged(classification, _):
                judged += 1
                switch classification.verdict {
                case .sky:
                    sky += 1
                case .hold:
                    hold += 1
                case .nonSky:
                    nonSky += 1
                }
            case let .pending(reason):
                pending[reason, default: 0] += 1
            }
        }

        /// 今の数で進み具合を作る
        func progress(_ phase: SkyScanPhase) -> SkyScanProgress {
            SkyScanProgress(
                kind: kind, total: total, judged: judged, sky: sky, hold: hold, nonSky: nonSky,
                pending: pending, phase: phase
            )
        }
    }

    /// 1 回の走り。端末の状態の知らせを読みながらスキャンし、どの道で終わっても、知らせを読むのをやめてから流れを閉じる
    private func run(
        kind: SkyScanKind,
        targets: [SkyPhotoID],
        classifier: any SkyPhotoClassifying,
        events: AsyncStream<SkyDeviceConditionEvent>,
        control: SkyScanControl,
        onPhotoFinished: (@Sendable () -> Void)?,
        continuation: AsyncStream<SkyScanProgress>.Continuation
    ) async {
        // 端末の状態の知らせを読み、印へ渡す（1 つの流れを読むのは、ここ 1 か所だけ・タスク11.1）。
        // 渡す処理は鍵の中でその場で終わるので、次の知らせを求めるのは、前の知らせを印に入れた後になる
        let listener = Task {
            for await event in events {
                control.handle(event)
            }
        }
        await scan(
            kind: kind, targets: targets, classifier: classifier, control: control,
            onPhotoFinished: onPhotoFinished, continuation: continuation
        )
        // どの道で終わっても、知らせを読むのをやめ、読む処理が終わるまで待つ（ここで OS の知らせの受け取りが外れる・利用者が承認した案）
        listener.cancel()
        await listener.value
        // 走っている印を下ろしてから流れを閉じる（閉じたのを見てから呼ばれた start を受け付けるため）
        self.control = nil
        continuation.finish()
    }

    /// スキャンの本体。窓ごとに「判定 → その窓の記録を読む → 合わせる → （書く記録があれば）1 回保存 → 数える → running」を繰り返す。
    /// 新しい窓を始める前と窓を終えた後に、止める知らせと温度を見る（タスク11.4）
    private func scan(
        kind: SkyScanKind,
        targets: [SkyPhotoID],
        classifier: any SkyPhotoClassifying,
        control: SkyScanControl,
        onPhotoFinished: (@Sendable () -> Void)?,
        continuation: AsyncStream<SkyScanProgress>.Continuation
    ) async {
        var tally = Tally(kind: kind, total: targets.count)
        // 次に始める写真の位置。窓はここから commitEvery 枚ずつ作る（温度の一時停止で窓を切ったら、残りから作り直す）。
        // 0 以下の値で止まらないよう、少なくとも 1 枚ずつに分ける
        let step = max(1, policy.commitEvery)
        var position = 0
        while true {
            // 止める知らせがあれば、新しい窓を始めずに最後の段階を流して終える（ここでは判定中の写真も、保存していない判定も無い）
            if let reason = control.stopReason {
                continuation.yield(tally.progress(reason.phase))
                return
            }
            // 渡された並びを回し終えた
            guard position < targets.count else {
                break
            }
            // 温度が高い間は、新しい窓を始めずに pausedThermal を流して待つ（始めから高いときも、1 枚も取り出さずにここで待つ）。
            // 温度が下がるか止める知らせが来たら、頭から見直す
            if control.isThermalHigh {
                continuation.yield(tally.progress(.pausedThermal))
                await control.waitUntilResumable()
                continue
            }

            let window = Array(targets[position ..< min(position + step, targets.count)])
            // 始めた写真（窓の頭から started 枚）だけに結果（判定済みか未処理）が付く。窓の並びのまま
            let judged = await judge(
                window, startingAt: position, classifier: classifier, control: control, onPhotoFinished: onPhotoFinished
            )
            position += judged.started
            // 1 枚も始めなかった窓（窓を作った直後に知らせが来た）は、読まずに頭から見直す
            guard !judged.photos.isEmpty else {
                continue
            }
            let photos = judged.photos

            // 窓を判定し終えた直後に、窓の全部の写真の記録を 1 回だけ読む（途中で書かれた除外・追加済みを戻さないため）。
            // 未処理だけの窓でも読む（今の記録が判定済みかどうかで、書くかどうかが決まるため）
            let current: [SkyPhotoRecord]
            do {
                current = try await store.records(.ids(Set(photos.map(\.id))))
            } catch {
                // 読めない記録を空として合わせると、除外と追加済みを消してしまうので、その場で止める（その窓は数えない）
                continuation.yield(tally.progress(.stopped(Self.featureError(error, otherwise: .storeUnreadable))))
                return
            }
            let index = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })

            // 合わせる（関係と確認の選択は規則が保つ・タスク10.3）。時刻は窓ごとに 1 回読む
            let date = now()
            var upserts: [SkyPhotoRecord] = []
            for photo in photos {
                // 判定済みの記録に未処理が来たら書かない（規則は記録をそのまま返すので、同じ記録を書き直さない。
                // タスク11.2 からの申し送り③。途中で止まった写真の前の判定を残すのもここ・R6・タスク11.4）
                if Self.keepsJudgedRecord(photo.outcome, current: index[photo.id]) {
                    continue
                }
                upserts.append(SkyAlbumRules.mergeJudgement(
                    photo.outcome, modificationDate: photo.modificationDate, for: photo.id, in: index, at: date
                ))
            }

            // 書く記録がある窓だけ、1 回でまとめて保存する（全部が反映されるか、何も反映されない・要件5.7）。
            // 書く記録が無い窓は保存しない（空の保存をしない）
            if !upserts.isEmpty {
                do {
                    try await store.commit(SkyRecordBatch(upserts: upserts))
                } catch {
                    // 次の窓へ進まない（空き容量の不足では同じ失敗を繰り返すため・要件12.7）。その窓は数えない
                    continuation.yield(tally.progress(.stopped(Self.featureError(error, otherwise: .saveFailed))))
                    return
                }
            }

            // 読めて（要るなら）保存できた窓の、全部の写真を数え、窓 1 つにつき 1 回流す
            // （保存の無い窓でも、未処理の件数が変わるので流す。途中で止まった写真も、この回の未処理に数える）
            for photo in photos {
                tally.count(photo.outcome)
            }
            // 窓を終えた後で、止める知らせか、（残りがあって）温度が高ければ、running を流さずに頭へ戻り、その段階だけを流す
            // （一時停止の保存の後は running を別に流さない・Claudeが決めた）
            if control.stopReason != nil || (control.isThermalHigh && position < targets.count) {
                continue
            }
            continuation.yield(tally.progress(.running))
        }
        continuation.yield(tally.progress(.completed))
    }

    /// 判定済みの記録を書かずにそのまま残すか（結果が未処理で、今の記録が判定済みのとき）
    ///
    /// 記録が等しいかでは決めない（止まった時計のテストで、判定し直して同じ結果になった記録まで書かなくなるため）。
    /// 未処理→未処理（理由と時刻を今のものにする）と、記録の無い写真の未処理（新しい未処理の記録）は書く
    /// - Parameters:
    ///   - outcome: この回の結果
    ///   - current: 今の記録（無ければ nil）
    /// - Returns: 書かないなら true
    private static func keepsJudgedRecord(_ outcome: SkyJudgeOutcome, current: SkyPhotoRecord?) -> Bool {
        guard case .pending = outcome, let current, case .judged = current.outcome else {
            return false
        }
        return true
    }

    /// 窓の写真を、同時に policy.maxConcurrent 枚まで判定する。
    /// 止める知らせか温度の一時停止で新しい写真を始められなくなったら、この窓ではもう始めない（判定中の写真は待つ・タスク11.4）
    /// - Parameters:
    ///   - window: 窓の写真（並びのまま始める）
    ///   - base: 窓の先頭の、対象の中での位置（印の中で写真を見分ける鍵にする）
    ///   - classifier: この走りの判定（start で覚えた判定から取ったもの・タスク15.1）
    ///   - control: この走りの印
    ///   - onPhotoFinished: 1 枚終えるごとに呼ぶ口（無ければ nil・タスク23.1）
    /// - Returns: 始めた写真（窓の頭から started 枚）の結果を窓の並びにしたものと、始めた枚数
    private func judge(
        _ window: [SkyPhotoID],
        startingAt base: Int,
        classifier: any SkyPhotoClassifying,
        control: SkyScanControl,
        onPhotoFinished: (@Sendable () -> Void)?
    ) async -> (photos: [PhotoOutcome], started: Int) {
        // 子の処理に渡す値を手元に写す（actor の中の値を子の処理から読まないため）
        let reader = self.reader
        let longSide = classifier.inputLongSide
        let acceptsDegraded = policy.acceptsDegraded
        // 0 以下の値で止まらないよう、少なくとも 1 枚ずつは進める
        let limit = max(1, policy.maxConcurrent)

        return await withTaskGroup(
            of: (Int, SkyScanJudgement).self,
            returning: (photos: [PhotoOutcome], started: Int).self
        ) { group in
            // 終わった順に集める（同時に判定すると、終わる順は窓の並びと入れ替わる）
            var finishedOutcomes: [(offset: Int, judgement: SkyScanJudgement)] = []
            var next = 0
            // 一度始められなかったら、この窓ではもう始めない（窓を切る）
            var blocked = false
            // はじめに上限の数まで始める。始める前に印へ「始めた」を付ける（止める知らせが来ていれば始めない）
            while next < min(limit, window.count) {
                guard control.begin(base + next) else {
                    blocked = true
                    break
                }
                let offset = next
                let id = window[offset]
                group.addTask {
                    let outcome = await Self.judgeOne(
                        id, key: base + offset, control: control,
                        reader: reader, classifier: classifier, longSide: longSide, acceptsDegraded: acceptsDegraded
                    )
                    return (offset, outcome)
                }
                next += 1
            }
            // 1 枚終わるたびに次の 1 枚を始める（同時に判定する数を上限のまま保つ）
            while let finished = await group.next() {
                finishedOutcomes.append((offset: finished.0, judgement: finished.1))
                // 窓の終わりを待たずに知らせる（窓ごとだと、背面で間が空いて OS に止まったと見なされる恐れがあるため・要件17.11）
                onPhotoFinished?()
                guard !blocked, next < window.count else {
                    continue
                }
                guard control.begin(base + next) else {
                    blocked = true
                    continue
                }
                let offset = next
                let id = window[offset]
                group.addTask {
                    let outcome = await Self.judgeOne(
                        id, key: base + offset, control: control,
                        reader: reader, classifier: classifier, longSide: longSide, acceptsDegraded: acceptsDegraded
                    )
                    return (offset, outcome)
                }
                next += 1
            }
            // 窓の並びに戻す（子の処理は全部終わってから返るので、始めた写真が全部入っている）
            let photos = finishedOutcomes
                .sorted { $0.offset < $1.offset }
                .map {
                    PhotoOutcome(
                        id: window[$0.offset], outcome: $0.judgement.outcome, modificationDate: $0.judgement.modificationDate
                    )
                }
            return (photos: photos, started: next)
        }
    }

    /// 1 枚を、取り消せる子の処理（取り出しと判定）で判定する（タスク11.4）
    ///
    /// - 止める知らせのときは、この子の処理だけを取り消す（保存の道筋は取り消さない）。窓口と判定は Swift の取り消しを見ないので、
    ///   取り消しても結果が返るのを待ってから進む
    /// - 止める知らせの時点で判定中だった写真は、結果が返っても「途中で止まった」にする（要件5.7）
    /// - 許可の不足で取り出せなかったら、印へ知らせる（その 1 枚に気づいたら止める。気づいた 1 枚は permissionChanged のまま）
    /// - Returns: この写真の結果（判定済みか未処理）と、判定した画像の編集日時（未処理なら nil）
    private static func judgeOne(
        _ id: SkyPhotoID,
        key: Int,
        control: SkyScanControl,
        reader: any SkyPhotoLibraryReading,
        classifier: any SkyPhotoClassifying,
        longSide: Int,
        acceptsDegraded: Bool
    ) async -> SkyScanJudgement {
        let work = Task {
            await Self.fetchAndJudge(
                id, reader: reader, classifier: classifier, longSide: longSide, acceptsDegraded: acceptsDegraded
            )
        }
        // 取り消しの口を印に預ける（預ける前に止める知らせが来ていたら、その場で取り消す）
        control.attach(to: key) {
            work.cancel()
        }
        let result = await work.value
        if control.finish(key, lostPermission: result.lostPermission) {
            return SkyScanJudgement(outcome: .pending(.interrupted), modificationDate: nil)
        }
        return result.judgement
    }

    /// 1 枚を取り出して判定する。画像はこの関数の中だけで持つ（要件12.8）
    /// - Returns: 版つきの判定の結果。取り出せない・判定器が投げたときは、理由を付けた未処理（要件6.2・6.3・タスク11.3）。
    ///   許可の不足のときは、そのときの許可の状態も返す（止める理由に使う・タスク11.4）
    private static func fetchAndJudge(
        _ id: SkyPhotoID,
        reader: any SkyPhotoLibraryReading,
        classifier: any SkyPhotoClassifying,
        longSide: Int,
        acceptsDegraded: Bool
    ) async -> SkyScanFetchResult {
        switch await reader.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded) {
        case let .image(image):
            do {
                // 判定できたときだけ、画像を頼む前の編集日時を一緒に返す（10.9・タスク21.5）
                return try await SkyScanFetchResult(
                    judgement: SkyScanJudgement(outcome: classifier.judge(image), modificationDate: image.modificationDate),
                    lostPermission: nil
                )
            } catch {
                // 判定器が投げた写真は「取り出しの失敗」の未処理にする
                // （今の 4 つの理由に判定の失敗は無い。2026-12-01 の利用者の決定）
                return SkyScanFetchResult(pending: .loadFailed)
            }
        case .inCloudOnly:
            // 端末に無い（iCloud にしか無い）。ダウンロードはしない（要件6.1・6.2）
            return SkyScanFetchResult(pending: .iCloudOnly)
        case let .failed(.permissionInsufficient(state)):
            // 許可が変わった。この 1 枚は「許可が変わった」の未処理にし、止める理由にその状態を渡す（要件4.12・タスク11.4）
            return SkyScanFetchResult(pending: .permissionChanged, lostPermission: state)
        case .failed:
            // そのほかの取り出しの失敗（loadFailed のどの種類も含む・要件6.3。PhotoKit の中断も、途中で止まったにはしない）
            return SkyScanFetchResult(pending: .loadFailed)
        }
    }

    /// 記録の口のエラーを本機能のエラーにする（本機能のエラーでないものは otherwise に直す）
    private static func featureError(_ error: Error, otherwise fallback: SkyAlbumError) -> SkyAlbumError {
        (error as? SkyAlbumError) ?? fallback
    }
}

// MARK: - 1 枚の取り出しと判定の結果

/// 1 枚の判定の結果と、判定した画像の編集日時（タスク21.5）
private struct SkyScanJudgement: Sendable {
    /// この写真の結果（判定済みか未処理）
    let outcome: SkyJudgeOutcome
    /// 画像を頼む前の、写真の編集日時（未処理と、日時の無い写真では nil）
    let modificationDate: Date?
}

/// 判定の子の処理が返す値（タスク11.4）
private struct SkyScanFetchResult: Sendable {
    /// この写真の結果と、判定した画像の編集日時
    let judgement: SkyScanJudgement
    /// 許可の不足で取り出せなかったときの、そのときの許可の状態（それ以外は nil）
    let lostPermission: SkyLibraryAuthorization?

    init(judgement: SkyScanJudgement, lostPermission: SkyLibraryAuthorization?) {
        self.judgement = judgement
        self.lostPermission = lostPermission
    }

    /// 未処理の結果（編集日時は持たない）
    init(pending reason: SkyPendingReason, lostPermission: SkyLibraryAuthorization? = nil) {
        self.init(
            judgement: SkyScanJudgement(outcome: .pending(reason), modificationDate: nil), lostPermission: lostPermission
        )
    }
}

// MARK: - 止める・一時止めるの印

/// 1 回の走りの「止める・一時止める」の印（タスク11.4）
///
/// - 係の pause()・stop()（actor の中）、流れの手放し（onTermination）、端末の状態の知らせを読む処理、判定の子の処理から、
///   同時に触られる。どれもその場で終わる読み書きなので、鍵 1 つで守る
/// - 止める知らせは最初の 1 つだけを持つ（後から来た知らせで理由を変えない・Claudeが決めた）
/// - 判定中＝「始めた」印が付いていて、子の処理の結果をまだ受け付けていない写真。止める知らせの時点で判定中の写真に
///   「途中で止まった」の印を付け、預かった取り消しの口だけを呼ぶ（取り出しの前の写真も、始めた印があれば判定中に数える・Claudeが決めた）
/// - 温度は「高い」の印だけを持つ。一時停止の待ちは、走りの本体 1 つだけが使う
private final class SkyScanControl: @unchecked Sendable {
    /// 止める理由
    enum StopReason: Equatable {
        /// 利用者の中断（係の pause()）
        case pause
        /// 係が止めた（背面・OFF。係の stop()）
        case stop
        /// OS からメモリの警告を受けた（要件12.3）
        case memoryWarning
        /// 進み具合の流れが手放された（onTermination の .cancelled）
        case released
        /// 取り出しで許可の不足に気づいた（要件4.12。そのときの許可の状態）
        case permission(SkyLibraryAuthorization)

        /// 最後に流す段階（2026-12-01 の利用者の決定と、利用者が承認した案）
        var phase: SkyScanPhase {
            switch self {
            case .pause:
                .pausedByUser
            case .stop, .memoryWarning, .released:
                .stopped(nil)
            case let .permission(state):
                .stopped(.permissionInsufficient(state))
            }
        }
    }

    private let lock = NSLock()
    /// 最初の止める理由（nil なら止める知らせはまだ無い）
    private var stopValue: StopReason?
    /// 温度が高いか（始めは start で読んだ今の温度）
    private var thermalHigh: Bool
    /// 判定中の写真（始めた印が付いていて、結果をまだ受け付けていない写真の鍵）
    private var inFlight: Set<Int> = []
    /// 判定中の写真の、子の処理の取り消しの口
    private var cancellers: [Int: @Sendable () -> Void] = [:]
    /// 止める知らせの時点で判定中だった写真の鍵（結果が返っても途中で止まったにする）
    private var interrupted: Set<Int> = []
    /// 一時停止で待っている走りの本体（温度が下がるか、止める知らせが来たら起こす）
    private var resumeWaiter: CheckedContinuation<Void, Never>?

    /// - Parameter thermalHigh: start で読んだ今の温度が高いか
    init(thermalHigh: Bool) {
        self.thermalHigh = thermalHigh
    }

    /// 止める理由（無ければ nil）
    var stopReason: StopReason? {
        lock.withLock { stopValue }
    }

    /// 温度が高いか
    var isThermalHigh: Bool {
        lock.withLock { thermalHigh }
    }

    /// 新しい写真を始めてよいか。よければ判定中に入れる（止める知らせか温度の一時停止があれば始めない）
    func begin(_ key: Int) -> Bool {
        lock.withLock {
            guard stopValue == nil, !thermalHigh else {
                return false
            }
            inFlight.insert(key)
            return true
        }
    }

    /// 判定中の写真の、子の処理の取り消しの口を預かる。預ける前に止める知らせが来ていたら、その場で取り消す
    func attach(to key: Int, cancel: @escaping @Sendable () -> Void) {
        let cancelsNow = lock.withLock { () -> Bool in
            guard !interrupted.contains(key) else {
                return true
            }
            cancellers[key] = cancel
            return false
        }
        if cancelsNow {
            cancel()
        }
    }

    /// 子の処理の結果を受け付ける
    ///
    /// - 止める知らせの時点で判定中だった写真なら true（途中で止まったにする）
    /// - 許可の不足で取り出せず、止める知らせがまだ無ければ、許可の低下で止める。気づいたこの 1 枚は判定中から外してあるので、
    ///   途中で止まったにならない（permissionChanged のまま）。ほかの判定中の写真は途中で止まったにして取り消す（2026-12-01 の利用者の決定）
    /// - Parameters:
    ///   - key: 写真の鍵
    ///   - lostPermission: 許可の不足で取り出せなかったときの、そのときの許可の状態
    /// - Returns: 途中で止まったにするなら true
    func finish(_ key: Int, lostPermission: SkyLibraryAuthorization?) -> Bool {
        let (wasInterrupted, cancels) = lock.withLock { () -> (Bool, [@Sendable () -> Void]) in
            inFlight.remove(key)
            cancellers[key] = nil
            if interrupted.contains(key) {
                return (true, [])
            }
            guard let state = lostPermission, stopValue == nil else {
                return (false, [])
            }
            stopValue = .permission(state)
            return (false, markInFlightInterrupted())
        }
        // 取り消しの口は鍵の外で呼ぶ（子の処理の取り消しの処理が、この印を触っても止まらないように）
        for cancel in cancels {
            cancel()
        }
        return wasInterrupted
    }

    /// 止める知らせ。最初の 1 つだけを持ち、判定中の写真を途中で止まったにして取り消し、一時停止の待ちを起こす
    func requestStop(_ reason: StopReason) {
        let (cancels, waiter) = lock.withLock { () -> ([@Sendable () -> Void], CheckedContinuation<Void, Never>?) in
            guard stopValue == nil else {
                return ([], nil)
            }
            stopValue = reason
            let taken = resumeWaiter
            resumeWaiter = nil
            return (markInFlightInterrupted(), taken)
        }
        for cancel in cancels {
            cancel()
        }
        waiter?.resume()
    }

    /// 端末の状態の知らせを受け付ける
    ///
    /// - 温度が高い：新しい写真を始めない印を立てる（判定中の写真はそのまま）。一時停止中に重ねて来ても何もしない
    /// - 温度がふつう：印を下ろし、一時停止の待ちを起こす（走っている間なら何も変わらない）
    /// - 低電力：何もしない（要件12.5・12.6 は係の持ち分）
    /// - メモリの警告：止める（要件12.3）
    func handle(_ event: SkyDeviceConditionEvent) {
        switch event {
        case .thermalChanged(.high):
            lock.withLock {
                thermalHigh = true
            }
        case .thermalChanged(.normal):
            let waiter = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                thermalHigh = false
                let taken = resumeWaiter
                resumeWaiter = nil
                return taken
            }
            waiter?.resume()
        case .lowPowerChanged:
            break
        case .memoryWarning:
            requestStop(.memoryWarning)
        }
    }

    /// 温度が下がるか、止める知らせが来るまで待つ（どちらかが既にそうなら、すぐ戻る）
    func waitUntilResumable() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resumesNow = lock.withLock { () -> Bool in
                guard stopValue == nil, thermalHigh else {
                    return true
                }
                resumeWaiter = continuation
                return false
            }
            if resumesNow {
                continuation.resume()
            }
        }
    }

    /// 判定中の写真の全部に「途中で止まった」の印を付け、その取り消しの口を返す（鍵の中で呼ぶ）
    private func markInFlightInterrupted() -> [@Sendable () -> Void] {
        interrupted.formUnion(inFlight)
        return inFlight.compactMap { cancellers[$0] }
    }
}
