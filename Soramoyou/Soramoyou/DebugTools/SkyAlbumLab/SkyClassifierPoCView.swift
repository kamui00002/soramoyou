//
//  SkyClassifierPoCView.swift
//  Soramoyou
//
//  空写真の自動アルバム（段階0・PoC）の画面と、設定画面に置く Debug だけの入口 ⭐️
//  （Kiro sky-photo-auto-album タスク 2.2）
//
//  - 画面に出すもの＝機種と iOS の版・全写真の許可の状態・ラベルの一覧・方式ごとの数字
//    （適合率と再現率・区分ごとの誤り）・1 枚の時間・メモリ・注記・結果のファイルの名前
//  - 全写真の許可（.readWrite）を求めるのは「全写真の許可を求める」ボタンのタップからだけ。
//    開いたとき・アプリに戻ったときは状態を読むだけ。ボタンは notDetermined のときだけ出す
//    （limited・denied では OS が許可の画面を出さないので、文で案内する）。
//    OS の画面の説明文は Info.plist に今ある利用目的の文のまま（段階0 は Info.plist を変えない）
//  - 「流す」は許可が無くても押せる。Runner は Vision の用意をアルバムを読むより先にするので、
//    許可が無くてもラベルの一覧と許可の状態だけは結果に出る（写真は 1 枚も読まない）
//  - 写真の識別子・アルバムの中身・撮影日時・位置情報を出さない（結果の型がそもそも持たない）。
//    共有・書き出しの口・print・計測は置かない。結果のファイルはアプリの中（Application Support/SkyAlbumLab/）だけ
//  - 数字の行は方式と大きさで絞って出す（行は数百・ラベルは千件規模になるため。List は必要な行だけ作る）
//  - 実行中に画面を離れても流れは続く（試作なので許す）。方式ごとのメモリのピークを取るときは、
//    1 つだけ選んでアプリを起動し直してから流す（タスク 5.1 の手順）
//  - ファイル全体を DEBUG だけにする（App Store に出す版には入らない）
//

#if DEBUG
    import Photos
    import SwiftUI

    // MARK: - 設定画面の入口

    /// 設定画面の VStack に置く Debug だけの入口（タスク 2.2）。
    /// 遷移は NavigationLink だけで持ち、SettingsView に状態を足さない。
    /// 書き込みの試作（タスク 3）の入口は、この先の画面に足す
    struct SkyAlbumLabSettingsEntry: View {
        var body: some View {
            VStack(spacing: 0) {
                // 見出し（設定画面のほかの区画の見出しと同じ大きさと色）
                HStack {
                    Image(systemName: "hammer")
                        .font(.system(size: 14))
                        .accessibilityHidden(true)
                    Text("開発用（Debug だけ）")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                    Spacer()
                }
                .foregroundColor(DesignTokens.Colors.textSecondary)
                .padding(.horizontal, DesignTokens.Spacing.sm)
                .padding(.bottom, DesignTokens.Spacing.xs)

                NavigationLink(destination: SkyClassifierPoCView()) {
                    HStack(spacing: DesignTokens.Spacing.md) {
                        Image(systemName: "cloud.sun")
                            .font(.system(size: 18))
                            .foregroundColor(.blue)
                            .frame(width: 28, height: 28)
                            .accessibilityHidden(true)
                        Text("空写真の自動アルバムの試作")
                            .font(.system(size: 16, weight: .medium, design: .rounded))
                            .foregroundColor(DesignTokens.Colors.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(DesignTokens.Colors.textTertiary)
                            .accessibilityHidden(true)
                    }
                    .padding(DesignTokens.Spacing.md)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
                .background(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.lg)
                        .fill(.ultraThinMaterial)
                )
            }
        }
    }

    // MARK: - 測るものの選び

    /// 画面で選ぶ「この回に測るもの」。メモリのピークは起動の間ずっと下がらないので、
    /// 方式ごとのピークを取るときは all 以外を選んで起動し直す
    enum SkyLabPoCChoice: Hashable, Sendable {
        /// この端末で測れる revision の全部と、方式B（空の面積）
        case all
        /// 方式A（Vision のラベル）の 1 つの revision だけ
        case visionOnly(revision: Int)
        /// 方式B（空の面積）だけ
        case coverageOnly
    }

    // MARK: - 2 本の線の表の型

    /// 2 本の線の表を選ぶ形（どの revision・どの大きさで測った数か）
    struct SkyLabPoCLineForm: Hashable, Sendable {
        let visionRevision: Int
        let size: SkyLabPoCImageSize
    }

    /// 空の面積の線 1 つぶんのまとまり（中はラベルの線の順）
    struct SkyLabPoCLineBlock: Equatable, Sendable {
        let coverageThreshold: Double
        let rows: [SkyLabPoCLineRow]
    }

    // MARK: - 物も見る表の型

    /// 物の線 1 つぶんの 1 行（中は面積の上限の順）
    struct SkyLabPoCObjectLine: Equatable, Sendable {
        let objectThreshold: Double
        let rows: [SkyLabPoCObjectRow]
    }

    /// 画面に出すひとまとまり。1 行に並べる上限の数を絞る（横に長いと折り返して、読み写しが壊れるため）
    struct SkyLabPoCObjectBlock: Equatable, Sendable {
        let group: SkyLabPoCObjectGroup
        let coverageLimits: [Double?]
        let lines: [SkyLabPoCObjectLine]
    }

    // MARK: - 表示用の関数（入出力を持たない・テストする）

    enum SkyLabPoCPresentation {
        /// 割合を「66.7%」の形で出す。nil（分母 0）は「—」にし、0% と見分けられるようにする
        static func percent(_ value: Double?) -> String {
            guard let value else { return "—" }
            return String(format: "%.1f%%", value * 100)
        }

        /// 選べる「測るもの」。全部 → revision ごと（measurableRevisions の順）→ 方式B だけ
        static func choices(measurableRevisions: [Int]) -> [SkyLabPoCChoice] {
            [.all] + measurableRevisions.map { SkyLabPoCChoice.visionOnly(revision: $0) } + [.coverageOnly]
        }

        /// 選びから Runner に渡す SkyLabPoCSelection を作る
        static func selection(for choice: SkyLabPoCChoice, measurableRevisions: [Int]) -> SkyLabPoCSelection {
            switch choice {
            case .all:
                SkyLabPoCSelection(visionRevisions: measurableRevisions, measuresCoverage: true)
            case let .visionOnly(revision):
                SkyLabPoCSelection(visionRevisions: [revision], measuresCoverage: false)
            case .coverageOnly:
                SkyLabPoCSelection(visionRevisions: [], measuresCoverage: true)
            }
        }

        /// 行に出てくる方式（初めに出てきた順・重なりなし）
        static func methods(in rows: [SkyLabPoCEvaluationRow]) -> [SkyLabPoCMethodKey] {
            var seen: [SkyLabPoCMethodKey] = []
            for row in rows where !seen.contains(row.method) {
                seen.append(row.method)
            }
            return seen
        }

        /// 行に出てくる大きさ（初めに出てきた順・重なりなし）
        static func sizes(in rows: [SkyLabPoCEvaluationRow]) -> [SkyLabPoCImageSize] {
            var seen: [SkyLabPoCImageSize] = []
            for row in rows where !seen.contains(row.size) {
                seen.append(row.size)
            }
            return seen
        }

        /// 方式と大きさの両方が合う行だけ（元の順のまま）
        static func rows(
            _ rows: [SkyLabPoCEvaluationRow], method: SkyLabPoCMethodKey, size: SkyLabPoCImageSize
        ) -> [SkyLabPoCEvaluationRow] {
            rows.filter { $0.method == method && $0.size == size }
        }

        // MARK: 2 本の線の表（結果のファイルを端末の外に出さず、この表を画面で読む）

        /// 行に出てくる形（初めに出てきた順・重なりなし）
        static func lineForms(in rows: [SkyLabPoCLineRow]) -> [SkyLabPoCLineForm] {
            var seen: [SkyLabPoCLineForm] = []
            for row in rows {
                let form = SkyLabPoCLineForm(visionRevision: row.visionRevision, size: row.size)
                if !seen.contains(form) { seen.append(form) }
            }
            return seen
        }

        /// 初めに出す形＝出荷版の判定と同じ revision・長辺（縮小版を許さない回）。無ければ初めの形。
        /// 出荷版は、まず高画質で頼み、端末に無いときだけ縮小版を使う（D14）ので、ふだんの写真は縮小版を許さない回と同じになる
        static func initialLineForm(
            in forms: [SkyLabPoCLineForm], shipping: SkyClassifierSettings
        ) -> SkyLabPoCLineForm? {
            let shippingForm = SkyLabPoCLineForm(
                visionRevision: shipping.visionRevision,
                size: SkyLabPoCImageSize(longSide: shipping.inputLongSide, acceptsDegraded: false)
            )
            return forms.contains(shippingForm) ? shippingForm : forms.first
        }

        /// 形が合う行を、空の面積の線ごとにまとめる（どちらも元の順のまま）
        static func lineBlocks(_ rows: [SkyLabPoCLineRow], form: SkyLabPoCLineForm) -> [SkyLabPoCLineBlock] {
            let matched = rows.filter { $0.visionRevision == form.visionRevision && $0.size == form.size }
            var lines: [Double] = []
            for row in matched where !lines.contains(row.coverageThreshold) {
                lines.append(row.coverageThreshold)
            }
            return lines.map { line in
                SkyLabPoCLineBlock(coverageThreshold: line, rows: matched.filter { $0.coverageThreshold == line })
            }
        }

        /// 1 行の文字。「ラベルの線  主体の空/保留  一部の空/保留  空でないの空/保留」。
        /// 読み写しで列がずれないよう、枚数は 3 桁にそろえる
        static func lineCellText(_ row: SkyLabPoCLineRow) -> String {
            String(format: "%.2f", row.skyLabelThreshold)
                + row.counts.map { String(format: "  %3ld/%3ld", $0.sky, $0.held) }.joined()
        }

        // MARK: 物も見る表（これも画面で読む）

        /// 形が合う表（形は 2 本の線の表と同じ選びを使う）
        static func objectTable(in tables: [SkyLabPoCObjectTable], form: SkyLabPoCLineForm) -> SkyLabPoCObjectTable? {
            tables.first { $0.visionRevision == form.visionRevision && $0.size == form.size }
        }

        /// 組ごとに、面積の上限を limitsPerBlock 個ずつのまとまりに分ける（どれも元の順のまま）
        static func objectBlocks(_ table: SkyLabPoCObjectTable, limitsPerBlock: Int = 3) -> [SkyLabPoCObjectBlock] {
            var groups: [SkyLabPoCObjectGroup] = []
            var objectThresholds: [Double] = []
            var limits: [Double?] = []
            for row in table.rows {
                if !groups.contains(row.group) { groups.append(row.group) }
                if !objectThresholds.contains(row.objectThreshold) { objectThresholds.append(row.objectThreshold) }
                if !limits.contains(row.coverageLimit) { limits.append(row.coverageLimit) }
            }
            let blockLimits = stride(from: 0, to: limits.count, by: limitsPerBlock).map { start in
                Array(limits[start ..< min(start + limitsPerBlock, limits.count)])
            }
            return groups.flatMap { group in
                let ofGroup = table.rows.filter { $0.group == group }
                return blockLimits.map { block in
                    SkyLabPoCObjectBlock(
                        group: group, coverageLimits: block,
                        lines: objectThresholds.map { threshold in
                            SkyLabPoCObjectLine(
                                objectThreshold: threshold,
                                rows: ofGroup.filter {
                                    $0.objectThreshold == threshold && block.contains($0.coverageLimit)
                                }
                            )
                        }
                    )
                }
            }
        }

        /// 列の見出し。「<0.30」は、空の面積が 0.30 より小さい写真だけを保留へ回す列。
        /// 初めの 3 文字は物の線の分を空け、1 列は半角 11 文字ぶん（数の列と同じ幅）で右に寄せる
        static func objectHeaderText(_ limits: [Double?]) -> String {
            let columns = limits.map { limit -> String in
                guard let limit else {
                    // 全角 2 文字は、半角 4 文字ぶんの幅
                    return String(repeating: " ", count: 7) + "常に"
                }
                return String(repeating: " ", count: 6) + String(format: "<%.2f", limit)
            }
            return String(repeating: " ", count: 3) + columns.joined()
        }

        /// 1 行の文字。「物の線  主役/主役でない/空でない  …」。数はどれも「空」になる枚数
        static func objectLineText(_ line: SkyLabPoCObjectLine) -> String {
            let columns = line.rows.map { row in
                "  " + zip(["%3ld", "%2ld", "%2ld"], row.counts).map { String(format: $0, $1.sky) }.joined(separator: "/")
            }
            return String(format: "%.1f", line.objectThreshold) + columns.joined()
        }

        /// 線を動かしても変わらない数と、物を見ないとき（今の出荷版）の数
        static func objectFixedCountsLines(_ table: SkyLabPoCObjectTable) -> [String] {
            let overlap = "（うち \(table.alsoInMainCount) 枚は、主役のアルバムにもいるので、主役にだけ数えた）"
            return ["比べた \(table.comparableCount) 枚" + overlap] + table.shippedCounts.map { counts in
                "\(objectTruthTitle(counts.truth)) \(counts.excluded + counts.sky + counts.held + counts.rest) 枚"
                    + "＝空 \(counts.sky)・保留 \(counts.held)・屋内と書類 \(counts.excluded)・残り \(counts.rest)"
            }
        }

        /// 組の語に当たった、この端末のラベル（読む前に、空振りの組が無いかを見る）
        static func objectIdentifiers(
            for group: SkyLabPoCObjectGroup, revision: Int, in catalogs: [SkyLabPoCCatalogRecord]
        ) -> [String] {
            let matcher = group.matcher
            return catalogs.first { $0.revision == revision }?.allIdentifiers.filter { matcher.matches($0) } ?? []
        }

        // MARK: 文言（テストしない＝陽性対照なし）

        static func choiceTitle(_ choice: SkyLabPoCChoice, measurableRevisions: [Int]) -> String {
            switch choice {
            case .all:
                let revisions = measurableRevisions.map(String.init).joined(separator: "・")
                return revisions.isEmpty ? "全部（空の面積だけ）" : "全部（rev \(revisions) と空の面積）"
            case let .visionOnly(revision):
                return "方式A だけ（ラベル・rev \(revision)）"
            case .coverageOnly:
                return "方式B だけ（空の面積）"
            }
        }

        static func methodTitle(_ key: SkyLabPoCMethodKey) -> String {
            switch key.kind {
            case .visionLabels:
                "方式A（ラベル・rev \(key.visionRevision.map(String.init) ?? "?")）"
            case .skyCoverage:
                "方式B（空の面積）"
            case .combined:
                "組み合わせ（rev \(key.visionRevision.map(String.init) ?? "?")）"
            }
        }

        static func sizeTitle(_ size: SkyLabPoCImageSize) -> String {
            size.acceptsDegraded ? "長辺 \(size.longSide)・縮小版でよい" : "長辺 \(size.longSide)"
        }

        static func truthTitle(_ truth: SkyLabTruth) -> String {
            switch truth {
            case .skyMain: "空が主体"
            case .skyPartial: "空は一部"
            case .noSky: "空でない"
            }
        }

        static func ruleTitle(_ rule: SkyLabPoCPositiveRule) -> String {
            switch rule {
            case .mainOnly: "主体だけを空に数える"
            case .mainAndPartial: "一部も空に数える"
            }
        }

        static func authorizationTitle(_ authorization: SkyLibraryAuthorization) -> String {
            switch authorization {
            case .notDetermined: "まだ聞いていない"
            case .restricted: "制限されている"
            case .denied: "許可していない"
            case .limited: "選んだ写真だけ"
            case .authorized: "全写真（フルアクセス）"
            }
        }

        static func statusTitle(_ status: SkyLabPoCStatus) -> String {
            let truth = status.truth.map { "（\(truthTitle($0))）" } ?? ""
            switch status.kind {
            case .completed:
                return "最後まで流れた"
            case .permissionInsufficient:
                let state = status.authorization.flatMap(SkyLibraryAuthorization.init(rawValue:)).map(authorizationTitle) ?? "不明"
                return "全写真の許可が無いので、写真は読んでいない（許可: \(state)）"
            case .permissionChangedDuringRun:
                return "途中で許可が変わったので止めた"
            case .albumNotFound:
                return "評価用のアルバムが見つからない\(truth)"
            case .albumAmbiguous:
                return "同じ名前の評価用のアルバムが \(status.count ?? 0) 個ある\(truth)"
            case .albumReadFailed:
                return "評価用のアルバムを読めなかった\(truth)"
            }
        }

        static func catalogStatusTitle(_ status: SkyLabPoCCatalogRecord.Status) -> String {
            switch status {
            case .ready: "空・雲のラベルあり"
            case .noSkyCloudLabels: "空・雲のラベルが無い（方式A の数字は出さない）"
            case .revisionUnsupported: "この OS では使えない revision"
            case .failed: "ラベルの一覧を取れなかった"
            }
        }

        static func thresholdTitle(_ row: SkyLabPoCEvaluationRow) -> String {
            let exclusion = row.exclusionThreshold.map { String(format: "・屋内と書類 %.1f", $0) } ?? ""
            return String(format: "しきい値 %.2f", row.threshold) + exclusion + "・比べた \(row.comparableCount) 枚"
        }

        static func metricsLine(_ metrics: SkyLabPoCRuleMetrics) -> String {
            let errors = metrics.errorsByTruth.map { "\(truthTitle($0.truth)) \($0.count)" }.joined(separator: "・")
            return "\(ruleTitle(metrics.rule))：適合 \(percent(metrics.precision))・再現 \(percent(metrics.recall))"
                + "（TP \(metrics.truePositive)・FP \(metrics.falsePositive)・FN \(metrics.falseNegative)）"
                + "\n誤り：\(errors)"
        }

        static func lineFormTitle(_ form: SkyLabPoCLineForm) -> String {
            "rev \(form.visionRevision)・\(sizeTitle(form.size))"
        }

        /// 2 本の線を動かしても変わらない数（どの行から作っても同じ）。
        /// 「空＋保留」は、表から読み写した数の検算に使う
        static func lineFixedCountsLine(_ row: SkyLabPoCLineRow) -> String {
            row.counts.map { counts in
                "\(truthTitle(counts.truth)) \(counts.excluded + counts.sky + counts.held + counts.rest) 枚"
                    + "＝空＋保留 \(counts.sky + counts.held)・屋内と書類 \(counts.excluded)・残り \(counts.rest)"
            }.joined(separator: "\n")
        }

        /// 表の読み方。今の出荷版の線の値は設定から取る（ここに写しを持たない）
        static func lineTableGuide(_ lines: SkyVerdictThresholds) -> String {
            let columns = SkyLabTruth.allCases.map(truthTitle).joined(separator: "・")
            return "左から、ラベルの線・\(columns)。数はどれも 空/保留 の枚数。"
                + String(format: "今の出荷版は、面積の線 %.2f・ラベルの線 %.2f のマス。", lines.coverage, lines.hold)
        }

        /// 物も見る表での区分の呼び名。「空は一部」のアルバムから、主体にもいる写真を除いた分が「主役でない」
        static func objectTruthTitle(_ truth: SkyLabTruth) -> String {
            switch truth {
            case .skyMain: "主役"
            case .skyPartial: "主役でない"
            case .noSky: "空でない"
            }
        }

        static func objectGroupTitle(_ group: SkyLabPoCObjectGroup) -> String {
            switch group {
            case .people: "人"
            case .vehicle: "乗り物"
            case .animalFood: "動物・食べ物"
            case .building: "建物"
            case .structure: "構造物"
            case .plant: "植物"
            case .ground: "地面・道"
            case .together: "まとめ（人・乗り物・動物と食べ物・建物）"
            }
        }

        /// 物も見る表の読み方。今の出荷版の線の値は設定から取る（ここに写しを持たない）
        static func objectTableGuide(_ lines: SkyVerdictThresholds) -> String {
            let columns = SkyLabTruth.allCases.map(objectTruthTitle).joined(separator: "/")
            return "行は物の線、列は空の面積の上限。物のラベルが線以上で、しかも空の面積が上限より小さい写真を、空から保留へ回す。"
                + "数は「空」のまま残る枚数で、\(columns) の順。保留へ回した枚数は、上の「空」の数から引く。"
                + "物の線 0.0 の行は、物を見ずに面積だけで分けたのと同じ。"
                + String(
                    format: "今の出荷版は物を見ない（屋内と書類 %.1f・面積 %.2f・ラベル %.2f）。",
                    lines.exclusion, lines.coverage, lines.hold
                )
        }

        static func millisecondsTitle(_ stats: SkyLabPoCStats?) -> String {
            guard let stats else { return "—" }
            return String(
                format: "中央値 %.1f ms（最小 %.1f・最大 %.1f・平均 %.1f・%ld 件）",
                stats.median, stats.minimum, stats.maximum, stats.mean, stats.count
            )
        }

        static func megabytes(_ bytes: Double?) -> String {
            guard let bytes else { return "—" }
            return String(format: "%.1f MB", bytes / 1_048_576)
        }

        static func sizeCountsLine(_ counts: SkyLabPoCSizeCounts) -> String {
            var parts = [
                "試した \(counts.attempted)", "画像 \(counts.images)", "iCloud だけ \(counts.inCloudOnly)",
                "取れない \(counts.unavailable)", "読めない \(counts.readFailed)", "時間切れ \(counts.timedOut)",
                "縮小版 \(counts.degradedImages)", "比べた \(counts.comparable)",
            ]
            if let longSide = counts.actualLongSide {
                parts.append(String(format: "実際の長辺の中央値 %.0f", longSide.median))
            }
            for failure in counts.extractorFailures {
                parts.append("\(methodTitle(failure.method))の失敗 \(failure.count)")
            }
            let byTruth = counts.byTruth.map { "\(truthTitle($0.truth)) \($0.count)" }.joined(separator: "・")
            return parts.joined(separator: "・") + "\n区分ごとの試した数：\(byTruth)"
        }
    }

    // MARK: - 画面の状態

    /// 画面の状態。許可を求めるのは requestFullAccess（ボタンのタップ）からだけ
    @MainActor
    final class SkyClassifierPoCModel: ObservableObject {
        @Published private(set) var authorization: SkyLibraryAuthorization = .notDetermined
        @Published private(set) var isRequesting = false
        @Published var choice: SkyLabPoCChoice = .all
        @Published private(set) var isRunning = false
        @Published private(set) var progress: SkyLabPoCProgress?
        @Published private(set) var result: SkyLabPoCResult?
        /// 結果のファイルの名前（場所はアプリの中だけ）。保存できなければ nil で saveFailed が true
        @Published private(set) var savedFileName: String?
        @Published private(set) var saveFailed = false
        @Published var methodFilter: SkyLabPoCMethodKey?
        @Published var sizeFilter: SkyLabPoCImageSize?
        /// 2 本の線の表に出す形
        @Published var lineFormFilter: SkyLabPoCLineForm?

        let device: SkyLabPoCDeviceInfo
        let measurableRevisions: [Int]

        init() {
            device = SkyLabPoCDevice.live()
            measurableRevisions = VisionRevisionPlan.current(vision: VNSkyLabVisionClassifier())
            refreshAuthorization()
        }

        var choices: [SkyLabPoCChoice] {
            SkyLabPoCPresentation.choices(measurableRevisions: measurableRevisions)
        }

        /// 許可の状態を読むだけ（OS の画面は出さない）
        func refreshAuthorization() {
            authorization = SkyLibraryAuthorization(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        }

        /// 全写真の許可を求める（ボタンのタップからだけ呼ぶ）。OS が画面を出すのは notDetermined のときだけ
        func requestFullAccess() {
            guard authorization == .notDetermined, !isRequesting else { return }
            isRequesting = true
            Task {
                let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
                authorization = SkyLibraryAuthorization(status)
                isRequesting = false
            }
        }

        /// 試作を 1 回流し、結果を画面とアプリの中のファイルに出す
        func run() {
            guard !isRunning else { return }
            isRunning = true
            progress = nil
            result = nil
            savedFileName = nil
            saveFailed = false
            let selection = SkyLabPoCPresentation.selection(for: choice, measurableRevisions: measurableRevisions)
            // 進み具合は MainActor に戻して出す（流れの Task が self を持つ間だけ呼ばれるので、強く持ってよい）
            let onProgress: @Sendable (SkyLabPoCProgress) -> Void = { progress in
                Task { @MainActor in
                    self.receive(progress)
                }
            }
            Task {
                // 重い計算をメインで回さない（画面を止めない）
                let runner = SkyLabPoCRunner.live()
                let finished = await Task.detached(priority: .userInitiated) {
                    await runner.run(configuration: .default, selection: selection, onProgress: onProgress)
                }.value
                result = finished
                methodFilter = SkyLabPoCPresentation.methods(in: finished.rows).first
                sizeFilter = SkyLabPoCPresentation.sizes(in: finished.rows).first
                lineFormFilter = SkyLabPoCPresentation.initialLineForm(
                    in: SkyLabPoCPresentation.lineForms(in: finished.lineRows),
                    shipping: SkyAlbumConfiguration.current.classifier
                )
                do {
                    let directory = try SkyLabPoCResultWriter.liveDirectory()
                    savedFileName = try SkyLabPoCResultWriter.write(finished, to: directory).lastPathComponent
                } catch {
                    // エラーの文は場所を含みうるので出さない
                    saveFailed = true
                }
                refreshAuthorization()
                isRunning = false
            }
        }

        /// 進み具合を受け取る。届く順が前後しても、数が減る向きには戻さない
        private func receive(_ newProgress: SkyLabPoCProgress) {
            if let current = progress, current.done > newProgress.done { return }
            progress = newProgress
        }
    }

    // MARK: - 画面

    /// PoC の画面（タスク 2.2）。入口は設定画面の SkyAlbumLabSettingsEntry だけ
    struct SkyClassifierPoCView: View {
        @StateObject private var model = SkyClassifierPoCModel()
        @Environment(\.scenePhase) private var scenePhase
        /// 書き込みの試作を全画面で出しているか（タスク 3）
        @State private var isWriteProbePresented = false
        /// 出荷版の窓口の確かめを全画面で出しているか（タスク 8.5）
        @State private var isGatewayProbePresented = false
        /// スキャンの重さを測る道具を全画面で出しているか（タスク 17.8）
        @State private var isScanLoadProbePresented = false

        var body: some View {
            List {
                deviceSection
                permissionSection
                runSection
                writeProbeSection
                if let result = model.result {
                    resultSections(result)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("空写真の自動アルバムの試作")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                model.refreshAuthorization()
            }
            .onChange(of: scenePhase) { phase in
                // 設定アプリで許可を変えて戻ってきたときに読み直す（求めはしない）
                if phase == .active { model.refreshAuthorization() }
            }
            // 書き込みの試作は、押し込む形でなく全画面で重ねて出す。設定画面はシートなので、押し込んだ先からは
            // 下へ引いて閉じる操作を止められず（iOS 27.0 のシミュレーターで確かめた）、閉じると作ったアルバムの
            // 識別子が画面と一緒に消えるため。全画面は下へ引いても閉じない。閉じるのは試作の画面の閉じるボタンだけ。
            // 行の中でなくここに付ける（行に付けると、行が画面外へ流れたときに一緒に閉じうる）
            .fullScreenCover(isPresented: $isWriteProbePresented) {
                NavigationStack {
                    SkyAlbumWriteProbeView()
                }
            }
            .fullScreenCover(isPresented: $isGatewayProbePresented) {
                NavigationStack {
                    SkyAlbumGatewayProbeView()
                }
            }
            // スキャンの重さを測る道具（タスク 17.8）。長く流すので、下へ引いても閉じない全画面で出す
            .fullScreenCover(isPresented: $isScanLoadProbePresented) {
                NavigationStack {
                    SkyScanLoadProbeView()
                }
            }
        }

        // MARK: 機種と iOS の版

        private var deviceSection: some View {
            Section {
                LabeledContent("機種", value: model.device.modelIdentifier)
                LabeledContent("iOS の版", value: model.device.systemVersion)
            } header: {
                Text("この端末")
            } footer: {
                // 試作の目印（タスク 2.3）。Release に入らないことを .app の中のバイトで数えるための文字列で、
                // ここで参照しないと最適化で消えうる。ローカライズのキーにしないよう verbatim で出す
                Text(verbatim: SkyAlbumLabMarks.all.joined(separator: " "))
            }
        }

        // MARK: 全写真の許可

        private var permissionSection: some View {
            Section {
                LabeledContent("全写真の許可", value: SkyLabPoCPresentation.authorizationTitle(model.authorization))
                switch model.authorization {
                case .notDetermined:
                    Button("全写真の許可を求める") {
                        model.requestFullAccess()
                    }
                    .disabled(model.isRequesting)
                case .authorized:
                    EmptyView()
                case .limited, .denied, .restricted:
                    Text("OS はもう許可の画面を出さない。設定アプリの、このアプリの「写真」で「フルアクセス」に変える。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("写真ライブラリ")
            } footer: {
                Text("ボタンを押すと OS の許可の画面が出る。「フルアクセスを許可」を選ぶ（評価用のアルバムは全写真の許可でしか読めない）。説明の文はアプリに今ある文のまま。")
            }
        }

        // MARK: 流す

        private var runSection: some View {
            Section {
                Picker("測るもの", selection: $model.choice) {
                    ForEach(model.choices, id: \.self) { choice in
                        Text(SkyLabPoCPresentation.choiceTitle(choice, measurableRevisions: model.measurableRevisions))
                            .tag(choice)
                    }
                }
                .disabled(model.isRunning)

                Button(model.isRunning ? "流している…" : "流す") {
                    model.run()
                }
                .disabled(model.isRunning)

                if let progress = model.progress {
                    ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                    Text("\(progress.done) / \(progress.total)")
                        .font(.footnote.monospacedDigit())
                        .foregroundColor(.secondary)
                }

                ForEach(SkyLabTruth.allCases, id: \.self) { truth in
                    LabeledContent(
                        SkyLabPoCPresentation.truthTitle(truth),
                        value: SkyLabPoCConfiguration.default.albumTitles[truth] ?? "—"
                    )
                    .font(.footnote)
                }
            } header: {
                Text("流す")
            } footer: {
                Text("許可が無くても押せる（ラベルの一覧と許可の状態だけが出る）。下の 3 つは、写真アプリに作る評価用のアルバムの名前。方式ごとのメモリのピークを取るときは、1 つだけ選んでアプリを起動し直してから流す。")
            }
        }

        // MARK: 書き込みの試作の入口（タスク 3）

        private var writeProbeSection: some View {
            Section {
                // 全画面で出す（body の fullScreenCover の説明）
                Button("書き込みの試作") {
                    isWriteProbePresented = true
                }
                // 出荷版の窓口の確かめ（タスク 8.5）。全画面で出す（body の fullScreenCover の説明と同じ理由）
                Button("出荷版の窓口の確かめ") {
                    isGatewayProbePresented = true
                }
                // スキャンの重さを測る道具（タスク 17.8）。全画面で出す（body の fullScreenCover の説明）
                Button("スキャンの重さを測る") {
                    isScanLoadProbePresented = true
                }
            } footer: {
                Text("書き込みの試作は、専用アルバムを作って素材の写真を足し・外し、確認の表示と変更履歴を記録する。窓口の確かめは、出荷版の窓口で同じ素材を作る・読む・加える・外す。テスト端末だけで使う。")
            }
        }

        // MARK: 結果

        @ViewBuilder
        private func resultSections(_ result: SkyLabPoCResult) -> some View {
            Section("結果") {
                Text(SkyLabPoCPresentation.statusTitle(result.status))
                if let name = model.savedFileName {
                    LabeledContent("結果のファイル", value: name)
                        .font(.footnote)
                } else if model.saveFailed {
                    Text("結果のファイルを保存できなかった")
                        .foregroundColor(.red)
                }
            }

            objectSection(result)
            lineSection(result)
            catalogSection(result)
            metricsSection(result)
            countsSection(result)
            timingSection(result)
            memorySection(result)

            Section("注記") {
                ForEach(Array(result.notes.enumerated()), id: \.offset) { _, note in
                    Text(note).font(.footnote)
                }
            }
        }

        /// ラベルの一覧（1.7・1.8）
        private func catalogSection(_ result: SkyLabPoCResult) -> some View {
            Section("ラベルの一覧（方式A）") {
                if result.catalogs.isEmpty {
                    Text("方式A を測っていない")
                        .foregroundColor(.secondary)
                }
                ForEach(result.catalogs, id: \.revision) { catalog in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("rev \(catalog.revision)：\(SkyLabPoCPresentation.catalogStatusTitle(catalog.status))")
                            .font(.subheadline.weight(.semibold))
                        Text("空・雲：\(catalog.skyIdentifiers.isEmpty ? "—" : catalog.skyIdentifiers.joined(separator: ", "))")
                            .font(.footnote)
                        Text("屋内・書類：\(catalog.exclusionIdentifiers.isEmpty ? "—" : catalog.exclusionIdentifiers.joined(separator: ", "))")
                            .font(.footnote)
                    }
                    DisclosureGroup("ラベルの全部（\(catalog.allIdentifiers.count) 件）") {
                        ForEach(catalog.allIdentifiers, id: \.self) { identifier in
                            Text(verbatim: identifier)
                                .font(.system(.footnote, design: .monospaced))
                        }
                    }
                }
            }
        }

        /// 方式ごとの数字（1.12・1.13・1.19）。方式と大きさで絞って出す
        @ViewBuilder
        private func metricsSection(_ result: SkyLabPoCResult) -> some View {
            let methods = SkyLabPoCPresentation.methods(in: result.rows)
            let sizes = SkyLabPoCPresentation.sizes(in: result.rows)
            Section("方式ごとの数字") {
                if result.rows.isEmpty {
                    Text("数字の行は無い（写真を読めなかったか、測れる方式が無い）")
                        .foregroundColor(.secondary)
                } else {
                    Picker("方式", selection: $model.methodFilter) {
                        ForEach(methods, id: \.self) { method in
                            Text(SkyLabPoCPresentation.methodTitle(method)).tag(Optional(method))
                        }
                    }
                    Picker("大きさ", selection: $model.sizeFilter) {
                        ForEach(sizes, id: \.self) { size in
                            Text(SkyLabPoCPresentation.sizeTitle(size)).tag(Optional(size))
                        }
                    }
                    if let method = model.methodFilter, let size = model.sizeFilter {
                        let filtered = SkyLabPoCPresentation.rows(result.rows, method: method, size: size)
                        ForEach(Array(filtered.enumerated()), id: \.offset) { _, row in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(SkyLabPoCPresentation.thresholdTitle(row))
                                    .font(.subheadline.weight(.semibold))
                                ForEach(row.metrics, id: \.rule) { metrics in
                                    Text(SkyLabPoCPresentation.metricsLine(metrics))
                                        .font(.footnote)
                                }
                            }
                        }
                    }
                }
            }
        }

        /// 物も見る表（2 本の線で分かれなかった後の測り直し）。形の選びは 2 本の線の表と一緒に使う
        @ViewBuilder
        private func objectSection(_ result: SkyLabPoCResult) -> some View {
            let forms = SkyLabPoCPresentation.lineForms(in: result.lineRows)
            Section {
                if result.objectTables.isEmpty {
                    Text("表は無い（写真を読めなかったか、ラベルと空の面積の両方を測っていない）")
                        .foregroundColor(.secondary)
                } else {
                    Picker("形", selection: $model.lineFormFilter) {
                        ForEach(forms, id: \.self) { form in
                            Text(SkyLabPoCPresentation.lineFormTitle(form)).tag(Optional(form))
                        }
                    }
                    if let form = model.lineFormFilter,
                       let table = SkyLabPoCPresentation.objectTable(in: result.objectTables, form: form)
                    {
                        Text(SkyLabPoCPresentation.objectFixedCountsLines(table).joined(separator: "\n"))
                            .font(.footnote)
                        let blocks = SkyLabPoCPresentation.objectBlocks(table)
                        ForEach(SkyLabPoCObjectGroup.allCases, id: \.self) { group in
                            objectGroupRow(
                                group, blocks: blocks.filter { $0.group == group },
                                identifiers: SkyLabPoCPresentation.objectIdentifiers(
                                    for: group, revision: form.visionRevision, in: result.catalogs
                                )
                            )
                        }
                    }
                }
            } header: {
                Text("物も見る表")
            } footer: {
                Text(SkyLabPoCPresentation.objectTableGuide(SkyAlbumConfiguration.current.classifier.thresholds))
            }
        }

        /// 組 1 つぶん。1 行ずつ別の文字にし、折り返さずに縮める（折り返すと列がずれて、読み写しが壊れるため）
        private func objectGroupRow(
            _ group: SkyLabPoCObjectGroup, blocks: [SkyLabPoCObjectBlock], identifiers: [String]
        ) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(SkyLabPoCPresentation.objectGroupTitle(group))
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: identifiers.isEmpty ? "この端末に無い" : identifiers.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundColor(.secondary)
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    let lines = [SkyLabPoCPresentation.objectHeaderText(block.coverageLimits)]
                        + block.lines.map(SkyLabPoCPresentation.objectLineText)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(verbatim: line)
                                .font(.system(.footnote, design: .monospaced))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }

        /// 2 本の線の表（タスク 17.7 の後の測り直し）。結果のファイルを端末の外に出さず、この表を画面で読む。
        /// 面積の線 1 つぶんを 1 つの等幅の文字にまとめる（読み写すときに行が画面の境目で切れにくいように）
        @ViewBuilder
        private func lineSection(_ result: SkyLabPoCResult) -> some View {
            let forms = SkyLabPoCPresentation.lineForms(in: result.lineRows)
            Section {
                if forms.isEmpty {
                    Text("表の行は無い（写真を読めなかったか、ラベルと空の面積の両方を測っていない）")
                        .foregroundColor(.secondary)
                } else {
                    Picker("形", selection: $model.lineFormFilter) {
                        ForEach(forms, id: \.self) { form in
                            Text(SkyLabPoCPresentation.lineFormTitle(form)).tag(Optional(form))
                        }
                    }
                    if let form = model.lineFormFilter {
                        let blocks = SkyLabPoCPresentation.lineBlocks(result.lineRows, form: form)
                        if let row = blocks.first?.rows.first {
                            Text("比べた \(row.comparableCount) 枚\n\(SkyLabPoCPresentation.lineFixedCountsLine(row))")
                                .font(.footnote)
                        }
                        ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(format: "空の面積の線 %.2f", block.coverageThreshold))
                                    .font(.subheadline.weight(.semibold))
                                Text(verbatim: block.rows.map(SkyLabPoCPresentation.lineCellText).joined(separator: "\n"))
                                    .font(.system(.footnote, design: .monospaced))
                            }
                        }
                    }
                }
            } header: {
                Text("2 本の線の表")
            } footer: {
                Text(SkyLabPoCPresentation.lineTableGuide(SkyAlbumConfiguration.current.classifier.thresholds))
            }
        }

        /// 大きさごとの数（来た画像・iCloud だけ・時間切れなど）
        private func countsSection(_ result: SkyLabPoCResult) -> some View {
            Section("大きさごとの数") {
                if result.sizeCounts.isEmpty {
                    Text("写真を読む前に止まった")
                        .foregroundColor(.secondary)
                }
                ForEach(result.sizeCounts, id: \.size) { counts in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(SkyLabPoCPresentation.sizeTitle(counts.size))
                            .font(.subheadline.weight(.semibold))
                        Text(SkyLabPoCPresentation.sizeCountsLine(counts))
                            .font(.footnote)
                    }
                }
            }
        }

        /// 1 枚あたりの時間（1.14）
        private func timingSection(_ result: SkyLabPoCResult) -> some View {
            Section("1 枚あたりの時間") {
                if result.timings.isEmpty {
                    Text("—")
                        .foregroundColor(.secondary)
                }
                ForEach(Array(result.timings.enumerated()), id: \.offset) { _, timing in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(SkyLabPoCPresentation.methodTitle(timing.method))・\(SkyLabPoCPresentation.sizeTitle(timing.size))")
                            .font(.subheadline.weight(.semibold))
                        Text(SkyLabPoCPresentation.millisecondsTitle(timing.milliseconds))
                            .font(.footnote)
                    }
                }
            }
        }

        /// メモリ（1.14）。ledger のピークは起動の間ずっと下がらない値で、方式ごとではない
        private func memorySection(_ result: SkyLabPoCResult) -> some View {
            Section("メモリ") {
                ForEach(result.memory.maxDeltaBytesByMethod ?? [], id: \.method) { record in
                    LabeledContent(
                        "\(SkyLabPoCPresentation.methodTitle(record.method))の差の最大",
                        value: SkyLabPoCPresentation.megabytes(Double(record.bytes))
                    )
                }
                LabeledContent(
                    "使用量（始め → 終わり）",
                    value: "\(SkyLabPoCPresentation.megabytes(result.memory.startPhysFootprint.map(Double.init))) → "
                        + SkyLabPoCPresentation.megabytes(result.memory.endPhysFootprint.map(Double.init))
                )
                LabeledContent(
                    "起動からのピーク（始め → 終わり）",
                    value: "\(SkyLabPoCPresentation.megabytes(result.memory.startLifetimePeak.map(Double.init))) → "
                        + SkyLabPoCPresentation.megabytes(result.memory.endLifetimePeak.map(Double.init))
                )
            }
            .font(.footnote)
        }
    }

    // Release に入らないことを確かめる目印（タスク 2.3。決まりは SkyAlbumLabMarks の説明）
    extension SkyAlbumLabMarks {
        static let view = "SKYALBUMLAB-MARK-VIEW"
    }
#endif
