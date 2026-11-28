//
//  SkyAlbumRules.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの規則（Kiro sky-photo-auto-album タスク 10.2 から・設計の「規則」の節）
//
//  - 規則は、記録とライブラリの「見えたもの」から「すること」を返すだけの純粋な関数にする（PhotoKit・記録・時計を呼ばない）
//  - 表のテストは SoramoyouTests/SkyAlbumRulesTests.swift、規則を 1 か所ずつ破った作りの陽性対照は
//    SoramoyouTests/SkyAlbumRulesPositiveControlTests.swift に置く（壊した作りは出荷版に置かない）
//  - 今あるのはスキャンの対象（タスク 10.2・R5 の前半）だけ。再スキャンの対象・判定の結果の合わせ方などは、タスク 10.3 から足す
//

import Foundation

/// 写真の記録を、識別子で引ける形にしたもの（規則の入力）
typealias SkyRecordIndex = [SkyPhotoID: SkyPhotoRecord]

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
}
