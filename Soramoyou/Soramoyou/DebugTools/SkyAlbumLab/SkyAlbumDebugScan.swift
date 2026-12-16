//
//  SkyAlbumDebugScan.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの、Debug のシミュレーターだけで使う偽の判定
//  （Kiro sky-photo-auto-album の tasks.md の外の作業・2026-12-05 に利用者が決めた）
//
//  - シミュレーターでは本物の判定（Vision の分類）が計算の場所を作れずに取り消され、1 枚も判定できない
//    （タスク15.3 の申し送り）。スキャン中・中断・再開の画面をシミュレーターで見るために、この偽の判定を使う
//  - 門は 3 つ：Debug の組み・シミュレーター・起動の引数（`-SkyAlbumDebugFakeClassifier <1 枚ごとに待つ秒>`）。
//    Release と実機の組みには、このファイルの中身が入らない（下の #if で外す）。引数が無ければ本物の判定のまま
//  - 1 枚ごとに決めた秒だけ待ち、空・保留・空ではないを順に返す（高信頼度は出さない）
//  - 版は本物と違える（方式は組み合わせ・Vision の revision なし。本物の組み合わせは revision を必ず持ち、
//    revision なしの本物は方式が「空の面積」）。版が違うので、偽の判定で付いた記録は、本物の判定では判定し直す写真になる
//  - 規則の版はふだん 0。もう 1 つの起動の引数（`-SkyAlbumDebugFakeRulesVersion <0 以上の整数>`）で変えられる
//    （版が上がった後の画面＝知らせと「もう一度ぜんぶ判定する」をシミュレーターで見るため・タスク15.5。
//    引数を足すのは 2026-12-08 に利用者が決めた）。この引数は `-SkyAlbumDebugFakeClassifier` があるときだけ効く。
//    無い・整数でない・負のときは 0（今までの起動と同じ版）
//  - 偽の判定で起動した間は、本機能の計測（scan_started など）を本番へ送らない
//    （偽の件数と、待ちでふくらんだ 1 枚あたりの時間が本番の数字に混ざらないため。利用者が決めた）
//

#if DEBUG && targetEnvironment(simulator)

    import Foundation

    // MARK: - 起動の引数で頼まれた設定

    /// 起動の引数で頼まれた、偽の判定の設定（Debug のシミュレーターだけ）
    struct SkyAlbumDebugScan: Sendable {
        /// 起動の引数の名前。すぐ後の引数を、1 枚ごとに待つ秒として読む
        static let launchArgument = "-SkyAlbumDebugFakeClassifier"
        /// 規則の版を変える起動の引数の名前。すぐ後の引数を、偽の判定の規則の版として読む
        /// （launchArgument があるときだけ読む。版が上がった後の画面を見るため・タスク15.5）
        static let rulesVersionArgument = "-SkyAlbumDebugFakeRulesVersion"
        /// 秒が読めないとき（無い・数でない・0 以下・60 より大きい）に待つ秒
        private static let defaultSeconds: Double = 5
        /// 規則の版が読めないとき（無い・整数でない・負）の版。今までの偽の判定と同じ 0
        private static let defaultRulesVersion = 0

        /// この起動で頼まれていれば設定、頼まれていなければ nil。
        /// 起動の引数は起動の間は変わらないので、最初に読んだときの 1 回だけ読む
        static let requested: SkyAlbumDebugScan? = parse(ProcessInfo.processInfo.arguments)

        /// 1 枚ごとに待つ時間
        let delay: Duration
        /// 偽の判定の規則の版（ふだん 0）
        let rulesVersion: Int
        /// 区分を順に返す係（判定を組み直しても、続きから回す）
        fileprivate let order = SkyAlbumDebugVerdictOrder()

        /// 起動の引数から設定を読む
        /// - Parameter arguments: 起動の引数（ProcessInfo の arguments）
        /// - Returns: 引数の名前があれば設定、無ければ nil
        static func parse(_ arguments: [String]) -> SkyAlbumDebugScan? {
            guard let index = arguments.firstIndex(of: launchArgument) else {
                return nil
            }
            // すぐ後の引数を秒として読む。読めないときは決まった秒で待つ（名前があれば偽の判定は使う）
            let next = arguments.index(after: index)
            let seconds = next < arguments.endIndex ? Double(arguments[next]) : nil
            let usable = seconds.flatMap { $0 > 0 && $0 <= 60 ? $0 : nil } ?? defaultSeconds
            // 規則の版の名前があれば、すぐ後の引数を整数として読む。無い・読めない・負のときは 0（今までの起動と同じ版）
            let rulesNext = arguments.firstIndex(of: rulesVersionArgument).map { arguments.index(after: $0) }
            let rules = rulesNext.flatMap { $0 < arguments.endIndex ? Int(arguments[$0]) : nil }
            let usableRules = rules.flatMap { $0 >= 0 ? $0 : nil } ?? defaultRulesVersion
            return SkyAlbumDebugScan(delay: .milliseconds(Int(usable * 1000)), rulesVersion: usableRules)
        }

        /// 偽の判定を作る
        /// - Parameter inputLongSide: 判定用の画像の長辺（本物の設定の値をそのまま渡す。値の写しを作らないため）
        /// - Returns: 偽の判定（区分の順はこの設定の係で続ける・規則の版はこの設定の版）
        func classifier(inputLongSide: Int) -> SkyAlbumDebugClassifier {
            SkyAlbumDebugClassifier(
                version: SkyClassifierVersion(method: .combined, visionRevision: nil, rulesVersion: rulesVersion),
                inputLongSide: inputLongSide,
                delay: delay,
                order: order
            )
        }
    }

    // MARK: - 偽の判定

    /// 決めた秒だけ待ち、空・保留・空ではないを順に返す偽の判定（Debug のシミュレーターだけ）
    struct SkyAlbumDebugClassifier: SkyPhotoClassifying {
        /// 本物と違う版（方式は組み合わせ・Vision の revision なし）。規則の版は設定から渡す（ふだん 0）
        let version: SkyClassifierVersion
        /// 判定用の画像の長辺（本物の設定の値）
        let inputLongSide: Int
        /// 1 枚ごとに待つ時間
        fileprivate let delay: Duration
        /// 区分を順に返す係
        fileprivate let order: SkyAlbumDebugVerdictOrder

        /// 待ってから、次の区分を返す
        ///
        /// 取り消されたら待つのをやめるだけで、区分は返す（投げない）。本物の判定も Swift の取り消しを見ずに結果を返し、
        /// スキャンは止める知らせの時点で判定中だった写真を「途中で止まった」にする（SkyPhotoScanner の judgeOne）。
        /// 投げると「読み込めなかった」に入り、本物では起きない道を通ってしまう
        func classify(_ image: SkyClassificationImage) async throws -> SkyClassification {
            try? await Task.sleep(for: delay)
            return await SkyClassification(verdict: order.take(), isHighConfidence: false)
        }
    }

    // MARK: - 区分の順

    /// 空・保留・空ではないを順に返す係（同時に呼ばれても 1 つずつ進める）
    fileprivate actor SkyAlbumDebugVerdictOrder {
        /// 返す順
        private static let verdicts: [SkyVerdict] = [.sky, .hold, .nonSky]
        /// 次に返す位置
        private var next = 0

        /// 次の区分を返して、位置を 1 つ進める
        func take() -> SkyVerdict {
            let verdict = Self.verdicts[next % Self.verdicts.count]
            next += 1
            return verdict
        }
    }

#endif
