//
//  SkyGazePhotoPaging.swift
//  Soramoyou
//
//  「空を仰ぐ」の、写真が複数枚ある投稿の決まり（純関数）と、何枚目かのドット ⭐️（sky-gaze 5.3）
//
//  2 つに分ける。
//  - 決まり（`SkyGazePhotoPaging`・純関数）: 横めくりにするか／どの枚目を読むか／何枚目かの読み上げの文／ある枚目の写真の読み方
//  - ドット（`SkyGazePhotoDots`）: ●○○ の表示。大きさ・間隔・透明度の数字は `SkyGazePhotoDotsMetrics` の 1 か所
//
//  利用者が決めたこと（5.3）:
//  - 何枚目かはドット ●○○。2 枚以上のときだけ出す（1 枚の投稿には出さない）。1 投稿は最大 10 枚なので、丸は 10 個まで
//  - 写真は、見ている写真と左右の隣だけ読む（開いたら全部読む、にはしない）
//  - VoiceOver は「3 枚中 1 枚目」と読むだけ（写真を送る読み上げ用の操作は 6.6 で作る）
//
//  本番の画面でも使うので `#if DEBUG` では包まない。
//

import SwiftUI

// MARK: - 複数枚の投稿の決まり

/// 写真が複数枚ある投稿の決まり ⭐️（純関数だけ。状態を持たない）
enum SkyGazePhotoPaging {
    // MARK: - Constants

    /// 横めくりと何枚目かのドットを使う、写真の数の下限（2 枚以上。1 枚の投稿には出さない。利用者の決定）
    static let minimumPhotoCount = 2
    /// 読む写真の、今の枚目からの離れ方の上限（1＝今の枚目と左右の隣だけ。利用者の決定）
    static let loadDistance = 1

    // MARK: - Public Methods

    /// 横めくりと何枚目かのドットを使う投稿か（写真が 2 枚以上か）
    /// - Parameter photoCount: 投稿の写真の数
    /// - Returns: 使うなら true
    static func isPaged(photoCount: Int) -> Bool {
        photoCount >= minimumPhotoCount
    }

    /// その枚目の写真を読むか（今の枚目との差が `loadDistance` 以下なら読む）
    ///
    /// false の枚目は、余白の色だけを見せて `KFImage` を画面の木に置かない（置くと、隠れたページでも読み始めうるため）。
    /// 今の枚目が写真の範囲の外なら、端に寄せてから比べる（写真の数が減った直後の備え）。
    /// - Parameters:
    ///   - index: 調べる枚目（0 始まり）
    ///   - currentIndex: 今の枚目（0 始まり）
    ///   - count: 写真の数
    /// - Returns: 読むなら true（`index` が写真の範囲の外・写真が無いなら false）
    static func shouldLoad(index: Int, currentIndex: Int, count: Int) -> Bool {
        guard count > 0, (0 ..< count).contains(index) else { return false }
        return abs(index - clampedIndex(currentIndex, count: count)) <= loadDistance
    }

    /// 何枚目かの読み上げの文（「3 枚中 1 枚目」の形）
    ///
    /// 今の枚目が写真の範囲の外なら、端に寄せる。写真が無いときは「0 枚中 0 枚目」（ふつうは呼ばれない。ドットは 2 枚以上のときだけ出す）。
    /// - Parameters:
    ///   - currentIndex: 今の枚目（0 始まり）
    ///   - count: 写真の数
    /// - Returns: 読み上げの文
    static func positionText(currentIndex: Int, count: Int) -> String {
        guard count > 0 else { return "0 枚中 0 枚目" }
        return "\(count) 枚中 \(clampedIndex(currentIndex, count: count) + 1) 枚目"
    }

    /// 投稿の、ある枚目の写真の読み方を決める（副作用なし・通信しない。表示の道は、ここ 1 か所で読み方を決める）
    ///
    /// その枚目（`post.images[photoIndex]`）の本体（サムネイルでない）を `PostImageSource.resolve` に通す。
    /// 枚目が写真の範囲の外（写真が無い投稿の 1 枚目など）なら、読み方が決まらない（`.unavailable`）。
    /// - Parameters:
    ///   - post: 写真を持つ投稿
    ///   - photoIndex: 何枚目か（0 始まり）
    ///   - policy: 通す URL の決まり（既定は今の Firebase の接続情報から作ったもの。試験では直に渡す）
    /// - Returns: 読み方
    static func photoSource(
        of post: Post,
        at photoIndex: Int,
        policy: StorageImageURL.Policy? = StorageImageURL.live
    ) -> PostImageSource {
        guard post.images.indices.contains(photoIndex) else { return .unavailable }
        return PostImageSource.resolve(post.images[photoIndex], prefersThumbnail: false, policy: policy)
    }

    /// 枚目を、写真の範囲に寄せる（写真が無ければ 0）
    /// - Parameters:
    ///   - index: 枚目（0 始まり）
    ///   - count: 写真の数
    /// - Returns: 範囲に寄せた枚目
    static func clampedIndex(_ index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(index, 0), count - 1)
    }
}

// MARK: - ドットの数字

/// 何枚目かのドットの数字（大きさ・間隔・透明度・影。ここ 1 か所で決める）
///
/// 10 個並べたときの幅は 7 × 10 + 6 × 9 = 124pt。幅 375pt の画面（一番狭い iPhone）にも余裕で収まる。
enum SkyGazePhotoDotsMetrics {
    /// 丸の直径（pt）
    static let dotSize: CGFloat = 7
    /// 丸と丸の間（pt）
    static let spacing: CGFloat = 6
    /// 今の枚目の丸の白の濃さ（白）
    static let currentOpacity: Double = 1
    /// ほかの枚目の丸の白の濃さ（半透明の白）
    static let otherOpacity: Double = 0.45
    /// 安全領域の上の端から、丸までの間（pt）
    static let topPadding: CGFloat = 10
    /// 丸の影の黒の濃さ（明るい空・白い雲の上でも丸の縁が分かるようにする）
    static let shadowOpacity: Double = 0.35
    /// 丸の影のぼかし（pt）
    static let shadowRadius: CGFloat = 1.5
}

// MARK: - ドット

/// 何枚目かのドット ●○○ ⭐️
///
/// 今の枚目は白、ほかは半透明の白。明るい空の上でも見えるよう、丸に薄い影を付ける。
/// 読み上げでは丸をまとめて 1 つの要素にし、「3 枚中 1 枚目」とだけ読む。
/// 値（accessibilityValue）は付けない。付けると、VoiceOver がラベルの後に値も続けて読み、「読むだけ」の決まりから外れるため
/// （UI テストは、今の枚目をこのラベルで読む）。
/// 指は受けない（置く側で `allowsHitTesting(false)` を付ける。下の横めくり・縦のページ送りの払いを邪魔しないため）。
struct SkyGazePhotoDots: View {
    // MARK: - Properties

    /// 写真の数（丸の数）
    let count: Int
    /// 今の枚目（0 始まり）
    let currentIndex: Int
    /// UI テストが読む識別子
    let identifier: String

    // MARK: - Body

    var body: some View {
        HStack(spacing: SkyGazePhotoDotsMetrics.spacing) {
            ForEach(0 ..< count, id: \.self) { index in
                Circle()
                    .fill(Color.white.opacity(
                        index == currentIndex ? SkyGazePhotoDotsMetrics.currentOpacity : SkyGazePhotoDotsMetrics.otherOpacity
                    ))
                    .frame(width: SkyGazePhotoDotsMetrics.dotSize, height: SkyGazePhotoDotsMetrics.dotSize)
            }
        }
        .shadow(color: Color.black.opacity(SkyGazePhotoDotsMetrics.shadowOpacity), radius: SkyGazePhotoDotsMetrics.shadowRadius)
        // 丸を 1 つずつ読ませず、まとめて「3 枚中 1 枚目」と読む
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SkyGazePhotoPaging.positionText(currentIndex: currentIndex, count: count))
        .accessibilityIdentifier(identifier)
    }
}
