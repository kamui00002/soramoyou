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
//    確認の一覧・除外の取り消し（タスク 10.4・R1・R10）と、追加する写真の決め方（タスク 10.5・R7 の前半）。
//    追加の結果を記録へ写す規則などは、タスク 10.6 から足す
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

    /// 1 枚の判定の結果を、その写真の記録に合わせる（R6・どの種類のスキャンでも使う）
    ///
    /// - 記録が無い：アルバムと関係なし・未決・印なしの記録を作る
    /// - 判定済みの結果が来た：判定の結果を置き換え、判定し直しの印を下ろし、書き換えた時刻を date にする
    /// - 未処理が来て、前の記録が未処理：理由と書き換えた時刻だけを置き換える
    /// - 未処理が来て、前の記録が判定済み：記録をそのまま返す（前の判定を残す。版と印もそのままなので、
    ///   次の判定でまた試す。2026-11-28 の利用者の決定）
    /// - アルバムとの関係（除外・追加済み）と確認の選択（外した・採った）は、どの場合も変えない
    ///   （10.8・10.10。確認の選択を保つのは 2026-11-28 の利用者の決定）
    /// - Parameters:
    ///   - outcome: いま判定した結果（未処理を含む）
    ///   - id: 判定した写真
    ///   - records: 端末の記録（id の記録を引く）
    ///   - date: 記録を書き換える時刻
    /// - Returns: 書き込む記録
    static func mergeJudgement(
        _ outcome: SkyJudgeOutcome,
        for id: SkyPhotoID,
        in records: SkyRecordIndex,
        at date: Date
    ) -> SkyPhotoRecord {
        guard var record = records[id] else {
            // まだ記録の無い写真（初回スキャン・新しい写真）
            return SkyPhotoRecord(
                id: id,
                outcome: outcome,
                membership: .none,
                reviewChoice: .undecided,
                needsRejudge: false,
                updatedAt: date
            )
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

    /// 除外を取り消し、その写真を確認待ちの候補に戻す（R10・9.12）
    ///
    /// - 除外の記録：アルバムと関係なしにし、確認の選択を未決に戻し（選び直してもらう。2026-11-28 の利用者の決定）、
    ///   書き換えた時刻を date にする。判定の結果・版・判定し直しの印は変えない
    /// - 除外でない記録（関係なし・追加済み）：何も変えずにそのまま返す（時刻も変えない）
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
        restored.updatedAt = date
        return restored
    }
}
