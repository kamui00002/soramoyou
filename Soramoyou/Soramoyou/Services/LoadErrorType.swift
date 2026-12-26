//
//  LoadErrorType.swift
//  Soramoyou
//
//  読み込みエラーを、計測に送れる少数の種類に分ける ⭐️
//
//  エラー文そのもの（localizedDescription）は送らない。サーバーやライブラリの文に、
//  利用者の ID やパスなどが混ざることがあるため。送るのはここで決めた種類の名前だけ。
//

import FirebaseFirestore
import Foundation

/// 読み込みエラーの種類（PostHog の `error_type` に入れる値）
enum LoadErrorType: String, CaseIterable {
    /// 電波が無い・つながらない・サーバーに届かない
    case network
    /// 時間切れ
    case timeout
    /// 読みたいものが無い（消された投稿・公開プロフィールが無い古いアカウントなど）
    case notFound = "not_found"
    /// それ以外（権限・壊れたデータ・不明）
    case unknown

    /// 再読み込みで直る見込みがあるか（無いもの＝not_found には再読み込みボタンを出さない）
    var isRetryable: Bool {
        self != .notFound
    }

    /// エラーを種類に分ける
    /// - Parameter error: 起きたエラー
    /// - Returns: 種類。画面を閉じたなどで取り消されたときは nil（エラーとして数えない）
    static func classify(_ error: Error) -> LoadErrorType? {
        if error is CancellationError { return nil }

        // アプリのサービスが包んだエラーは、中身を見る
        if let serviceError = error as? FirestoreServiceError {
            switch serviceError {
            case .notFound:
                return .notFound
            case let .createFailed(inner), let .fetchFailed(inner), let .updateFailed(inner),
                 let .deleteFailed(inner), let .searchFailed(inner):
                return classify(inner)
            case .unauthorized:
                return .unknown
            }
        }

        let nsError = error as NSError
        if isCancellation(domain: nsError.domain, code: nsError.code) { return nil }
        if let type = classify(domain: nsError.domain, code: nsError.code) {
            return type
        }
        // 下に元のエラーを抱えていれば、そちらで決める（1 段だけ）
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError,
           let type = classify(domain: underlying.domain, code: underlying.code)
        {
            return type
        }
        return .unknown
    }

    /// 取り消し（画面を閉じた等）か
    static func isCancellation(domain: String, code: Int) -> Bool {
        (domain == NSURLErrorDomain && code == NSURLErrorCancelled)
            || (domain == FirestoreErrorDomain && code == FirestoreErrorCode.cancelled.rawValue)
    }

    /// エラーの domain と code から種類を決める（知らない domain なら nil）
    static func classify(domain: String, code: Int) -> LoadErrorType? {
        switch domain {
        case NSURLErrorDomain:
            return code == NSURLErrorTimedOut ? .timeout : .network
        case FirestoreErrorDomain:
            switch code {
            case FirestoreErrorCode.deadlineExceeded.rawValue: return .timeout
            case FirestoreErrorCode.unavailable.rawValue: return .network
            case FirestoreErrorCode.notFound.rawValue: return .notFound
            default: return .unknown
            }
        default:
            return nil
        }
    }
}
