// ⭐️ ReEditLaunch.swift
// 投稿の「再編集」エディタ起動ペイロード（共通）
//
//  Created on 2026-06-09.
//
//  再編集は元画像(originalImages)を order 順に DL し終えてから EditView を全画面提示する。
//  fullScreenCover(item:) で「画像が確実に揃ってから」View を構築するための Identifiable な箱。
//  ギャラリー詳細(GalleryDetailView)と、ホーム/プロフィール/検索が共有する投稿詳細(PostDetailView)
//  の双方から使う（同じ起動ロジックを 1 つの型で揃え、二重定義を避ける）。
//

import SwiftUI

/// 再編集エディタ起動ペイロード。元画像のダウンロード完了後にセットして提示する。
struct ReEditLaunchPayload: Identifiable {
    let id = UUID()
    /// 上書き更新対象の元投稿（userId / attachedRecipe / 編集 seed の供給元）
    let post: Post
    /// 元画像（originalImages を order 順に DL したもの）
    let images: [UIImage]

    /// この投稿から再編集 seed（PostEditingContext）を生成する。
    var editingContext: PostEditingContext { PostEditingContext(post: post) }
}

/// 再編集を始める前の支度に失敗したときの理由。
enum ReEditPreparationError: Error, Equatable {
    /// 投稿を読み直せなかった（通信の失敗・消された投稿など）
    case postUnavailable
    /// 読み直した投稿に、読める元画像が無い
    case noOriginals
    /// 元画像の読み込みに失敗した（0 枚だったときも含む）
    case downloadFailed

    /// 画面に出す文。元画像の 2 つは、この型を作る前に詳細画面が出していた文と同じ
    var message: String {
        switch self {
        case .postUnavailable: "投稿を読み込めませんでした"
        case .noOriginals: "元画像が見つかりませんでした"
        case .downloadFailed: "元画像の読み込みに失敗しました"
        }
    }
}

/// 再編集を始める前の支度（投稿を読み直す → 元画像を読む → 起動ペイロードを作る）。
///
/// 画面に出している投稿ではなく、**読み直した投稿**から控え（PostEditingContext）を作る。
/// ギャラリーの詳細は表示中の投稿を取り直さず、ホームの詳細も保存の後に非同期で取り直すだけなので、
/// 表示中の投稿は 1 回目の再編集の保存の前の値のことがある。それで控えを作ると、2 回目の保存で
/// 保存した内容を古い値で上書きしてしまう（公開範囲を変えた後だと、1 回目に移して消した元画像を指したまま書き、
/// 1 回目に上げた画像も消えずに残る）。
/// ホームとギャラリーの両方から使う。元画像の読み方だけは画面ごとに違うので、関数で受け取る。
enum ReEditPreparation {
    /// - Parameters:
    ///   - shown: 詳細画面に出している投稿（読み直す投稿の ID にだけ使う）
    ///   - fetchLatest: 投稿を読み直す。読めなければ nil。
    ///     ⚠️ 今の読み直し（`FirestoreService.fetchPost` の `getDocument()`）は、通信が無いと端末のキャッシュを返すことがある。
    ///     そのときは別の端末での変更を拾えない（サーバーから読むよう変えるのは別の PR で判断する）
    ///   - downloadOriginals: 読み直した投稿の元画像（order の順）を読む。読める元画像が 1 枚も無いときは nil を返す
    /// - Returns: 起動ペイロード。失敗したら理由（このときは編集画面を開かない）
    @MainActor
    static func prepare(
        shown: Post,
        fetchLatest: (String) async -> Post?,
        downloadOriginals: ([ImageInfo]) async throws -> [UIImage]?
    ) async -> Result<ReEditLaunchPayload, ReEditPreparationError> {
        guard let latest = await fetchLatest(shown.id) else {
            return .failure(.postUnavailable)
        }
        let infos = (latest.originalImages ?? []).sorted { $0.order < $1.order }
        guard !infos.isEmpty else {
            return .failure(.noOriginals)
        }
        do {
            guard let images = try await downloadOriginals(infos) else {
                return .failure(.noOriginals)
            }
            guard !images.isEmpty else {
                return .failure(.downloadFailed)
            }
            return .success(ReEditLaunchPayload(post: latest, images: images))
        } catch {
            return .failure(.downloadFailed)
        }
    }
}
