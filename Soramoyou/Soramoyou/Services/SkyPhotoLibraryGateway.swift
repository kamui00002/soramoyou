//
//  SkyPhotoLibraryGateway.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの PhotoKit の窓口（Kiro sky-photo-auto-album タスク 8.1〜8.5・設計の「PhotoKitの窓口」の節）
//
//  タスク 8.1 で作ったのは、許可の口の約束と、PhotoKit を呼ぶ前の門の 2 つ。
//  タスク 8.2 で、写真を読む操作の約束（スキャンの対象・今もある写真）と、それを門を通して呼ぶ読み手を足した。
//  タスク 8.3 で、判定用の画像と縮小画像を取り出す操作を、同じ約束と読み手に足した。
//  タスク 8.4 で、アルバムの操作の約束（ID で読む・名前で探す・作る）と、それを門を通して呼ぶ側を足した。
//  タスク 8.5 で、写真を加える・外す操作（書く直前と直後の変更履歴の印つき）を同じ約束に足し、
//  変更履歴の今の印を読む操作の約束と、それを門を通して呼ぶ側を足した。
//  タスク 19.1 で、保存した印から後の変更を読む操作（changes(since:selfWrites:)）と、
//  変更の列を差分に畳む規則（SkyChangeHistoryMerge）を足した。
//
//  - このファイルは Foundation と UIKit だけを import する（UIKit は縮小画像の UIImage と CGSize のため）。
//    Photos は import しない（約束の型に PHAsset・位置情報が出ないようにするため・2.8）
//
//  - 今の許可の状態は、OS の画面を出さずに読む。全写真の許可を求めるのは requestFullAccess だけで、
//    呼ぶのは説明の「続ける」からだけ（4.2・4.3）。門は許可を求めない（4.4）
//  - 窓口のどの操作も、PhotoKit を呼ぶ側（backend）に門を通してしか触れない。
//    門は backend をしまい込み、許可を読んで全写真の許可だったときだけ、閉じた処理の中で backend を渡す。
//    8.2〜8.5 で足す操作は、必ず SkyPhotoKitGate.callPhotoKit の中で PhotoKit を呼ぶこと
//  - 全写真の許可（authorized）でなければ、PhotoKit を呼ばずに permissionInsufficient を返す。
//    限定アクセス（limited）も止める（4.4・4.8。限定アクセスでは専用アルバムが扱えない）
//  - 許可は呼ばれるたびに読み直し、覚えておかない（スキャン中や追加中に下がりうる・4.12）
//  - 許可の口は差し替えられる形にする（単体テストでは偽物に替える・P10）
//

import Foundation
import UIKit

// MARK: - 許可の口

/// 写真ライブラリの許可を読む・求める口（4.2・4.3・4.4・4.8）。本物は PhotoKitSkyLibraryPermission
protocol SkyLibraryPermissionProviding: Sendable {
    /// 今の全写真（読み書き）の許可の状態。OS の画面を出さずに読む
    func currentStatus() -> SkyLibraryAuthorization
    /// 全写真の許可を求める。呼ぶのは説明の「続ける」からだけ（4.2・4.3）。門からは呼ばない
    func requestFullAccess() async -> SkyLibraryAuthorization
}

// MARK: - PhotoKit を呼ぶ前の門

/// PhotoKit を呼ぶ前の門（4.4・4.8）
///
/// - backend（PhotoKit を呼ぶ側）は外に出さない。触れるのは callPhotoKit に渡した処理の中だけ
/// - 呼ばれるたびに許可を 1 回読み、全写真の許可のときだけ処理を呼ぶ。それ以外は処理を呼ばずに
///   SkyAlbumError.permissionInsufficient(読んだ状態) を投げる
/// - 許可を求めない（未決定のままでも、ここで OS の画面を出さない）
struct SkyPhotoKitGate<Backend: Sendable>: Sendable {
    /// 許可の口（テストでは偽物に替える）
    private let permission: any SkyLibraryPermissionProviding
    /// PhotoKit を呼ぶ側。門を通した処理にだけ渡す
    private let backend: Backend

    init(permission: any SkyLibraryPermissionProviding, backend: Backend) {
        self.permission = permission
        self.backend = backend
    }

    /// 許可を読み、全写真の許可のときだけ body に backend を渡して呼ぶ
    /// - Parameter body: PhotoKit を呼ぶ処理。全写真の許可が無ければ呼ばれない
    /// - Returns: body が返した値
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。body のエラーはそのまま
    func callPhotoKit<T>(_ body: (Backend) async throws -> T) async throws -> T {
        // 覚えておかず、呼ばれるたびに読む（許可は途中で変わりうる・4.12）
        let state = permission.currentStatus()
        guard state == .authorized else {
            // 限定アクセスもここで止める（4.8）。許可は求めない（4.4）
            throw SkyAlbumError.permissionInsufficient(state)
        }
        return try await body(backend)
    }
}

// MARK: - 画像を取り出した結果

/// 判定用の画像を取り出した結果（6.1〜6.3・D14）
///
/// - image：判定用の画像。縮小版で取れたときは isDegraded が真
/// - inCloudOnly：端末に無い。通信しないので取りにいかない（6.1・6.2）
/// - failed：取り出せなかった・許可が足りなかった（6.3・4.12）。PhotoKit の詳しい情報は持たない（14.3）
enum SkyImageFetchOutcome: Sendable {
    case image(SkyClassificationImage)
    case inCloudOnly
    case failed(SkyAlbumError)
}

// MARK: - 写真を読む操作

/// 写真ライブラリを読む操作（2.7〜2.11・5.13・6.1〜6.3・7.11・9.9・10.12・12.1・14.5）。
/// 本物は SkyPhotoLibraryAssembly.liveReader()
///
/// タスク 8.2 で足したのは scanTargets と existingIDs の 2 つ。タスク 8.3 で classificationImage と thumbnail を足した
protocol SkyPhotoLibraryReading: Sendable {
    /// スキャンの対象を、新しい順に識別子だけで返す（2.7・2.8）。何を入れるかは scope の値で決まる
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)
    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID]
    /// 渡した識別子のうち、今もライブラリにある写真だけを返す（9.9・10.12）。スキャンの範囲は掛けない
    /// （バーストの残りの写真を「消えた」にしない。非表示の写真も頼むが、非表示のアルバムの認証がオンの間〔初期設定〕は
    /// OS が返さないので、「消えた」と同じ扱いになる＝SkyScanFetchRules.existenceFetchOptions の説明）
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。空の集合に直さない
    ///   （空の集合は「全部消えた」の意味になり、記録から取り除かれてしまうため）
    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID>
    /// 渡した写真の、今の編集日時を返す（10.9・タスク21.5）。今は取れない写真と、日時の無い写真は入れない。
    /// 取り出す条件は existingIDs と同じ
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。空の結果に直さない
    ///   （空の結果は「どれも比べられない」の意味になり、全部を判定し直してしまうため）
    func modificationDates(of ids: Set<SkyPhotoID>) async throws -> [SkyPhotoID: Date]
    /// 判定用の画像を、通信せずに取り出す（6.1〜6.3・12.1・D14）。長辺は longSide に絞る。
    /// acceptsDegraded が真なら、まず高画質で頼み、端末に無いときだけ縮小版を使って印を付ける
    /// - Returns: 全写真の許可でなければ failed(permissionInsufficient(読んだ状態))。状態を落とさない
    ///   （未処理の理由を「許可が変わった」にするため。iCloud だけや読み込みの失敗に直さない）
    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome
    /// 一覧に出す縮小画像を、通信せずに取り出す（7.1・7.11・14.5）。メモリの上だけで持ち、端末に保存しない
    /// - Returns: 取り出せないとき・全写真の許可でないときは nil
    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage?
}

/// PhotoKit を呼ぶ側の、読む操作の約束。門の中でだけ呼ばれる（呼ぶのは SkyPhotoLibraryReader だけ）
protocol SkyPhotoKitReadingBackend: Sendable {
    /// スキャンの対象を取り出す（許可は門が確かめ済み）
    func fetchScanTargets(scope: SkyScanScope) -> [SkyPhotoID]
    /// 今もある写真を取り出す（許可は門が確かめ済み）
    func fetchExistingIDs(among ids: Set<SkyPhotoID>) -> Set<SkyPhotoID>
    /// 今の編集日時を取り出す（許可は門が確かめ済み・タスク21.5）
    func fetchModificationDates(of ids: Set<SkyPhotoID>) -> [SkyPhotoID: Date]
    /// 判定用の画像を取り出す（許可は門が確かめ済み）
    func fetchClassificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome
    /// 縮小画像を取り出す（許可は門が確かめ済み）
    func fetchThumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage?
}

/// 読む操作を、門（SkyPhotoKitGate）を通して呼ぶ読み手
///
/// - どの操作も、門の callPhotoKit の中でだけ PhotoKit を呼ぶ側に触れる
/// - 投げる操作（スキャンの対象・今もある写真・編集日時）は、門のエラーをそのまま投げる（nil や空の値に直さない）
/// - 投げない操作（判定用の画像・縮小画像）は、門のエラーを判定用の画像では failed（読んだ状態のまま）に、
///   縮小画像では nil に直す
struct SkyPhotoLibraryReader<Backend: SkyPhotoKitReadingBackend>: SkyPhotoLibraryReading {
    /// 門。PhotoKit を呼ぶ側は門の中にしまい込み、この型には持たない
    private let gate: SkyPhotoKitGate<Backend>

    init(permission: any SkyLibraryPermissionProviding, backend: Backend) {
        gate = SkyPhotoKitGate(permission: permission, backend: backend)
    }

    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID] {
        try await gate.callPhotoKit { backend in backend.fetchScanTargets(scope: scope) }
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        try await gate.callPhotoKit { backend in backend.fetchExistingIDs(among: ids) }
    }

    func modificationDates(of ids: Set<SkyPhotoID>) async throws -> [SkyPhotoID: Date] {
        try await gate.callPhotoKit { backend in backend.fetchModificationDates(of: ids) }
    }

    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        do {
            return try await gate.callPhotoKit { backend in
                await backend.fetchClassificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
            }
        } catch {
            // 投げるのは門だけ（許可が足りない・読んだ状態つき）。状態を付けたまま failed に入れる。
            // 本機能のエラーでないものは来ない作りだが、来たら取り出しの失敗として扱う
            return .failed((error as? SkyAlbumError) ?? .loadFailed(.other))
        }
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        // 門のエラー（許可が足りない）は「出せる縮小画像が無い」として nil にする
        try? await gate.callPhotoKit { backend in
            await backend.fetchThumbnail(for: id, pixelSize: pixelSize)
        }
    }
}

// MARK: - アルバムの操作

/// 専用アルバムの今の様子（8.3・8.13・8.16）。名前は写真アプリで変えられた今の名前（8.12）
///
/// - memberIDs は、アルバムに入っている写真の識別子（非表示の写真も頼むが、初期設定の端末では OS が返さない＝入らない）
/// - 名前は伏せない（14.6 の一覧に名前は無い）。ログに補間しないのは呼び手の決まり（設計の Monitoring の行）
struct SkyAlbumSnapshot: Equatable, Sendable {
    let id: SkyAlbumID
    let title: String
    let memberIDs: Set<SkyPhotoID>
}

/// 名前で探したアルバムの要約（8.6 で、使うか新しく作るかを選ばせるため）
///
/// - photoCount は、中身と同じ条件で取り出した数（目安の数 estimatedAssetCount は使わない）
struct SkyAlbumSummary: Equatable, Sendable {
    let id: SkyAlbumID
    let title: String
    let photoCount: Int
}

// MARK: - 変更履歴の印と書き込みの窓

/// OS の変更履歴の印（PHPersistentChangeToken を NSSecureCoding で固めたバイト・10.11）
///
/// - 写真ライブラリの状態の位置を指すだけで、写真やアルバムの識別子・名前を持たない
/// - 比べるのは固めたバイトどうし（タスク 5.2 の実機では、同じ位置の印は 2 つの比べ方で同じになった）
struct SkyChangeToken: Equatable, Sendable {
    let archived: Data
}

/// 本機能が書き込んだ前後の印と、書き込んだ写真（10.11）。段階1は記録に残すだけで、段階2の差分で使う
///
/// - before は書く直前、after は書いた直後に読んだ印
/// - ids は頼んだ写真の識別子（重なりは 1 つにする）
/// - タスク 5.2 の実機では、外すときと 1 回目のもう一度の追加で、after の後にも変更が 1 件出た
///   （窓が自分の書き込みを全部は覆わないことがある）。窓は広げず、その 1 件は窓の外の更新に数える
///   （2026-12-24 の利用者の決定。差分に畳むのは SkyChangeHistoryMerge）。判定し直すかは編集日時で絞る
///   （2026-12-27 の利用者の決定・タスク21.5・SkyAlbumRules.diffPlan）
struct SkySelfWriteWindow: Equatable, Sendable {
    let before: SkyChangeToken
    let after: SkyChangeToken
    let ids: Set<SkyPhotoID>
}

/// 変更履歴の 1 件の中の、ある種類の物（写真かアルバム）の、足された・更新された・消えた識別子（タスク 19.1）
struct SkyChangeSets<ID: Hashable & Sendable>: Equatable, Sendable {
    let inserted: Set<ID>
    let updated: Set<ID>
    let deleted: Set<ID>
}

/// 変更履歴の 1 件（PHPersistentChange を値の型に写したもの・タスク 19.1）
///
/// - token は、この件の後の印（PHPersistentChange.changeToken を固めたバイト）。書き込みの窓の端と比べる
/// - photos・albums は、その件の写真とアルバムの詳細。PhotoKit が詳細を出せなかった（changeDetails が投げた）ときは nil。
///   nil の件が 1 件でもあれば、差分は組み直せないので「履歴が使えない」にする（SkyChangeHistoryMerge）
struct SkyChangeHistoryEntry: Equatable, Sendable {
    let token: SkyChangeToken
    let photos: SkyChangeSets<SkyPhotoID>?
    let albums: SkyChangeSets<SkyAlbumID>?
}

/// 保存した印から後の、写真ライブラリの変更（10.9・10.11・10.12。タスク 19.1）
///
/// - inserted・deleted は、列の中で足された・消えた写真の全部。同じ写真が両方に出ることがある（足されて消えた・
///   消して戻した）。順番で打ち消さない。どう読むかは差分の規則（タスク 19.2）が、今あるかを見て決める
///   （消して戻した写真が変更履歴に何で出るかは、タスク 18.2 の段 2 で見るまで分からないため）
/// - updated は、判定し直す理由になる更新（書き込みの窓に覆われなかった更新）。足された写真の更新も入る
/// - updatedInsideSelfWrites は、窓に覆われた更新しか無かった写真（10.11）。updated とは重ならない
///   （窓の中と外の両方で更新された写真は、updated だけに入れる。本当の編集を落とさないため）
/// - changedAlbums は、足された・更新された・消えたアルバム（本機能の書き込みによる変更も入る）
/// - latestToken は、次に保存する印。列の最後の件の印で、列が空なら渡された印のまま
///   （読んだ後で今の印を別に読むと、その間の変更を飛ばすため）
struct SkyLibraryChanges: Equatable, Sendable {
    let inserted: Set<SkyPhotoID>
    let updated: Set<SkyPhotoID>
    let deleted: Set<SkyPhotoID>
    let changedAlbums: Set<SkyAlbumID>
    let updatedInsideSelfWrites: Set<SkyPhotoID>
    let latestToken: SkyChangeToken
}

/// 変更履歴を読む操作（10.9〜10.12・14.3）。本物は SkyPhotoLibraryAssembly.liveHistory()
///
/// タスク 8.5 で currentToken を、タスク 19.1 で changes(since:selfWrites:) を足した
protocol SkyPhotoChangeHistoryReading: Sendable {
    /// 変更履歴の今の印を読む（初回スキャンの前に記録へ残す・タスク 14.3）
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。印を読めない・固められなければ historyUnavailable
    func currentToken() async throws -> SkyChangeToken
    /// 保存した印から後の変更を読み、差分に畳む（10.9・10.11。畳み方は SkyChangeHistoryMerge）
    /// - Parameters:
    ///   - token: 保存した印。この印より後の変更を読む
    ///   - selfWrites: 本機能の書き込みの窓（記録の pendingSelfWrites）。窓の中の、窓の写真の更新を分けて返す
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。印の期限切れ・詳細なし・印を戻せない・
    ///   件の印を固められないときは historyUnavailable（全件の突き合わせへ回る・6.5）。頼み直さない
    func changes(since token: SkyChangeToken, selfWrites: [SkySelfWriteWindow]) async throws -> SkyLibraryChanges
}

/// PhotoKit を呼ぶ側の、変更履歴の今の印を読む約束。門の中でだけ呼ばれる
protocol SkyPhotoKitChangeTokenBackend: Sendable {
    /// 今の印を読んで固める（許可は門が確かめ済み）
    /// - Throws: 固められなければそのエラー（本機能の種類に直すのは SkyChangeTokenRead）
    func currentChangeToken() throws -> SkyChangeToken
}

/// PhotoKit を呼ぶ側の、印から後の変更を読む約束（タスク 19.1）。門の中でだけ呼ばれる。
/// アルバムの操作の側（SkyPhotoKitAlbumBackend）には足さない（変更履歴を読むのは読み手だけのため）
protocol SkyPhotoKitChangeHistoryBackend: SkyPhotoKitChangeTokenBackend {
    /// 印から後の変更を、PhotoKit が返した順のまま値の型に写して返す（許可は門が確かめ済み）。
    /// 件の詳細が取れなければ、その件の photos・albums を nil にする（飛ばさない）
    /// - Throws: 印を戻せない・期限切れ・件の印を固められないときはそのエラー（本機能の種類に直すのは SkyChangeHistoryRead）
    func changeHistory(since token: SkyChangeToken) throws -> [SkyChangeHistoryEntry]
}

/// 印を読むときのエラーを、本機能の historyUnavailable に直す（門の処理の中で使う。門のエラーはここに来ない）
enum SkyChangeTokenRead {
    static func read(from backend: some SkyPhotoKitChangeTokenBackend) throws -> SkyChangeToken {
        do {
            return try backend.currentChangeToken()
        } catch {
            // 詳しい情報は捨てる（14.3）。印が使えないときは、差分でなく全件の突き合わせへ回る（設計の Error Handling）
            throw SkyAlbumError.historyUnavailable
        }
    }
}

/// 印から後の変更を読むときのエラーを、本機能の historyUnavailable に直す（タスク 19.1。門の処理の中で使う）
enum SkyChangeHistoryRead {
    static func entries(
        from backend: some SkyPhotoKitChangeHistoryBackend,
        since token: SkyChangeToken
    ) throws -> [SkyChangeHistoryEntry] {
        do {
            return try backend.changeHistory(since: token)
        } catch {
            // 期限切れ（PHPhotosError 3105）・詳細なし（3210）・印を戻せない・件の印を固められない。
            // 詳しい情報は捨てる（14.3）。全件の突き合わせへ回る（6.5）
            throw SkyAlbumError.historyUnavailable
        }
    }
}

/// 変更履歴の列を、差分（SkyLibraryChanges）に畳む規則（10.9・10.11。タスク 19.1）。写真ライブラリに触れない
///
/// - 詳細の無い件が 1 件でもあれば、全体を historyUnavailable にする（黙って飛ばさない。全件の突き合わせへ回す・6.5）
/// - 書き込みの窓が覆うのは、直前の印の件の次の件から、直後の印の件までで、窓の写真の更新だけ（10.11）。
///   直前の印が渡された印と同じなら、列の最初の件から覆う。直後の印の件より後の件は覆わない
///   （タスク 5.2 の実機で、直後の印の後にも変更が 1 件出た。窓は広げない・2026-12-24 の利用者の決定。
///   窓の外に出た更新は、判定し直す前に編集日時で絞る・2026-12-27 の利用者の決定・タスク21.5）
/// - 窓の端（直前の印・直後の印）が列に見つからない窓は使わない。前後が同じ印の窓（何も書かなかった）は何も覆わない。
///   迷う端は判定し直す側に倒す（見逃すと 10.9 を破り、余分な 1 回の判定し直しは 10.10 で状態を変えないため）
/// - 窓の中と外の両方で更新された写真は、updated だけに入れる
/// - 足された・消えた写真は、順番で打ち消さずにそのまま返す（SkyLibraryChanges の説明）
enum SkyChangeHistoryMerge {
    /// 列を差分に畳む
    /// - Parameters:
    ///   - entries: 印から後の変更（PhotoKit が返した順）
    ///   - token: 読み始めた印（窓の直前の印と比べる・列が空のときの latestToken）
    ///   - selfWrites: 本機能の書き込みの窓
    /// - Throws: 詳細の無い件があれば historyUnavailable
    static func changes(
        _ entries: [SkyChangeHistoryEntry],
        since token: SkyChangeToken,
        selfWrites: [SkySelfWriteWindow]
    ) throws -> SkyLibraryChanges {
        // 件の位置ごとに、窓が覆う写真（窓の写真の更新だけを覆う）
        let covered = coveredPhotos(in: entries, since: token, selfWrites: selfWrites)
        var inserted: Set<SkyPhotoID> = []
        var updated: Set<SkyPhotoID> = []
        var inside: Set<SkyPhotoID> = []
        var deleted: Set<SkyPhotoID> = []
        var albums: Set<SkyAlbumID> = []
        for (position, entry) in entries.enumerated() {
            // 詳細の無い件が 1 件でもあれば、差分は組み直せない。黙って飛ばさず、全件の突き合わせへ回す（6.5）
            guard let photos = entry.photos, let albumSets = entry.albums else {
                throw SkyAlbumError.historyUnavailable
            }
            // 足された・消えたは、順番で打ち消さずにそのまま集める（読み方は差分の規則・タスク 19.2）
            inserted.formUnion(photos.inserted)
            deleted.formUnion(photos.deleted)
            // 窓に覆われた更新は窓の中の側へ、覆われなかった更新は判定し直す側へ分ける（10.11）
            let shield = covered[position] ?? []
            updated.formUnion(photos.updated.subtracting(shield))
            inside.formUnion(photos.updated.intersection(shield))
            // アルバムは、足された・更新された・消えたの全部（本機能の書き込みによる変更も入る）
            albums.formUnion(albumSets.inserted.union(albumSets.updated).union(albumSets.deleted))
        }
        return SkyLibraryChanges(
            inserted: inserted,
            updated: updated,
            deleted: deleted,
            changedAlbums: albums,
            // 窓の中と外の両方で更新された写真は updated だけに入れる（本当の編集を落とさないため）
            updatedInsideSelfWrites: inside.subtracting(updated),
            // 次に保存する印は列の最後の件の印。列が空なら渡された印のまま（今の印を別に読まない）
            latestToken: entries.last?.token ?? token
        )
    }

    /// 窓ごとに覆う件の位置を決め、位置ごとに覆う写真（窓の写真）を集める
    ///
    /// - 覆うのは、直前の印の件の次の件から、直後の印の件まで。直前の印が渡された印と同じなら列の最初の件から
    /// - 直前の印・直後の印のどちらかが列に見つからない窓は使わない（迷う端は判定し直す側に倒す）
    /// - 直後の印は、覆い始める件から後ろだけで探す。前後が同じ印の窓は、ここで見つからずに何も覆わない
    /// - 返す辞書の鍵は、元の列（entries）の位置
    private static func coveredPhotos(
        in entries: [SkyChangeHistoryEntry],
        since token: SkyChangeToken,
        selfWrites: [SkySelfWriteWindow]
    ) -> [Int: Set<SkyPhotoID>] {
        var covered: [Int: Set<SkyPhotoID>] = [:]
        for window in selfWrites {
            let first: Int
            if window.before == token {
                first = 0
            } else if let position = entries.firstIndex(where: { $0.token == window.before }) {
                first = position + 1
            } else {
                continue
            }
            // entries[first...] の firstIndex は、元の列の位置を返す（付け直さない）
            guard let last = entries[first...].firstIndex(where: { $0.token == window.after }), first <= last else {
                continue
            }
            for position in first ... last {
                covered[position, default: []].formUnion(window.ids)
            }
        }
        return covered
    }
}

/// 変更履歴を、門（SkyPhotoKitGate）を通して読む側
///
/// - 門のエラーはそのまま投げる（historyUnavailable に直さない。許可が変わったことが分からなくなるため）
/// - 印から後の変更（タスク 19.1）は、門の処理の中で 1 回だけ読み、SkyChangeHistoryMerge で畳む。頼み直さない
struct SkyPhotoChangeHistoryReader<Backend: SkyPhotoKitChangeHistoryBackend>: SkyPhotoChangeHistoryReading {
    /// 門。PhotoKit を呼ぶ側は門の中にしまい込み、この型には持たない
    private let gate: SkyPhotoKitGate<Backend>

    init(permission: any SkyLibraryPermissionProviding, backend: Backend) {
        gate = SkyPhotoKitGate(permission: permission, backend: backend)
    }

    func currentToken() async throws -> SkyChangeToken {
        try await gate.callPhotoKit { backend in try SkyChangeTokenRead.read(from: backend) }
    }

    func changes(since token: SkyChangeToken, selfWrites: [SkySelfWriteWindow]) async throws -> SkyLibraryChanges {
        // 門の中で 1 回だけ読み、そのまま畳む（頼み直さない）。門のエラー（許可）はそのまま投げる
        try await gate.callPhotoKit { backend in
            let entries = try SkyChangeHistoryRead.entries(from: backend, since: token)
            return try SkyChangeHistoryMerge.changes(entries, since: token, selfWrites: selfWrites)
        }
    }
}

// MARK: - 専用アルバムの操作の約束

/// 専用アルバムの操作（8.1・8.3〜8.7・8.14〜8.16・8.21・9.2〜9.4・10.11）。本物は SkyPhotoLibraryAssembly.liveAlbums()
///
/// タスク 8.4 で足したのは album・albums・createAlbum の 3 つ。タスク 8.5 で add・remove を足した。
/// - フォルダを作る操作・ほかのアルバムの名前や中身を変える操作・アルバムを消す操作・写真を消す操作を持たない
///   （8.5・8.21・9.4）。加える・外すは、渡された ID の通常のアルバムの中身だけを変える
/// - 名前で探す操作は、アルバム ID が無いときに同じ名前を見つけるためだけに使う（8.6）。
///   名前の一致だけで使うかは呼び手（出口）の決まりで、ここでは使わない（8.4）
protocol SkyAlbumAccessing: Sendable {
    /// アルバム ID で専用アルバムを読む（8.3・8.7）
    /// - Returns: 全写真の許可があって、その ID の通常のアルバムがライブラリに無いときだけ nil（8.8）
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。nil に直さない
    ///   （nil は「消えた」の意味になり、消えたことの表示と作り直しへ進んでしまうため）
    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot?
    /// 名前が同じ通常のアルバムを探す（8.6・8.7）。取り出した順のまま返す
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。空の配列に直さない
    ///   （空の配列は「同じ名前が無い」の意味になり、作る側へ進んでしまうため）
    func albums(titled title: String) async throws -> [SkyAlbumSummary]
    /// 通常のアルバムを 1 つ作り、仮の印から取り出したアルバム ID を返す（8.1）。写真は加えない
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。作れなければ createFailed(種類)
    func createAlbum(titled title: String) async throws -> SkyAlbumID
    /// 写真を 1 回の変更で専用アルバムに加え、書く直前と直後の変更履歴の印を返す（8.14〜8.16・10.11）
    ///
    /// - 成功なら全部が加わり、失敗なら何も加わらない。写真を複製せず、写真そのものとほかのアルバムを変えない
    /// - 渡した写真が 1 枚でもライブラリに無ければ、書かずに addFailed(other)（一部だけ加えない）
    /// - 空の配列なら書かず、前後の印だけを読んで返す
    /// - Throws: 全写真の許可でなければ permissionInsufficient(読んだ状態)。その ID の通常のアルバムが無ければ
    ///   albumMissing。書けなければ addFailed(種類)（断られた・空き容量の不足も種類で分かる・8.17〜8.19）。
    ///   印を読めなければ historyUnavailable（直後の印のときは、書けた後のことがある）
    func add(_ ids: [SkyPhotoID], to album: SkyAlbumID) async throws -> SkySelfWriteWindow
    /// 写真を 1 回の変更で専用アルバムから外し、書く直前と直後の変更履歴の印を返す（9.2・9.3・10.11）
    ///
    /// - 外すだけで、写真ライブラリからは消さない
    /// - ライブラリにもう無い写真は、もう外れているものとして扱い、ある写真だけを外す（全部無ければ書かない）
    /// - Throws: add と同じ。書けなければ removeFailed(種類)
    func remove(_ ids: [SkyPhotoID], from album: SkyAlbumID) async throws -> SkySelfWriteWindow
}

/// 加える・外すを、PhotoKit を呼ぶ側が試みた結果（PhotoKit のエラーは投げる）
enum SkyAlbumWriteAttempt: Equatable, Sendable {
    /// 書いた（書くものが無かったときも含む）
    case completed
    /// 書かなかった（理由つき）
    case refused(SkyAlbumWriteRefusal)
}

/// 加える・外すを書かなかった理由
enum SkyAlbumWriteRefusal: Equatable, Sendable {
    /// その ID の通常のアルバムがライブラリに無い（8.8）
    case albumMissing
    /// アルバムがその変更を許さない（許さない変更を頼むと例外になる・PHAssetCollectionChangeRequest.h）
    case notEditable
    /// 加える写真の一部がライブラリに無い（一部だけ加えない）
    case photosMissing
}

/// PhotoKit を呼ぶ側の、アルバムの操作の約束。門の中でだけ呼ばれる（呼ぶのは SkyAlbumAccessor だけ）
protocol SkyPhotoKitAlbumBackend: SkyPhotoKitChangeTokenBackend {
    /// ID でアルバムを読む（許可は門が確かめ済み）
    func fetchAlbum(id: SkyAlbumID) -> SkyAlbumSnapshot?
    /// 名前が同じ通常のアルバムを探す（許可は門が確かめ済み）
    func fetchAlbums(titled title: String) -> [SkyAlbumSummary]
    /// 1 回の変更でアルバムを作り、仮の印の識別子をそのまま返す（許可は門が確かめ済み）
    /// - Returns: 変更の処理が印を残さなかったら nil
    /// - Throws: PhotoKit のエラーをそのまま（本機能の種類に直すのは SkyAlbumAccessor）
    func performAlbumCreation(titled title: String) async throws -> String?
    /// 1 回の変更で、写真をアルバムに加える（許可は門が確かめ済み・印は読まない）
    /// - Throws: PhotoKit のエラーをそのまま（本機能の種類に直すのは SkyAlbumAccessor）
    func performAddition(_ ids: [SkyPhotoID], to album: SkyAlbumID) async throws -> SkyAlbumWriteAttempt
    /// 1 回の変更で、写真をアルバムから外す（許可は門が確かめ済み・印は読まない）
    /// - Throws: PhotoKit のエラーをそのまま（本機能の種類に直すのは SkyAlbumAccessor）
    func performRemoval(_ ids: [SkyPhotoID], from album: SkyAlbumID) async throws -> SkyAlbumWriteAttempt
}

/// アルバムの操作を、門（SkyPhotoKitGate）を通して呼ぶ側
///
/// - どの操作も、門の callPhotoKit の中でだけ PhotoKit を呼ぶ側に触れる
/// - 門のエラーはそのまま投げる（nil・空の配列・createFailed・addFailed・removeFailed に直さない）
/// - 作るときの PhotoKit のエラーは、門の処理の中で createFailed(種類) に直す（門のエラーを包まないため）。
///   仮の印が無い・空なら createFailed(other)。頼み直さない（2 つ目のアルバムを作らないため）
/// - 加える・外すは、1 回の門の中で「直前の印 → 書く → 直後の印」の順に呼ぶ（許可を読むのは 1 回）。
///   PhotoKit のエラーは addFailed(種類)・removeFailed(種類) に直す。頼み直さない（断られたら自動でやり直さない・8.19）
struct SkyAlbumAccessor<Backend: SkyPhotoKitAlbumBackend>: SkyAlbumAccessing {
    /// 門。PhotoKit を呼ぶ側は門の中にしまい込み、この型には持たない
    private let gate: SkyPhotoKitGate<Backend>

    init(permission: any SkyLibraryPermissionProviding, backend: Backend) {
        gate = SkyPhotoKitGate(permission: permission, backend: backend)
    }

    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        try await gate.callPhotoKit { backend in backend.fetchAlbum(id: id) }
    }

    func albums(titled title: String) async throws -> [SkyAlbumSummary] {
        try await gate.callPhotoKit { backend in backend.fetchAlbums(titled: title) }
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        try await gate.callPhotoKit { backend in
            let placeholder: String?
            do {
                placeholder = try await backend.performAlbumCreation(titled: title)
            } catch {
                // PhotoKit のエラーは種類だけにする（14.3）。ここは門を通った後なので、門のエラーは来ない
                throw SkyAlbumError.createFailed(SkyPhotoKitFailure(error))
            }
            guard let raw = placeholder, !raw.isEmpty else {
                throw SkyAlbumError.createFailed(.other)
            }
            return SkyAlbumID(rawValue: raw)
        }
    }

    func add(_ ids: [SkyPhotoID], to album: SkyAlbumID) async throws -> SkySelfWriteWindow {
        try await gate.callPhotoKit { backend in
            try await Self.write(ids, backend: backend, failed: SkyAlbumError.addFailed) {
                try await backend.performAddition(ids, to: album)
            }
        }
    }

    func remove(_ ids: [SkyPhotoID], from album: SkyAlbumID) async throws -> SkySelfWriteWindow {
        try await gate.callPhotoKit { backend in
            try await Self.write(ids, backend: backend, failed: SkyAlbumError.removeFailed) {
                try await backend.performRemoval(ids, from: album)
            }
        }
    }

    /// 門の処理の中で、直前の印 → 書く → 直後の印の順に呼び、書き込みの窓を返す（10.11）
    /// - 直前の印を読めなければ書かない（historyUnavailable）
    /// - 書けなかったら直後の印は読まない
    /// - Parameters:
    ///   - failed: PhotoKit のエラーの種類から、本機能のエラーを作る（加えるは addFailed・外すは removeFailed）
    ///   - perform: 1 回だけ書く。頼み直さない
    private static func write(
        _ ids: [SkyPhotoID],
        backend: Backend,
        failed: (SkyPhotoKitFailure) -> SkyAlbumError,
        perform: () async throws -> SkyAlbumWriteAttempt
    ) async throws -> SkySelfWriteWindow {
        let before = try SkyChangeTokenRead.read(from: backend)
        let attempt: SkyAlbumWriteAttempt
        do {
            attempt = try await perform()
        } catch {
            // PhotoKit のエラーは種類だけにする（14.3）。ここは門を通った後なので、門のエラーは来ない
            throw failed(SkyPhotoKitFailure(error))
        }
        switch attempt {
        case .completed:
            break
        case .refused(.albumMissing):
            // 消えたことの表示と、自動追加を止める側へ回す（8.8）
            throw SkyAlbumError.albumMissing
        case .refused(.notEditable), .refused(.photosMissing):
            throw failed(.other)
        }
        let after = try SkyChangeTokenRead.read(from: backend)
        return SkySelfWriteWindow(before: before, after: after, ids: Set(ids))
    }
}
