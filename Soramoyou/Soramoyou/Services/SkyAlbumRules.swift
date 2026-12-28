//
//  SkyAlbumRules.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの規則（Kiro sky-photo-auto-album タスク 10.2 から・設計の「規則」の節）
//
//  - 規則は、記録とライブラリの「見えたもの」から「すること」を返すだけの純粋な関数にする（PhotoKit・記録・時計を呼ばない）
//  - 表のテストは SoramoyouTests/SkyAlbumRulesTests.swift、規則を 1 か所ずつ破った作りの陽性対照は
//    SoramoyouTests/SkyAlbumRulesPositiveControlTests.swift に置く（壊した作りは出荷版に置かない）
//  - 今あるのはスキャンの対象（タスク 10.2・R5 の前半）と、再スキャンの対象・判定の結果の合わせ方（タスク 10.3・R5 の後半・R6）と、
//    確認の一覧・除外の取り消し（タスク 10.4・R1・R10）と、追加する写真の決め方・追加の結果の写し方（タスク 10.5・10.6・R7）と、
//    アルバムを読めないとき・見つからないときの照合（タスク 10.7・R2）と、アルバムを読めたときの比べ方（タスク 10.8・R3・R4）と、
//    作り直した後に確認待ちへ戻す写真の決め方（タスク 10.9・R11）と、自動で加える写真の規則（タスク 21.1・21.2・R9）と、
//    差分で判定する写真の規則（タスク 19.2・R8）と、変更履歴が使えないときの全件の突き合わせ（タスク 19.3・6.5）。
//    差分の規則と自動で加える写真の規則は、係の差分スキャンから呼ぶ（タスク 20.1・21.3）
//  - タスク15.5 で、ほかの版で判定した写真があるか（hasOtherVersion・10.7）を足し、確認待ちに戻すとき（R10・R11）に
//    非該当を保留に書き換えるようにした（2026-12-08 の 15.5 の問2 で利用者が決めた）
//

import Foundation

/// 写真の記録を、識別子で引ける形にしたもの（規則の入力）
typealias SkyRecordIndex = [SkyPhotoID: SkyPhotoRecord]

/// 追加を確定したときに、することの計画（SkyAlbumRules.applyPlan の結果・R7 の前半）
struct SkyApplyPlan: Equatable, Sendable {
    /// 専用アルバムに加える写真（記録の並びのまま）
    let toAdd: [SkyPhotoID]
    /// 除外として記録に残す写真（利用者が外した空の候補・7.9。記録へ写すのは applyResult）
    let toExclude: Set<SkyPhotoID>
}

/// 専用アルバムを読んだ様子（SkyAlbumRules.reconcile の入力・9.13・9.14・8.8）
///
/// - どれにするかは呼ぶ側が決める（全写真の許可が足りなくて読めなければ unreadable、
///   許可があってアルバム ID のアルバムがライブラリに無いときだけ missing。窓口の album(id:) の約束）
enum SkyAlbumObservation: Equatable, Sendable {
    /// 全写真の許可が無く、専用アルバムの中身を読めない（4.13・9.13）
    case unreadable
    /// 全写真の許可はあるが、記録したアルバム ID のアルバムがライブラリに無い（8.8・9.14）
    case missing
    /// 読めた（今の名前と中身）
    case present(SkyAlbumSnapshot)
}

/// 追加済みの記録と、専用アルバムの今の中身を比べた結果（SkyAlbumRules.reconcile の結果・R2〜R4）
struct SkyReconcileResult: Equatable, Sendable {
    /// 新しく除外にする写真（写真アプリで外したとみなす・9.7）
    let newlyExcluded: Set<SkyPhotoID>
    /// ライブラリから消えた写真（除外にせず、記録から取り除く側・9.9）
    let vanished: Set<SkyPhotoID>
}

/// 差分スキャンで、することの計画（SkyAlbumRules.diffPlan の結果・R8・タスク 19.2。
/// 変更履歴が使えないときの全件の突き合わせ SkyAlbumRules.fullResyncPlan も同じ形で返す・タスク 19.3）
///
/// - 設計の 1 行書き（toJudge・toRemove・shouldReconcile）に、toMark を足した（2026-12-24 の利用者の決定）。
///   印を立てずに変更履歴の印だけを進めると、取り出せなかった編集済みの写真が二度と判定されないため（10.9）
struct SkyDiffPlan: Equatable, Sendable {
    /// 判定する写真（library の並びのまま）
    let toJudge: [SkyPhotoID]
    /// 書き換えた記録：判定し直しの印を立てた記録と、除外の写真の、消えたと分かった時刻を付けた・外した記録（R12）。
    /// 範囲の写真が先（library の並び）、範囲の外の写真は後ろに識別子の順。両方の書き換えが同じ写真に重なっても、1 件にまとめる。
    /// 呼ぶ側は、変更履歴の印を進める保存で一緒に書く
    let toMark: [SkyPhotoRecord]
    /// 記録から取り除く写真（10.12・9.9）。除外の写真は、消えたと分かってから 30 日たったときだけ入る（9.16・R12）
    let toRemove: Set<SkyPhotoID>
    /// 専用アルバムの中身を比べるか（diffPlan はアルバムの変更が履歴に出たとき。fullResyncPlan はいつも）
    let shouldReconcile: Bool
}

/// 空写真の自動アルバムの規則（入出力を持たない関数の集まり）
enum SkyAlbumRules {
    /// 初回スキャンとその再開・「新しい写真を判定」で判定する写真を決める（R5 の前半）
    ///
    /// - 対象にする：記録に無い写真（5.8）・未処理の写真（5.15）・今の版で判定済みで、判定し直しの印が付いた写真（10.9 の印）
    /// - 対象にしない：今の版で判定済みで、印の無い写真（5.9）。ほかの版で判定した写真は、印があっても入れない
    ///   （再スキャンだけが扱う・10.6。2026-11-28 の利用者の決定）
    /// - 版は等しいかだけを見る。方式・Vision の版・規則の版のどれか 1 つでも違えば「ほかの版」（版に新旧の順は持たせない）
    /// - 並びは library のまま（新しい順・5.13）。記録にあってもライブラリに無い写真は返さない
    /// - アルバムとの関係（除外・追加済み）と確認の選択は見ない（判定し直しても関係は変わらない・R6・10.10）
    /// - Parameters:
    ///   - library: スキャンの範囲の写真（新しい順。SkyPhotoLibraryReading.scanTargets の結果）
    ///   - records: 端末の記録
    ///   - version: いま組んでいる判定の版
    /// - Returns: 判定する写真（library の並びのまま）
    static func scanTargets(library: [SkyPhotoID], records: SkyRecordIndex, version: SkyClassifierVersion) -> [SkyPhotoID] {
        library.filter { id in
            // 記録に無い＝まだ一度も判定していない
            guard let record = records[id] else {
                return true
            }
            switch record.outcome {
            case .pending:
                // 未処理（iCloud にしか無い・取り出せなかった・許可が変わった・途中で止まった）は、もう一度判定する
                return true
            case let .judged(_, judgedVersion):
                // 今の版で、編集されたと分かった写真だけを判定し直す。ほかの版は印があっても再スキャンまで待つ
                return judgedVersion == version && record.needsRejudge
            }
        }
    }

    /// 再スキャン（判定の版が上がった後に、利用者が始める）とその再開で判定する写真を決める（R5 の後半）
    ///
    /// - 対象にする：ほかの版で判定した写真（10.6）・未処理の写真（6.5）・記録に無い写真・
    ///   今の版で判定済みで、判定し直しの印が付いた写真（再スキャンはこの規則だけで対象を決めるので、
    ///   scanTargets の対象も含める。2026-11-28 の利用者の決定）
    /// - 対象にしない：今の版で判定済みで、印の無い写真だけ（10.2）。止めた後の再開も同じ規則で続きになる
    /// - 版は等しいかだけを見る（scanTargets と同じ）。並びは library のまま。記録にあってもライブラリに無い写真は返さない
    /// - アルバムとの関係（除外・追加済み）と確認の選択は見ない（判定し直しても関係は変えない・10.8）
    /// - Parameters:
    ///   - library: スキャンの範囲の写真（新しい順。SkyPhotoLibraryReading.scanTargets の結果）
    ///   - records: 端末の記録
    ///   - version: いま組んでいる判定の版
    /// - Returns: 判定する写真（library の並びのまま）
    static func rescanTargets(library: [SkyPhotoID], records: SkyRecordIndex, version: SkyClassifierVersion) -> [SkyPhotoID] {
        library.filter { id in
            // 記録に無い・未処理の写真は、再スキャンでも判定する
            guard let record = records[id], case let .judged(_, judgedVersion) = record.outcome else {
                return true
            }
            // 今の版で判定済みで、編集もされていない写真だけを外す
            return judgedVersion != version || record.needsRejudge
        }
    }

    /// スキャンの範囲の写真に、ほかの版で判定したものが 1 枚以上あるかを決める（10.7 の知らせを出すかの元・タスク15.5）
    ///
    /// - 見るのは、library にあって判定済みの写真の版だけ。版は等しいかだけを見る（scanTargets・rescanTargets と同じ）
    /// - rescanTargets が空かどうかでは決めない。記録に無い写真・未処理の写真・判定し直しの印の付いた写真も対象に入るので、
    ///   版が変わっていないのに知らせが出る
    /// - 記録にあってもライブラリに無い写真（消した・非表示にした写真）は数えない。再スキャンでは判定し直せないので、
    ///   数えると、再スキャンの後も知らせが消えない
    /// - 区分とアルバムとの関係（除外・追加済み）は見ない（再スキャンはどれも判定し直す・10.8）
    /// - Parameters:
    ///   - library: スキャンの範囲の写真（並びは見ない）
    ///   - records: 端末の記録
    ///   - version: いま組んでいる判定の版
    /// - Returns: ほかの版で判定した写真が 1 枚以上あれば true
    static func hasOtherVersion(library: [SkyPhotoID], records: SkyRecordIndex, version: SkyClassifierVersion) -> Bool {
        library.contains { id in
            guard let record = records[id], case let .judged(_, judgedVersion) = record.outcome else {
                return false
            }
            return judgedVersion != version
        }
    }

    /// 1 枚の判定の結果を、その写真の記録に合わせる（R6・どの種類のスキャンでも使う）
    ///
    /// - 記録が無い：アルバムと関係なし・未決・印なしの記録を作る
    /// - 判定済みの結果が来た：判定の結果を置き換え、判定し直しの印を下ろし、書き換えた時刻を date にする
    /// - 未処理が来て、前の記録が未処理：理由と書き換えた時刻だけを置き換える
    /// - 未処理が来て、前の記録が判定済み：記録をそのまま返す（前の判定を残す。版と印もそのままなので、
    ///   次の判定でまた試す。2026-11-28 の利用者の決定）
    /// - アルバムとの関係（除外・追加済み）と確認の選択（外した・採った）は、どの場合も変えない
    ///   （10.8・10.10。確認の選択を保つのは 2026-11-28 の利用者の決定）
    /// - 判定したときの編集日時は、判定できたときだけ今回の値にする（nil でも置き換える。前の日時を残すと、
    ///   別の画像の日時と比べてしまうため）。未処理が来たときは変えない（10.9・タスク21.5）
    /// - Parameters:
    ///   - outcome: いま判定した結果（未処理を含む）
    ///   - modificationDate: 判定した画像を頼む前の、写真の編集日時（未処理のときは使わない）
    ///   - id: 判定した写真
    ///   - records: 端末の記録（id の記録を引く）
    ///   - date: 記録を書き換える時刻
    /// - Returns: 書き込む記録
    static func mergeJudgement(
        _ outcome: SkyJudgeOutcome,
        modificationDate: Date?,
        for id: SkyPhotoID,
        in records: SkyRecordIndex,
        at date: Date
    ) -> SkyPhotoRecord {
        guard var record = records[id] else {
            // まだ記録の無い写真（初回スキャン・新しい写真）
            var created = SkyPhotoRecord(
                id: id,
                outcome: outcome,
                membership: .none,
                reviewChoice: .undecided,
                needsRejudge: false,
                updatedAt: date
            )
            // 判定できていない写真には、判定したときの編集日時を付けない
            if case .judged = outcome {
                created.judgedModificationDate = modificationDate
            }
            return created
        }
        switch (record.outcome, outcome) {
        case (.judged, .pending):
            // 判定し直せなかった（取り出せない・途中で止まった）。前の判定を失わないよう、何も変えない
            return record
        case (.pending, .pending):
            // 未処理のまま。理由だけを今のものにする
            record.outcome = outcome
            record.updatedAt = date
            return record
        case (_, .judged):
            // 判定できた。関係と確認の選択は残し、印は下ろす（下ろさないと判定し直しの対象に出続ける）
            record.outcome = outcome
            record.needsRejudge = false
            record.updatedAt = date
            record.judgedModificationDate = modificationDate
            return record
        }
    }

    /// 確認の画面に出す写真を、「空」と「保留」に分ける（R1・7.1）
    ///
    /// - 出す：アルバムとまだ関係の無い（除外でも追加済みでもない）写真のうち、判定が空か保留のもの
    /// - 出さない：除外の写真（7.10・9.8）・追加済みの写真（追加済みの一覧に出る・9.1。2026-11-28 の利用者の決定）・
    ///   非該当（段階 1 では出さない・D4）・未処理（空でも保留でもない・7.1。件数は理由ごとに別に出す・6.4）
    /// - 確認の選択（外した・採った）では絞らない。外した空も一覧に残し、確定の前なら取り消せる（7.4）。
    ///   続きから確かめられるよう、選択は記録のまま返す（7.8）
    /// - 判定の版と判定し直しの印も見ない（再スキャンの前の古い版の判定も、今の候補として出す）
    /// - 記録は書き換えず、渡された並びのまま返す（並びは呼ぶ側が決める）
    /// - Parameter records: 端末の記録（確認の画面に出す並びで渡す）
    /// - Returns: 空の候補と、保留の写真（どちらも records の並びのまま）
    static func reviewList(_ records: [SkyPhotoRecord]) -> (sky: [SkyPhotoRecord], hold: [SkyPhotoRecord]) {
        var sky: [SkyPhotoRecord] = []
        var hold: [SkyPhotoRecord] = []
        for record in records {
            // アルバムと関係のある写真（除外・追加済み）は、確認待ちの候補ではない
            guard record.membership == .none else {
                continue
            }
            // 未処理の写真は、まだ判定が無いので出さない
            guard case let .judged(classification, _) = record.outcome else {
                continue
            }
            switch classification.verdict {
            case .sky:
                sky.append(record)
            case .hold:
                hold.append(record)
            case .nonSky:
                // 非該当は段階 1 では一覧に出さない（記録には残るので後で足せる・D4）
                continue
            }
        }
        return (sky: sky, hold: hold)
    }

    /// 保留として見せた写真を、確定の計画のために保留として読み替える（7.5）
    ///
    /// 確認の画面を開いている間に、差分スキャンが保留を空へ判定し直すことがある。空のまま計画に渡すと、
    /// 画面で「入れる」を押していない写真が加わり、前に外した選択が残る写真は除外になる。どちらも画面の見た目と食い違う
    /// - 読み替えるのは、保留として見せ、今の判定が空の写真だけ。並びは渡されたまま
    /// - 返す記録は計画と計測の数にだけ使う（判定を書き換えているので、保存に使わない）
    /// - Parameters:
    ///   - records: 選択を重ねた後の記録
    ///   - shownAsHold: 確認の画面で保留の区画に出していた写真
    /// - Returns: 読み替えた記録
    static func readingAsHold(_ records: [SkyPhotoRecord], shownAsHold: Set<SkyPhotoID>) -> [SkyPhotoRecord] {
        records.map { record in
            guard shownAsHold.contains(record.id),
                  case let .judged(classification, version) = record.outcome,
                  classification.verdict == .sky
            else {
                return record
            }
            var hold = record
            hold.outcome = .judged(SkyClassification(verdict: .hold, isHighConfidence: false), version)
            return hold
        }
    }

    /// 追加を確定したときに、専用アルバムに加える写真と、除外として残す写真を決める（R7 の前半）
    ///
    /// - 見るのは、アルバムとまだ関係の無い写真だけ。除外の写真は入れ直さず（7.10・9.8）、
    ///   追加済みの写真はもう入っているので加えない（どちらも reviewList に出ない写真）
    /// - 空：外していなければ加える（未決も採ったも。7.5）。外していれば除外の側に入れる（7.9）
    /// - 保留：採ったときだけ加える（7.5）。採っていない保留は、外した選択が残っていても除外にしない（保留のまま残す・7 の補足）
    /// - 非該当と未処理：選択によらず、加えも除外もしない（6.7・7.6）
    /// - 判定の版と判定し直しの印では絞らない（reviewList が見せた写真を、黙って加えない形にしないため）
    /// - 加える写真は、渡された並びのまま（空と保留を分けない。並びは呼ぶ側が決める）
    /// - Parameter records: 端末の記録（確認の画面に出した並びで渡す）
    /// - Returns: 加える写真と、除外として残す写真
    static func applyPlan(_ records: [SkyPhotoRecord]) -> SkyApplyPlan {
        var toAdd: [SkyPhotoID] = []
        var toExclude: Set<SkyPhotoID> = []
        for record in records {
            // 除外と追加済みの写真は、確認の候補ではない（reviewList と同じ絞り方）
            guard record.membership == .none else {
                continue
            }
            // 未処理の写真は、まだ判定が無いので加えない（6.7）
            guard case let .judged(classification, _) = record.outcome else {
                continue
            }
            switch classification.verdict {
            case .sky:
                // 空は、利用者が外したときだけ加えず、除外として残す
                if record.reviewChoice == .dropped {
                    toExclude.insert(record.id)
                } else {
                    toAdd.append(record.id)
                }
            case .hold:
                // 保留は、利用者が採ったときだけ加える。外した保留も除外にはしない
                if record.reviewChoice == .adopted {
                    toAdd.append(record.id)
                }
            case .nonSky:
                // 非該当は加えない（7.6）。選択が残っていても除外にしない（一覧に出していない写真のため）
                continue
            }
        }
        return SkyApplyPlan(toAdd: toAdd, toExclude: toExclude)
    }

    /// 追加の結果を、記録へ写す（R7 の後半）
    ///
    /// - 加える写真のうち、アルバムに入ったと分かった写真（delivered）だけを、追加済みにする（8.17）。
    ///   届かなかった写真（失敗した・断られた）は書かない。関係なしで選択も残るので、もう一度確定すればやり直せる（8.18・8.19）
    /// - 除外の写真は、届いた写真によらず除外にする（7.9 は「確定したとき」。1 枚も加わらなかった回でも残す。
    ///   2026-11-28 の利用者の決定）。除外は計画からだけ写し、記録から外した写真を拾い直さない
    /// - 書き換えるのは関係と時刻だけ。確認の選択（外した・採った）・判定・版・判定し直しの印は残す
    ///   （選択を残すのは 2026-11-28 の利用者の決定）
    /// - 加えた写真を手の追加済みにするか、自動の追加済みにするかは、呼ぶ側が渡す（確認の画面からは手・自動追加からは自動・11.3・タスク 21.3）
    /// - 計画に無い写真が delivered に来ても書かない。記録の引けない写真は飛ばす（判定が無く、記録を組めない）
    /// - 返す並びは約束にしない（保存の口は並びを見ない）
    /// - Parameters:
    ///   - plan: applyPlan で決めた計画
    ///   - delivered: アルバムに入っていると分かった写真（今回加えた写真と、もう入っていた写真を合わせて渡す。
    ///     もう入っていた写真を渡さないと、確認の一覧に出続ける。2026-11-28 の利用者の決定）
    ///   - automatically: 自動追加で加えたなら true（確認の画面で確定したなら false）
    ///   - records: 端末の記録（計画の写真の記録を引く）
    ///   - date: 記録を書き換える時刻
    /// - Returns: 書き込む記録（書き換えた記録だけ）
    static func applyResult(
        _ plan: SkyApplyPlan,
        delivered: Set<SkyPhotoID>,
        automatically: Bool,
        records: SkyRecordIndex,
        at date: Date
    ) -> [SkyPhotoRecord] {
        var written: [SkyPhotoRecord] = []
        // 加える写真：アルバムに入ったと分かった写真だけを追加済みにする（届かなかった写真は追加済みにしない）
        for id in plan.toAdd where delivered.contains(id) {
            guard var record = records[id] else {
                continue
            }
            record.membership = .added(automatically: automatically)
            record.updatedAt = date
            written.append(record)
        }
        // 除外の写真：利用者が外した空の候補を、除外として残す（入れ直さない・7.10）
        for id in plan.toExclude {
            guard var record = records[id] else {
                continue
            }
            record.membership = .excluded
            record.updatedAt = date
            written.append(record)
        }
        return written
    }

    /// 追加済みの記録と、専用アルバムの今の中身を比べる（R2〜R4・9.6）
    ///
    /// - アルバムを読めない（全写真の許可が無い）・見つからない（許可はあるが、アルバムが無い）ときは、比べずに何も返さない。
    ///   除外を増やさず、追加済みを除外に変えず、記録から取り除く写真も返さない（4.13・9.13・9.14・R2。
    ///   アルバムごと消えたときや読めないときに、追加済みを全部除外にしないため）
    /// - 読めないときの existing は見ない（許可が足りないと、今もある写真を読む口は投げる。
    ///   呼ぶ側が空の集まりを渡しても、「全部消えた」と読んで記録を取り除かないため）
    /// - アルバムを読めたときは、追加済みの写真だけを 1 枚ずつ振り分ける（R3・R4・タスク 10.8）
    ///   - ライブラリに残っていて、アルバムに無い：写真アプリで外したとみなし、新しく除外にする（9.7）
    ///   - ライブラリに無く、アルバムにも無い：消えた写真にする。除外にはしない（記録から取り除く側・9.9）
    ///   - アルバムにある：何もしない。今もある写真の読み取りに出なくても、消えた写真にしない（アルバムに入っている写真は
    ///     ライブラリにある。2 つの読み取りの間に消された・呼ぶ側が渡し忘れたときに記録を取り除かないため。
    ///     本当に消えていれば、次に比べたときにアルバムからも消えている。2026-11-29 の利用者の決定）
    /// - 非表示にした写真は、初期設定の端末では今もある写真にもアルバムの中身にも出ないので、消えた写真になる
    ///   （OS が返さない＝SkyScanFetchRules.existenceFetchOptions の説明。規則では非表示と削除を見分けられない。
    ///   除外を残すかは要件の未決 22 で決める）
    /// - 追加済みでない写真は見ない。利用者が写真アプリで自分で入れた写真も、今もある写真にだけ出る写真も、
    ///   除外にも消えた写真にもしない（9.10）
    /// - 中身が空のアルバムも、読めたなら比べる（追加済みのうちライブラリに残る写真は、全部除外になる。見つからないとは別）
    /// - アルバムの名前は見ない（名前が変わっても比べ方を変えない）。記録のアルバム ID と同じアルバムかを確かめるのは、
    ///   呼ぶ側（読んだアルバムを渡す所。タスク 14.4）
    /// - 取れない除外の写真（9.15）は、追加済みしか受け取らないので扱わない（呼ぶ側が、記録に残して件数にだけ出さない。タスク 18.2）
    /// - Parameters:
    ///   - added: 追加済みの写真（手で加えたか自動かは問わない）
    ///   - album: 専用アルバムを読んだ様子
    ///   - existing: 今もライブラリにある写真（SkyPhotoLibraryReading.existingIDs の結果。追加済みを全部入れて読んだものを渡す。
    ///     入れ忘れてアルバムにも無い追加済みは、消えた写真になる）
    /// - Returns: 新しく除外にする写真と、ライブラリから消えた写真
    static func reconcile(
        added: Set<SkyPhotoID>,
        album: SkyAlbumObservation,
        existing: Set<SkyPhotoID>
    ) -> SkyReconcileResult {
        switch album {
        case .unreadable, .missing:
            // 中身を確かめられないので比べない（記録の除外と追加済みをそのまま保つ）
            return SkyReconcileResult(newlyExcluded: [], vanished: [])
        case let .present(snapshot):
            // アルバムにある写真は、ライブラリにある写真として扱う（除外にも消えた写真にもしない）
            let notInAlbum = added.subtracting(snapshot.memberIDs)
            // ライブラリに残っていてアルバムに無い追加済み＝写真アプリで外した（9.7）
            let newlyExcluded = notInAlbum.intersection(existing)
            // ライブラリにもアルバムにも無い追加済み＝消えた（除外にしない・9.9）
            let vanished = notInAlbum.subtracting(existing)
            return SkyReconcileResult(newlyExcluded: newlyExcluded, vanished: vanished)
        }
    }

    /// 差分の前に、今の編集日時を読む写真を決める（R8・10.9・タスク21.5）
    ///
    /// - 日時で判定し直すかが変わる写真だけを返す：窓の外で更新され（updated）、library にあり、今の版で判定済みで、
    ///   判定し直しの印の無い写真。ほかの写真は、日時によらず判定する（記録なし・未処理・印あり）か、判定しない
    /// - 判定したときの日時が無い記録も入れる（読んでも判定し直す側だが、決め方を diffPlan の 1 か所に置くため）
    /// - Returns: 日時を読む写真。空なら読まなくてよい
    static func modificationDateTargets(
        _ changes: SkyLibraryChanges,
        library: [SkyPhotoID],
        records: SkyRecordIndex,
        version: SkyClassifierVersion
    ) -> Set<SkyPhotoID> {
        changes.updated.intersection(library).filter { id in
            guard let record = records[id], case let .judged(_, recordVersion) = record.outcome else {
                return false
            }
            return recordVersion == version && !record.needsRejudge
        }
    }

    /// 判定した後に編集されたか、比べられないか（R8・10.9・タスク21.5）
    ///
    /// 比べられない（判定したときか今の日時が無い）写真は、編集を見落とさないよう、編集された側に倒す
    private static func mayBeEdited(_ record: SkyPhotoRecord, current: Date?) -> Bool {
        guard let judged = record.judgedModificationDate, let current else {
            return true
        }
        return judged != current
    }

    /// 変更履歴の差分から、差分スキャンですることを決める（R8・タスク 19.2・10.2・10.6・10.9・10.11・10.12）
    ///
    /// - 判定する（toJudge）：library にある写真のうち、記録に無い写真（足された写真もここで入る。inserted は読まない）・
    ///   未処理の写真・今の版で判定済みで、判定し直しの印がある写真か、書き込みの窓の外で更新された写真（updated・10.9）。
    ///   窓の外で更新された写真は、編集日時が判定したときと違うか、比べられないときだけ（タスク21.5。1 枚の出し入れで、
    ///   アルバムのほかの写真にも更新が出るため）。日時が同じなら、判定も印も付けない
    /// - 窓の中の更新（updatedInsideSelfWrites）は、判定し直す理由に数えない（10.11・R8）。ただし、ほかの理由
    ///   （記録なし・未処理・印あり）があれば判定する（「数えない」は「外す」ではない）
    /// - 判定しない：今の版で判定済みで、印も窓の外の更新も無い写真（10.2）。ほかの版で判定した写真は、更新されても
    ///   印があっても判定せず、印も立てない（再スキャンまで待つ・10.6。2026-12-24 の利用者の決定）。library に無い写真
    ///   （範囲の外の写真・動画・スクリーンショット・今は無い写真）は、足されても更新されても判定しない
    /// - 印を立てる（toMark）：判定する写真のうち、今の版で判定済みで、印が無く、窓の外で更新された写真だけ。
    ///   変えるのは判定し直しの印と、書き換えた時刻（date）だけ（アルバムとの関係・確認の選択・判定は変えない・10.10）
    /// - 取り除く（toRemove）：除外でない写真は、履歴で消えた（deleted）写真のうち、記録があり、今 library にも
    ///   existing にも無い写真（10.12・9.9）。消して戻した写真は、範囲の外にだけ戻っていても取り除かない（タスク 20.1）
    /// - 除外の写真は、消えてもすぐには取り除かず、記録を残す（9.15・9.16・R12。2026-12-25 の利用者の決定）
    ///   - 取れる（library か existing にある）か、足されたと出た（inserted）：残す。消えたと分かった時刻があれば外す（toMark）。
    ///     足された・消えたの両方に出て今は取れない写真も、どちらが後か分からないので、残し続ける側に入れる（同じ決定）
    ///   - 取れず、時刻から 30 日以上たった：取り除く（toRemove。その回の deleted に出ていなくても）
    ///   - 取れず、時刻が無く、消えたと出た（deleted）：時刻（date）を付ける（toMark）。もう時刻があれば、前の時刻のまま
    ///   - 取れないだけ（非表示など。履歴に消えたと出ない）：何も変えない（期限なし）
    /// - 時刻を付け外しした記録は、書き換えた時刻（updatedAt）も date にする。アルバムとの関係・選択・判定は変えない
    /// - 比べる（shouldReconcile）：アルバムの変更（changedAlbums）が 1 つでもあれば true
    /// - Parameters:
    ///   - changes: 保存した印から後の差分（SkyPhotoChangeHistoryReading.changes の結果）
    ///   - library: 今スキャンの範囲にある写真（新しい順。範囲と今あるかを、この並びで見る。2026-12-24 の利用者の決定）
    ///   - existing: 記録の写真のうち、今もライブラリにある写真（SkyPhotoLibraryReading.existingIDs(among:) に
    ///     記録の写真を全部入れて読んだもの。範囲は掛けない）。読めなかったときは、空の集合を渡さず、この規則を呼ばない
    ///     （範囲の外にまた取れた除外を「取れない」と読み、30 日で取り除いてしまうため。守るのは呼ぶ側・タスク 20.1）
    ///   - modificationDates: 写真の今の編集日時（modificationDateTargets の写真を、変更履歴より後に読んだもの）。
    ///     無い写真は「比べられない」。読めなかったときは、空を渡さず、この規則を呼ばない
    ///   - records: 端末の記録
    ///   - version: いま組んでいる判定の版
    ///   - date: 書き換えた記録に書く時刻（30 日たったかも、この時刻で見る）
    /// - Returns: 判定する写真・書き換えた記録・取り除く写真・アルバムの中身を比べるか
    static func diffPlan(
        _ changes: SkyLibraryChanges,
        library: [SkyPhotoID],
        existing: Set<SkyPhotoID>,
        modificationDates: [SkyPhotoID: Date],
        records: SkyRecordIndex,
        version: SkyClassifierVersion,
        at date: Date
    ) -> SkyDiffPlan {
        // 判定し直す理由になるのは、窓の外の更新（updated）だけ。窓の中の更新（updatedInsideSelfWrites）は数えず（10.11）、
        // 足された写真（inserted）も読まない（足された写真は、記録が無いので下の「記録なし」で入る）
        let reasons = changes.updated
        var toJudge: [SkyPhotoID] = []
        var toMark: [SkyPhotoRecord] = []
        // library の並びのまま見る。範囲の外の写真・今は無い写真は、ここに出ないので判定しない。重なりは外さない（scanTargets と同じ）
        for id in library {
            // 記録の無い写真（足された写真もここ）は判定する
            guard let record = records[id] else {
                toJudge.append(id)
                continue
            }
            // 範囲にある除外は取れるので、消えたと分かった時刻があれば外す（R12）。判定するかとは関係なく外す
            // （判定しないほかの版の写真も外すので、下の switch より先に決める）。書き換えが無ければ nil
            var rewritten = clearingDeletionNotice(record, at: date)
            switch record.outcome {
            case .pending:
                // 未処理の写真は、変更が無くても判定する（4 つの理由のどれでも）
                toJudge.append(id)
            case let .judged(_, recordVersion) where recordVersion == version:
                // 版は等しいかだけで比べる（方式・Vision の版・規則の版のどれか 1 つでも違えばほかの版・R5）。
                // 下のどちらでもない写真（印も窓の外の更新も無い）は判定しない（10.2）
                if record.needsRejudge {
                    // 前に判定し直せなかった写真は、変更が無くても判定する。印は立っているので立て直さない
                    toJudge.append(id)
                } else if reasons.contains(id), mayBeEdited(record, current: modificationDates[id]) {
                    // 窓の外で更新され、編集日時が違うか比べられない写真は、判定し直しの印を立ててから判定する（10.9）。
                    // 日時が同じ写真（アルバムの出し入れで更新が出ただけの写真）は、ここに入らない（タスク21.5）。
                    // 変えるのは印と時刻だけで、アルバムとの関係・確認の選択・判定は変えない（10.10）。
                    // 上で時刻を外した写真なら、その写しに印を重ねる（同じ写真の書き換えを 1 件にするため）
                    var marked = rewritten ?? record
                    marked.needsRejudge = true
                    marked.updatedAt = date
                    rewritten = marked
                    toJudge.append(id)
                }
            case .judged:
                // ほかの版で判定した写真は、更新されても印があっても判定せず、印も立てない（再スキャンまで待つ・10.6）
                break
            }
            if let rewritten {
                toMark.append(rewritten)
            }
        }
        // 除外でない写真：消えた写真のうち、記録があり、今 library にも existing にも無い写真を取り除く（10.12・9.9）。
        // 消して戻した写真は、範囲の中（library）でも外（existing）でも残す（全件の突き合わせと同じ決め方・タスク 20.1）。
        // 記録の無い写真は、取り除く物が無いので入れない
        let inLibrary = Set(library)
        var toRemove = changes.deleted.filter { id in
            guard let record = records[id] else { return false }
            return record.membership != .excluded && !inLibrary.contains(id) && !existing.contains(id)
        }
        // 範囲の外の除外：残す・時刻を付け外しする・30 日たったら取り除く（R12）。並びを決めるため、識別子の順に見る
        for record in excludedOutside(inLibrary, records: records) {
            if existing.contains(record.id) || changes.inserted.contains(record.id) {
                // 取れるか、足されたと出た写真は残す。30 日を過ぎていても、期限より先にここで残す
                if let cleared = clearingDeletionNotice(record, at: date) {
                    toMark.append(cleared)
                }
            } else if let noticedAt = record.deletionNoticedAt {
                // もう時刻のある写真は、また消えたと出ても時刻を付け直さない（付け直すと、期限が延び続けるため）
                if date.timeIntervalSince(noticedAt) >= excludedRecordRetention {
                    toRemove.insert(record.id)
                }
            } else if changes.deleted.contains(record.id) {
                var noticed = record
                noticed.deletionNoticedAt = date
                noticed.updatedAt = date
                toMark.append(noticed)
            }
            // 取れないだけで、消えたと出ていない写真（非表示など）は、何も変えずに残す
        }
        return SkyDiffPlan(
            toJudge: toJudge,
            toMark: toMark,
            toRemove: toRemove,
            // アルバムの変更が 1 つでも履歴に出たら、専用アルバムの中身を比べる
            shouldReconcile: !changes.changedAlbums.isEmpty
        )
    }

    /// 除外の写真が消えたと分かってから、記録を残しておく長さ（30 日・秒・9.16・R12）
    private static let excludedRecordRetention: TimeInterval = 30 * 24 * 60 * 60

    /// 範囲の外の、除外の記録（識別子の順。書き換えた記録の並びを、毎回同じにするため）
    private static func excludedOutside(_ inLibrary: Set<SkyPhotoID>, records: SkyRecordIndex) -> [SkyPhotoRecord] {
        records.values
            .filter { $0.membership == .excluded && !inLibrary.contains($0.id) }
            .sorted { $0.id.rawValue < $1.id.rawValue }
    }

    /// 取れるようになった除外の、消えたと分かった時刻を外した記録（R12）
    ///
    /// - 変えるのは、その時刻と、書き換えた時刻（date）だけ。除外のまま残す
    /// - Returns: 書き換えた記録。除外でないか、時刻が無ければ nil（書き換える物が無い）
    private static func clearingDeletionNotice(_ record: SkyPhotoRecord, at date: Date) -> SkyPhotoRecord? {
        guard record.membership == .excluded, record.deletionNoticedAt != nil else {
            return nil
        }
        var cleared = record
        cleared.deletionNoticedAt = nil
        cleared.updatedAt = date
        return cleared
    }

    /// 変更履歴が使えないとき（印の期限切れ・詳細なし・印を戻せないなど）に、全件の突き合わせですることを決める
    /// （タスク 19.3・6.5・10.12。形は 2026-12-24 に利用者が承認した）
    ///
    /// - 判定する（toJudge）：scanTargets と同じ。library にある、記録に無い写真（足された写真もここで入る）・
    ///   未処理の写真（6.5）・今の版で判定済みで判定し直しの印がある写真。並びは library のまま、重なりは外さない
    /// - 判定しない：今の版で判定済みで、印の無い写真（履歴が無いので、期限切れの間に編集された写真は分からない＝既知の制約）。
    ///   ほかの版で判定した写真は、印があっても再スキャンまで待つ（10.6）
    /// - 書き換える（toMark）：判定し直しの印は立てない（履歴が無いので、どの写真が編集されたかが分からない）。
    ///   入るのは、また取れた除外（library か existing にある）の、消えたと分かった時刻を外した記録だけ（R12。
    ///   範囲の写真が先〔library の並び〕、範囲の外の写真は後ろに識別子の順）
    /// - 取り除く（toRemove）：記録のある除外でない写真のうち、existing にも library にも無い写真（10.12・9.9）。
    ///   判定・版・印は問わず、消えた写真を除外にはしない。library はスキャンの範囲の中だけなので、
    ///   範囲の外にあるだけの写真（スクリーンショット・バーストの代表でない写真など）は existing で残す。
    ///   library にある写真は、existing に無くても取り除かない
    /// - 除外の写真は取り除かない（9.15・R12。2026-12-25 の利用者の決定）。履歴が無いので、消えたのか、非表示などで
    ///   取れないだけなのかを見分けられない。だから時刻も付けず、もう時刻のある写真が 30 日を過ぎていても、
    ///   ここでは取り除かない（取り除くのは diffPlan）
    /// - 比べる（shouldReconcile）：いつも true（履歴が無いので、アルバムの変更があったかも分からない・9.6）
    /// - existing にあって記録の無い写真は見ない
    /// - library と existing が両方空なら、除外のほかの記録を全部取り除く。読めなかったときに空の集合を渡さないのは呼ぶ側
    ///   （タスク 20.1。開いたときの比べ方と同じく、読めなければ比べず、書かない）
    /// - Parameters:
    ///   - library: 今スキャンの範囲にある写真（新しい順。SkyPhotoLibraryReading.scanTargets の結果）
    ///   - existing: 記録の写真のうち、今もライブラリにある写真（SkyPhotoLibraryReading.existingIDs(among:) に
    ///     記録の写真を全部入れて読んだもの。範囲は掛けない）
    ///   - records: 端末の記録
    ///   - version: いま組んでいる判定の版
    ///   - date: 書き換えた記録に書く時刻
    /// - Returns: 判定する写真・時刻を外した除外の記録・取り除く写真・アルバムの中身を比べるか（いつも true）
    static func fullResyncPlan(
        library: [SkyPhotoID],
        existing: Set<SkyPhotoID>,
        records: SkyRecordIndex,
        version: SkyClassifierVersion,
        at date: Date
    ) -> SkyDiffPlan {
        // 判定する写真は scanTargets と同じ決め方（記録なし・未処理・今の版で印あり。並びは library のまま・重なりは外さない）。
        // 履歴が無いので、今の版で印の無い判定済みは判定しない（期限切れの間の編集は分からない＝既知の制約）
        let toJudge = scanTargets(library: library, records: records, version: version)
        // 取り除くのは、記録のある除外でない写真のうち、今ある写真（existing）にも範囲（library）にも無い写真（10.12・9.9）。
        // 範囲の外にあるだけの写真は existing で残し、範囲にある写真は existing に無くても残す。
        // existing にあって記録の無い写真は、記録の鍵から始めるので、ここには出てこない。
        // 除外は、消えたのか取れないだけなのかを見分けられないので、いつも残す（9.15・R12）
        let toRemove = Set(records.keys).subtracting(existing).subtracting(library)
            .filter { records[$0]?.membership != .excluded }
        // また取れた除外だけ、消えたと分かった時刻を外す（範囲の写真はライブラリの並び、範囲の外の写真は後ろに識別子の順）。
        // 履歴が無いので、どの写真が編集されたかは分からない＝判定し直しの印を立てる写真は無い
        let returnedInside = library.compactMap { records[$0] }
        let returnedOutside = excludedOutside(Set(library), records: records).filter { existing.contains($0.id) }
        return SkyDiffPlan(
            toJudge: toJudge,
            toMark: (returnedInside + returnedOutside).compactMap { clearingDeletionNotice($0, at: date) },
            toRemove: toRemove,
            // 履歴が無いので、アルバムの変更があったかも分からない＝いつも比べる（9.6）
            shouldReconcile: true
        )
    }

    /// 差分スキャンで判定した写真のうち、自動で専用アルバムに加える写真を決める（R9・タスク 21.1・21.2）
    ///
    /// - 何も返さない（21.2・R9 の後半）：差分スキャン（diff）でないとき（初回・新しい写真の判定・再スキャンの結果は、
    ///   必ず利用者が確かめる・11.6）。本機能か自動追加のトグルが OFF のとき（3.6・11.10。本機能の OFF は R9 に無いが、
    ///   安全側に倒した・2026-12-23 に Claude が決めた）。設定の値がトグルを出さない形のとき（offersAutoAdd・11.2・11.11・11.12）。
    ///   アルバムを読めない・見つからないとき（自動追加のためにアルバムを作らない・11.7）
    /// - 返す（21.1・R9 の前半）：アルバムと関係なし（除外・追加済みでない・9.8・11.5）で、判定が高信頼度の空（11.3。
    ///   保留・高信頼度に届かない空・非該当・未処理は返さない・11.4）の写真だけ。さらに、次の 2 つは返さない
    ///   （どちらも 2026-12-23 の利用者の決定）。確認の画面で外した（dropped）まま確定していない写真。
    ///   今回の判定でない記録（判定し直しの印が残る・builtVersion と違う版で判定した）
    /// - アルバムの今の中身（写真の一覧）は見ない。もう入っている写真は、加える所の規則（SkyAlbumWriteRules・8.23）が外す。
    ///   中身が空のアルバムでも、読めたなら返す
    /// - 並びは judged のまま。同じ写真が重なったら、最初の 1 つだけを残す
    /// - 除外の写真がライブラリから消えて戻ったときに記録が残るか（D16）と、非表示にした写真の除外（未決事項の 22）は、
    ///   どの記録を judged に渡すかで決まり（差分の規則・タスク 19・20）、この規則の中身は変わらない
    /// - Parameters:
    ///   - judged: 差分スキャンで判定した写真の記録（判定を記録に合わせた後のもの）
    ///   - kind: スキャンの種類
    ///   - settings: 本機能と自動追加の ON・OFF
    ///   - configuration: 本機能の設定の値（高信頼度の線・追加のたびに OS の確認が出るか）
    ///   - builtVersion: この端末で組んだ判定の版。組めなかったときは nil（2026-12-23 に利用者が足すと決めた引数）
    ///   - album: 専用アルバムを読んだ様子
    /// - Returns: 自動で加える写真（judged の並びのまま・重なりなし）
    static func autoAddPlan(
        _ judged: [SkyPhotoRecord],
        kind: SkyScanKind,
        settings: SkyAlbumSettings,
        configuration: SkyAlbumConfiguration,
        builtVersion: SkyClassifierVersion?,
        album: SkyAlbumObservation
    ) -> [SkyPhotoID] {
        // 止める条件（21.2）。どれか 1 つでも当たれば、記録を 1 枚も見ずに空を返す
        //   - 差分スキャンでない（初回・新しい写真の判定・再スキャンは、必ず利用者が確かめる・11.6）
        //   - 本機能か自動追加のトグルが OFF（3.6・11.10）
        //   - 設定の値がトグルを出さない形（線が無い・OS の確認が出るか分からない・空の面積の端末・組めなかった）
        //   - アルバムを読めない・見つからない（自動追加のためにアルバムを作らない・11.7）
        //   - 組んだ版が無い（offersAutoAdd でも止まるが、下で版を比べるために取り出す）
        guard kind == .diff,
              settings.isEnabled,
              settings.isAutoAddEnabled,
              configuration.offersAutoAdd(builtVersion: builtVersion),
              case .present = album,
              let builtVersion
        else { return [] }

        // 選ぶ（21.1）。渡された並びのまま、同じ写真は最初の 1 つだけを残す
        var seen = Set<SkyPhotoID>()
        return judged.filter { record in
            // アルバムと関係なし（除外・追加済みでない）で、確認の画面で外したままでなく、判定し直しの印が無い
            guard record.membership == .none,
                  record.reviewChoice != .dropped,
                  !record.needsRejudge,
                  // 判定した記録だけ（未処理は返さない）。この端末で組んだ版と同じ版で判定した、高信頼度の空
                  case let .judged(classification, version) = record.outcome,
                  classification.verdict == .sky,
                  classification.isHighConfidence,
                  version == builtVersion
            else { return false }
            // insert は、初めて入れたときだけ inserted が真になる（2 回目からは外れる）
            return seen.insert(record.id).inserted
        }.map(\.id)
    }

    /// 除外を取り消し、その写真を確認待ちの候補に戻す（R10・9.12）
    ///
    /// - 除外の記録：アルバムと関係なしにし、確認の選択を未決に戻し（選び直してもらう。2026-11-28 の利用者の決定）、
    ///   書き換えた時刻を date にする。判定が非該当なら保留にする（returnedOutcome。非該当のままだと確認の一覧に出ず、
    ///   候補に戻らない・9.12。2026-12-08 の 15.5 の問2 で利用者が決めた）。ほかの判定の結果・版・判定し直しの印は変えない。
    ///   消えたと分かった時刻は外す（除外だけの物・R12）
    /// - 未処理の除外は、未処理のまま関係なしに戻る（確認の一覧には、次に判定できてから出る）
    /// - 除外でない記録（関係なし・追加済み）：何も変えずにそのまま返す（時刻も判定も変えない）
    /// - Parameters:
    ///   - record: 取り消す写真の記録
    ///   - date: 記録を書き換える時刻
    /// - Returns: 書き込む記録
    static func restore(_ record: SkyPhotoRecord, at date: Date) -> SkyPhotoRecord {
        // 取り消せるのは除外だけ。追加済みを「関係なし」に戻すと、アルバムに入っている写真の記録を失う
        guard record.membership == .excluded else {
            return record
        }
        var restored = record
        restored.membership = .none
        // 選択を残すと、外した空は次の確定でまた除外になる（取り消しが黙って戻る）ので、未決にする
        restored.reviewChoice = .undecided
        restored.outcome = returnedOutcome(record.outcome)
        // 消えたと分かった時刻は除外だけの物なので、除外でなくなったら外す（R12）
        restored.deletionNoticedAt = nil
        restored.updatedAt = date
        return restored
    }

    /// 専用アルバムを作り直した後に、前の追加済みでライブラリに残る写真を、確認待ちの候補に戻す（R11・8.22）
    ///
    /// - 戻す：追加済み（手で加えたか自動かは問わない）のうち、existing にある写真。アルバムと関係なしにし、
    ///   確認の選択を未決に戻し（候補の確認で選び直してもらう・8.22 の補足。除外の取り消しと同じ。2026-11-30 の利用者の決定）、
    ///   書き換えた時刻を date にする。判定が非該当なら保留にする（returnedOutcome。除外の取り消しと同じ扱い。
    ///   2026-12-08 の 15.5 の問2 で利用者が決めた）。ほかの判定の結果・版・判定し直しの印は変えない
    /// - 判定によらず戻す：非該当に判定し直された追加済みも、未処理の追加済みも戻す。追加済みのまま残すと、新しいアルバム（中身は空）と
    ///   比べたときに「写真アプリで外した」とみなされて除外になるため（9.7）。未処理は、戻しても確認の一覧には出ない（R1）
    /// - 書かない：除外の写真（除外のまま残す・8.22 の補足）・アルバムと関係なしの写真・existing に無い追加済み
    ///   （記録は追加済みのまま残り、新しいアルバムと比べたときに、ライブラリから消えた写真として取り除かれる・R4・9.9）
    /// - 作り直したアルバムには入れない。戻した写真は、利用者が確認の画面で確定したときだけ入る（8.11）
    /// - 返すのは書き換えた記録だけで、並びは約束にしない（保存の口は並びを見ない）
    /// - Parameters:
    ///   - records: 端末の記録
    ///   - existing: 今もライブラリにある写真（SkyPhotoLibraryReading.existingIDs の結果。追加済みを全部入れて読んだものを渡す。
    ///     入れ忘れた追加済みは追加済みのまま残り、次に新しいアルバムと比べたときに除外になる。タスク 12.3）
    ///   - date: 記録を書き換える時刻
    /// - Returns: 書き込む記録（書き換えた記録だけ）
    static func afterRecreate(_ records: [SkyPhotoRecord], existing: Set<SkyPhotoID>, at date: Date) -> [SkyPhotoRecord] {
        records.compactMap { record in
            // 戻すのは、前の追加済みでライブラリに残る写真だけ（除外・関係なし・消えた写真は書かない）
            guard case .added = record.membership, existing.contains(record.id) else {
                return nil
            }
            var returned = record
            returned.membership = .none
            // 前の選択を残すと、採った保留が確定 1 回でそのまま入り直るので、未決にして選び直してもらう
            returned.reviewChoice = .undecided
            returned.outcome = returnedOutcome(record.outcome)
            returned.updatedAt = date
            return returned
        }
    }

    /// 確認待ちに戻す写真（除外の取り消し・作り直し）の判定を決める（タスク15.5・2026-12-08 の問2 で利用者が決めた）
    ///
    /// - 判定済みの非該当だけを、保留にする。非該当のままだと確認の一覧に出ない（R1）。アプリは空と見ていないので、空にはせず、
    ///   利用者が採ったときだけ入る保留にする（高信頼度は付けない）
    /// - 版は変えない（次の再スキャンで判定し直すかの決め方を変えないため）。空・保留・未処理はそのまま
    /// - Parameter outcome: 戻す写真の、今の記録の判定
    /// - Returns: 戻した記録に書く判定
    private static func returnedOutcome(_ outcome: SkyJudgeOutcome) -> SkyJudgeOutcome {
        guard case let .judged(classification, version) = outcome, classification.verdict == .nonSky else {
            return outcome
        }
        return .judged(SkyClassification(verdict: .hold, isHighConfidence: false), version)
    }
}
