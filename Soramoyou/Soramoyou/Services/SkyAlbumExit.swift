//
//  SkyAlbumExit.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの出口（専用アルバムへ渡す部分）（Kiro sky-photo-auto-album タスク12.1・設計の「出口」の節）
//
//  タスク12.1 で作ったのは、専用アルバムの準備（prepare）と、同じ名前のアルバムがあるときの選んだ結果の受け方（resolve）の 2 つ。
//  写真を渡す口（SkyCandidateExit への準拠・deliver・SkyDeliveryMode・SkyDeliveryResult）はタスク12.2 で、
//  消えた後の作り直し（recreate）はタスク12.3 で足す。
//
//  - 専用アルバムは、端末の記録に残したアルバム ID だけで見分ける。名前の一致だけで使わない（要件8.4）
//  - prepare は読むだけで、アルバムを作らず、記録も書かない。作って ID を記録に残すのは、
//    利用者が初めて追加を確定したときの resolve(.createNew) だけ（要件8.1 の「初めて追加を確定したとき」）。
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

// MARK: - 出口（専用アルバム）

/// 専用アルバムの出口（設計の PhotosAlbumExit）
///
/// タスク12.1 では、準備（prepare）と選んだ結果の受け方（resolve）だけを持つ。
///
/// - 受け取るのは、アルバムの口・記録の口・決まった名前（設定の albumTitle）の 3 つ。状態は持たない
/// - 門（アルバムの口）と記録のエラーは、そのまま返す。missing・needsCreation・createFailed に直さない
/// - 本機能のエラーでないもの（取り消し）は cancelled に写す
final class PhotosAlbumExit: Sendable {
    // MARK: - Properties

    /// アルバムの口（ID で読む・名前で探す・作る）
    private let albums: any SkyAlbumAccessing
    /// 端末の記録の口（アルバム ID を読む・書く）
    private let store: any SkyAlbumRecordStoring
    /// 専用アルバムの決まった名前（設定の albumTitle・要件8.2）
    private let title: String

    // MARK: - Init

    /// - Parameters:
    ///   - albums: アルバムの口（本物は SkyPhotoLibraryAssembly.liveAlbums()。テストでは偽物に替える）
    ///   - store: 端末の記録の口
    ///   - title: 専用アルバムの決まった名前（設定の albumTitle）
    init(albums: any SkyAlbumAccessing, store: any SkyAlbumRecordStoring, title: String) {
        self.albums = albums
        self.store = store
        self.title = title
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
    ///   作れたが記録に書けなかったときは、書けなかったエラーを投げる（作ったアルバムは残る。消す口が無い・要件9.4）
    func resolve(_ choice: SkyAlbumChoice) async throws -> SkyAlbumSnapshot {
        do {
            return try await resolveFeature(choice)
        } catch {
            throw Self.featureError(error)
        }
    }

    // MARK: - Private Methods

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

    /// 本機能のエラーはそのまま、それ以外（取り消し）は cancelled にする（中身は捨てる・要件14.3）
    private static func featureError(_ error: Error) -> SkyAlbumError {
        (error as? SkyAlbumError) ?? .cancelled
    }
}
