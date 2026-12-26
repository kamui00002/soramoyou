//
//  CommentViewModel.swift
//  Soramoyou
//
//  コメント一覧取得・投稿・削除のViewModel
//

import FirebaseFirestore
import Foundation

/// コメントセクションのViewModel
@MainActor
class CommentViewModel: ObservableObject {
    @Published var comments: [Comment] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var isSending = false
    @Published var errorMessage: String?
    @Published var hasMoreComments = true
    /// 最初のページの読み込みを一度でも終えたか ⭐️
    /// 画面を開いてから読み込みが始まるまでの一瞬に「まだコメントはありません」が出ないよう、
    /// 終わるまでは読み込み中として扱うために使う
    @Published private(set) var hasFinishedInitialLoad = false
    /// 最初のページの読み込みに失敗した種類（nil＝失敗していない）⭐️
    /// 失敗したときは「まだコメントはありません」ではなく、失敗した旨と「再読み込み」ボタンを出す
    @Published private(set) var loadError: LoadErrorType?

    /// コメントを送れた・消せたときに呼ぶ口（件数の増減。送れたら +1・消せたら −1）⭐️（sky-gaze 6.3・design.md「変えるファイル」）
    ///
    /// 「空を仰ぐ」のコメントのシートが、後ろの重ね表示のボタンの件数を変えるために使う。
    /// 失敗したとき（ログインしていない・文字数の外・通信の失敗）は呼ばない（件数は変わっていないため）。
    /// 既定は nil（ホーム・ギャラリーの詳細画面は渡さないので、今までの動きは変わらない）。
    /// @Published にしないのは、画面に出す値ではなく、知らせの行き先だから。
    var onCountChanged: ((Int) -> Void)?

    private let firestoreService: FirestoreServiceProtocol
    private let authService: AuthServiceProtocol
    private var lastDocument: DocumentSnapshot?
    private let pageSize = 20
    /// 計測の送り先（テストでは記録用の関数を渡す）
    private let sendAnalytics: GrowthAnalytics.Sender
    /// 投稿詳細の計測（post_detail_load_failed / post_detail_reload_tapped）を送るか ⭐️
    /// このモデルは「空を仰ぐ」のコメントのシートでも使うので、投稿詳細の画面（HomeView の PostDetailView・
    /// GalleryDetailView）だけが true を渡す。既定は false（ほかの画面の失敗を投稿詳細として数えない）。
    private let reportsPostDetailAnalytics: Bool

    init(firestoreService: FirestoreServiceProtocol = FirestoreService(),
         authService: AuthServiceProtocol = AuthService(),
         reportsPostDetailAnalytics: Bool = false,
         sendAnalytics: @escaping GrowthAnalytics.Sender = GrowthAnalytics.defaultSender)
    {
        self.firestoreService = firestoreService
        self.authService = authService
        self.reportsPostDetailAnalytics = reportsPostDetailAnalytics
        self.sendAnalytics = sendAnalytics
    }

    /// コメント一覧を取得（初回読み込み）
    func fetchComments(postId: String) async {
        isLoading = true
        errorMessage = nil
        loadError = nil
        comments = []
        lastDocument = nil
        hasMoreComments = true

        do {
            let result = try await firestoreService.fetchComments(
                postId: postId,
                limit: pageSize,
                lastDocument: nil
            )
            comments = result.comments
            lastDocument = result.lastDocument
            // 「続きがあるか」はサービスが読んだ件数で判定した値を使う。
            // 変換できた件数（result.comments.count）で判定すると、壊れたコメントを
            // 1 件スキップしただけで最後のページと誤判定し、古いコメントに辿り着けなくなる。
            hasMoreComments = result.hasMore
        } catch {
            ErrorHandler.logError(error, context: "CommentViewModel.fetchComments")
            errorMessage = error.userFriendlyMessage
            // 失敗の種類を覚える（画面に「再読み込み」を出すため）。取り消しは数えない ⭐️
            if let errorType = LoadErrorType.classify(error) {
                loadError = errorType
                // 投稿詳細の画面のときだけ、種類を計測に送る（エラー文は送らない）
                if reportsPostDetailAnalytics {
                    GrowthAnalytics.logPostDetailLoadFailed(target: .comments, errorType: errorType, send: sendAnalytics)
                }
            }
        }

        isLoading = false
        hasFinishedInitialLoad = true
    }

    /// 「再読み込み」ボタンからコメントを読み込み直す（押した回数も計測に送る）⭐️
    /// - Parameter postId: 投稿ID
    func reload(postId: String) async {
        // 読み込み中に何度も押されても、重ねて読みに行かない
        guard !isLoading else { return }
        if reportsPostDetailAnalytics {
            GrowthAnalytics.logPostDetailReloadTapped(target: .comments, send: sendAnalytics)
        }
        await fetchComments(postId: postId)
    }

    /// 次のページのコメントを取得
    func loadMoreComments(postId: String) async {
        guard !isLoadingMore, hasMoreComments else { return }

        isLoadingMore = true

        do {
            let result = try await firestoreService.fetchComments(
                postId: postId,
                limit: pageSize,
                lastDocument: lastDocument
            )
            comments.append(contentsOf: result.comments)
            // ページ丸ごと壊れていて 0 件でも、読んだ位置まではカーソルを進める
            if let nextDocument = result.lastDocument {
                lastDocument = nextDocument
            }
            hasMoreComments = result.hasMore
        } catch {
            ErrorHandler.logError(error, context: "CommentViewModel.loadMoreComments")
            errorMessage = error.userFriendlyMessage
        }

        isLoadingMore = false
    }

    /// コメントを投稿
    /// - Returns: 成功時は true
    func addComment(postId: String, content: String) async -> Bool {
        guard let userId = authService.currentUser()?.id else {
            errorMessage = "ログインが必要です"
            return false
        }

        guard !content.isEmpty, content.count <= 500 else {
            errorMessage = "コメントは1〜500文字で入力してください"
            return false
        }

        isSending = true
        errorMessage = nil

        // 投稿者の表示名・写真を Firestore プロフィールから取得して非正規化保存する。
        // 注意: Firebase Auth プロフィールには表示名/写真が同期されていないため
        //       authService.currentUser() ではなく users コレクションを参照する。
        //       取得失敗（匿名・プロフィール未作成・通信エラー）でもコメント投稿は止めない（best-effort）。
        let profile = try? await firestoreService.fetchUser(userId: userId)

        do {
            let comment = try await firestoreService.addComment(
                postId: postId,
                userId: userId,
                content: content,
                authorName: profile?.displayName,
                authorPhotoURL: profile?.photoURL
            )
            // 新しいコメントを先頭に追加（降順表示のため）
            comments.insert(comment, at: 0)
            isSending = false
            // 件数の知らせ（+1）。一覧に入れた後に呼ぶ（失敗の道では呼ばない）
            onCountChanged?(1)
            return true
        } catch {
            ErrorHandler.logError(error, context: "CommentViewModel.addComment", userId: userId)
            errorMessage = error.userFriendlyMessage
            isSending = false
            return false
        }
    }

    /// コメントを削除
    func deleteComment(_ comment: Comment) async {
        guard let userId = authService.currentUser()?.id else { return }

        do {
            try await firestoreService.deleteComment(
                commentId: comment.id,
                postId: comment.postId,
                userId: userId
            )
            comments.removeAll { $0.id == comment.id }
            // 件数の知らせ（−1）。一覧から抜いた後に呼ぶ（失敗の道では呼ばない）
            onCountChanged?(-1)
        } catch {
            ErrorHandler.logError(error, context: "CommentViewModel.deleteComment", userId: userId)
            errorMessage = error.userFriendlyMessage
        }
    }

    /// 自分のコメントかどうかを判定
    func isOwnComment(_ comment: Comment) -> Bool {
        guard let userId = authService.currentUser()?.id else { return false }
        return comment.userId == userId
    }

    /// 投稿者かどうかを判定（モデレーション用）
    func isPostOwner(postUserId: String) -> Bool {
        guard let userId = authService.currentUser()?.id else { return false }
        return postUserId == userId
    }
}
