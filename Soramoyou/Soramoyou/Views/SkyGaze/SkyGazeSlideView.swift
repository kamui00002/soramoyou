//
//  SkyGazeSlideView.swift
//  Soramoyou
//
//  「空を仰ぐ」の 1 枚の中身（余白のグラデーション・写真・上下の黒い薄い幕） ⭐️（sky-gaze 5.2・複数枚の横めくりは 5.3）
//
//  下から順に重ねる（design.md「写真と余白」）:
//  1. 余白のグラデーション（`SkyGazeBackdrop.colors(for: post.skyColors)` を上から下へ。画面いっぱい）
//  2. 写真（`.scaledToFit` と同じ「端を切らない」形。安全領域の中に収める）
//  3. 上下の黒い薄い幕（上は画面の高さの 25% まで・下は 45% まで。画面いっぱい。指を受けない。出す・出さないを外から切り替えられる）
//  その上に、読み込み中のくるくる・読めなかったときの文と「やり直す」を置く（幕で暗くならないよう一番上）。
//
//  写真の数で、2 の形を分ける（sky-gaze 5.3）:
//  - 1 枚（か 0 枚）の投稿: 1 枚目（`post.images.first`）をそのまま置く。横めくりの部品は使わない。重ねる順は上のとおり
//  - 2 枚以上の投稿: 自前の横めくり `SkyGazeHorizontalPager` に 1 枚ずつ並べ、その上に幕と、何枚目かのドット ●○○ を重ねる。
//    くるくる・読めなかったときの文と「やり直す」は、写真と一緒に横へ動くので、横めくりのページの中（幕の下）に置く。
//    幕とドットは横へ動かさない（後で上下に載る文字（6.1）も動かないので、幕も動かさない）。
//    読むのは、今の枚目と左右の隣だけ（`SkyGazePhotoPaging.shouldLoad`）。それより離れた枚目は余白の色だけで、`KFImage` を木に置かない。
//    縦のページ送りの今のページでなくなったら（`isCurrentPage` が false になったら）、横めくりを作り直して 1 枚目に戻す
//
//  読み込みの決まり（design.md「写真の読み方の細かい決め」。1 枚でも複数枚でも、写真 1 枚ごとに同じ部品 `SkyGazeSlidePhotoView` が持つ）:
//  - 読み込み中は余白の色だけ。0.5 秒たっても写真が出ないときだけ、小さい白のくるくるを出す。写真が出たら消す。画面から外れたら待ちを止める
//  - 読めない（読み込みの失敗・読み方が決まらない `.unavailable`）ときは「写真を読み込めませんでした」と「やり直す」。
//    自動のやり直しは入れない。ボタン以外は指を奪わないので、縦の払いで次へ進める
//  - 写真は `PostImageSource.resolve` → `KFImage.post`（`SkyGazePhotoLoading.displayImage`）で読む。`KFImage(url)` を直に書かない
//
//  重ね表示・曲・コメントは PR 3 以降。
//  本番の画面でも使うので `#if DEBUG` では包まない（見本の写真に差し替える口と、試験用の数だけが DEBUG）。
//

import Kingfisher
import SwiftUI

// MARK: - 1 枚の中身

/// 「空を仰ぐ」の 1 枚の中身 ⭐️
///
/// 余白のグラデーションを敷き、写真の数で形を分ける。
/// - 1 枚（か 0 枚）: 写真 1 枚の層（`SkyGazeSlidePhotoView`）をそのまま置く
/// - 2 枚以上: 横めくり（`SkyGazeSlidePhotoPages`）。何枚目かは、その中の状態で持つ
///
/// 何枚目かをこの外で覚えない（利用者の決定: 縦に別の空へ行って戻ったら 1 枚目に戻る。枚目を覚える仕組みは足さない）。
/// 戻すきっかけは、外から渡す `isCurrentPage`（縦のページ送りの今のページか）。縦のページ送りは、隣へ行って戻っただけでは
/// ページの入れ物を作り直さず、中の状態（何枚目か）が残るため（2026-12-22 に UI テストで確認。1 つ隣へ行って戻ると 2 枚目のままだった）。
struct SkyGazeSlideView: View {
    // MARK: - Properties

    /// この 1 枚の投稿
    let post: Post
    /// この 1 枚が、縦のページ送りの今のページか（`onSettle` で決まった今のページと同じか）
    ///
    /// true から false に変わったとき（＝縦のページ送りが止まって、今のページがほかへ移ったとき）だけ、
    /// 複数枚の横めくりを 1 枚目に戻す。縦に少し引いて離し、同じページへ戻っただけでは今のページは変わらないので、戻さない。
    /// 既定の値は付けない（画面へつなぐ側が渡し忘れると、戻ったときに 2 枚目のままになるため）。
    let isCurrentPage: Bool
    /// 上下の黒い薄い幕を出すか（「空だけ表示」（6.2）で消せるよう、外から切り替える）
    let showsScrims: Bool
    /// 複数枚の投稿の「何枚目か」のドットを出すか（「空だけ表示」（6.2）で幕と一緒に消す）
    let showsPhotoDots: Bool
    /// 写真の下に空ける量（pt。自作のタブバーの裏に写真を潜らせないため。余白の色・幕・ドットには掛けない）
    let photoBottomInset: CGFloat
    /// 写真・余白（ボタン以外）を 1 回押したときの処理（「空だけ表示」の切り替え。nil なら押しても何も起きない）
    let onTap: (() -> Void)?
    /// 何枚目かの写真（鍵と KFImage）を作る口（本番は投稿の写真の情報から。見本だけ、通信しない読み先に差し替える）
    private let photoMaker: SkyGazeSlidePhotoMaker

    // MARK: - Initialization

    /// 初期化（本番の画面はこれを使う）
    /// - Parameters:
    ///   - post: この 1 枚の投稿
    ///   - isCurrentPage: この 1 枚が、縦のページ送りの今のページか（今のページでなくなったら、横めくりを 1 枚目に戻す）
    ///   - showsScrims: 上下の黒い薄い幕を出すか（既定は出す）
    ///   - showsPhotoDots: 複数枚の投稿のドットを出すか（既定は出す）
    ///   - photoBottomInset: 写真の下に空ける量（既定は 0＝空けない）
    ///   - onTap: 写真・余白を 1 回押したときの処理（既定は無し）
    init(
        post: Post,
        isCurrentPage: Bool,
        showsScrims: Bool = true,
        showsPhotoDots: Bool = true,
        photoBottomInset: CGFloat = 0,
        onTap: (() -> Void)? = nil
    ) {
        self.post = post
        self.isCurrentPage = isCurrentPage
        self.showsScrims = showsScrims
        self.showsPhotoDots = showsPhotoDots
        self.photoBottomInset = photoBottomInset
        self.onTap = onTap
        #if DEBUG
            photoMaker = SkyGazeSlidePhotoMaker(post: post, samplePhotoProvider: nil)
        #else
            photoMaker = SkyGazeSlidePhotoMaker(post: post)
        #endif
    }

    #if DEBUG
        /// 初期化（見本だけ。写真を、通信しない読み先に差し替える）
        ///
        /// 縮め方・倍率・端を切らない形・状態の出し方は本番と同じ道を通る。違うのは読み先だけ
        /// （それと、見本の写真を端末に残さないよう、メモリにだけ入れる）。
        /// 横めくりにするか・何枚あるかは、本番と同じく `post.images.count` で決める（写真の情報の中身は使わない）。
        /// - Parameters:
        ///   - post: この 1 枚の投稿（余白の色・識別子・写真の数に使う。写真の情報の中身は使わない）
        ///   - isCurrentPage: この 1 枚が、縦のページ送りの今のページか（本番と同じ口）
        ///   - showsScrims: 上下の黒い薄い幕を出すか（既定は出す）
        ///   - showsPhotoDots: 複数枚の投稿のドットを出すか（既定は出す）
        ///   - photoBottomInset: 写真の下に空ける量（既定は 0＝空けない）
        ///   - onTap: 写真・余白を 1 回押したときの処理（既定は無し）
        ///   - samplePhotoProvider: 何枚目か（0 始まり）と、やり直しの回数（0 が最初）から、写真の読み先を作る
        init(
            post: Post,
            isCurrentPage: Bool,
            showsScrims: Bool = true,
            showsPhotoDots: Bool = true,
            photoBottomInset: CGFloat = 0,
            onTap: (() -> Void)? = nil,
            samplePhotoProvider: @escaping (Int, Int) -> any ImageDataProvider
        ) {
            self.post = post
            self.isCurrentPage = isCurrentPage
            self.showsScrims = showsScrims
            self.showsPhotoDots = showsPhotoDots
            self.photoBottomInset = photoBottomInset
            self.onTap = onTap
            photoMaker = SkyGazeSlidePhotoMaker(post: post, samplePhotoProvider: samplePhotoProvider)
        }
    #endif

    // MARK: - Body

    var body: some View {
        ZStack {
            // 1. 余白のグラデーション（読み込み中・失敗のときも、これが先に見える。画面いっぱい）
            LinearGradient(
                colors: SkyGazeBackdrop.colors(for: post.skyColors),
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if SkyGazePhotoPaging.isPaged(photoCount: post.images.count) {
                // 2 枚以上: 横めくり・幕・何枚目かのドット（sky-gaze 5.3）
                SkyGazeSlidePhotoPages(
                    photoMaker: photoMaker,
                    photoCount: post.images.count,
                    isCurrentPage: isCurrentPage,
                    showsScrims: showsScrims,
                    showsPhotoDots: showsPhotoDots,
                    photoBottomInset: photoBottomInset,
                    onTap: onTap
                )
            } else {
                // 1 枚（か 0 枚）: 写真・幕・読み込みの状態を、5.2 の順のまま重ねる（横めくりの部品は使わない）。
                // 幕はこの層の中に置き、見せるかは showsScrims で濃さだけ変える（空だけ表示・6.2）
                SkyGazeSlidePhotoView(
                    photoMaker: photoMaker,
                    photoIndex: 0,
                    photoNumber: nil,
                    showsScrims: true,
                    scrimsVisible: showsScrims,
                    photoBottomInset: photoBottomInset,
                    onTap: onTap
                )
            }
        }
    }

    // MARK: - 識別子（UI テストが読む）

    /// 写真の識別子
    /// - Parameters:
    ///   - postID: 投稿の ID
    ///   - photoNumber: 何枚目か（1 始まり）。写真が 1 枚の投稿は nil（識別子は 5.2 のまま）
    static func photoIdentifier(postID: String, photoNumber: Int? = nil) -> String {
        "SkyGazeSlide.photo.\(postID)\(numberSuffix(photoNumber))"
    }

    /// くるくるの識別子
    static func spinnerIdentifier(postID: String, photoNumber: Int? = nil) -> String {
        "SkyGazeSlide.spinner.\(postID)\(numberSuffix(photoNumber))"
    }

    /// 「写真を読み込めませんでした」の識別子
    static func failureTextIdentifier(postID: String, photoNumber: Int? = nil) -> String {
        "SkyGazeSlide.failureText.\(postID)\(numberSuffix(photoNumber))"
    }

    /// 「やり直す」の識別子
    static func retryButtonIdentifier(postID: String, photoNumber: Int? = nil) -> String {
        "SkyGazeSlide.retryButton.\(postID)\(numberSuffix(photoNumber))"
    }

    /// 何枚目かのドットの識別子（2 枚以上の投稿だけに付く）
    static func photoDotsIdentifier(postID: String) -> String {
        "SkyGazeSlide.photoDots.\(postID)"
    }

    /// 識別子の後ろに付ける「何枚目か」（2 枚以上の投稿は ".2" の形。1 枚の投稿は何も付けない）
    private static func numberSuffix(_ photoNumber: Int?) -> String {
        photoNumber.map { ".\($0)" } ?? ""
    }
}

// MARK: - 写真を作る口

/// ある枚目の写真（鍵と、読み込む KFImage。読み方が決まらないときは image が nil）
private struct SkyGazeSlidePhoto {
    /// 写真の鍵（読み先＋やり直しの回数。KFImage を作り直す目印と、読み込みの状態の持ち主の見分けに使う）
    let key: String
    /// 読み込む KFImage（読み方が決まらないときは nil）
    let image: KFImage?
}

/// 何枚目かの写真（鍵と KFImage）を作る口
///
/// 1 枚の投稿でも複数枚の投稿でも、写真はここ 1 か所で作る（読み方の決まりを 2 か所に書かないため）。
private struct SkyGazeSlidePhotoMaker {
    // MARK: - Properties

    /// 写真を持つ投稿
    let post: Post

    #if DEBUG
        /// 見本だけが使う、通信しない写真の読み先を作る口（引数は、何枚目か（0 始まり）と、やり直しの回数。0 が最初）
        ///
        /// nil なら本番の道（`PostImageSource.resolve` → `KFImage.post`）で読む。本番の呼び手が使う init には、この口が無い。
        let samplePhotoProvider: ((Int, Int) -> any ImageDataProvider)?
    #endif

    // MARK: - Methods

    /// ある枚目の写真（鍵と KFImage）を作る
    ///
    /// 本番は、その枚目の読み方を `SkyGazePhotoPaging.photoSource`（`post.images[photoIndex]` → `PostImageSource.resolve`）で決め、
    /// `SkyGazePhotoLoading.displayImage` で KFImage にする。
    /// その枚目が無い投稿（写真が無い投稿の 1 枚目など）は、読み方が決まらない（`.unavailable`）と同じに扱う。
    /// - Parameters:
    ///   - photoIndex: 何枚目か（0 始まり）
    ///   - retryCount: 「やり直す」を押した回数（鍵に入れて、KFImage を作り直させる）
    ///   - loading: 縮め方と倍率（表示と先読みで同じ値）
    /// - Returns: その枚目の写真
    @MainActor
    func makePhoto(at photoIndex: Int, retryCount: Int, loading: SkyGazePhotoLoading) -> SkyGazeSlidePhoto {
        #if DEBUG
            if let samplePhotoProvider {
                // 見本: 通信しない読み先。縮め方・倍率は本番と同じものを付け、見本の写真は端末に残さない（メモリにだけ入れる）
                let provider = samplePhotoProvider(photoIndex, retryCount)
                let image = loading.applied(to: KFImage(source: .provider(provider)).cacheMemoryOnly())
                return SkyGazeSlidePhoto(key: "sample:\(provider.cacheKey)#\(retryCount)", image: image)
            }
        #endif
        let source = SkyGazePhotoPaging.photoSource(of: post, at: photoIndex)
        return SkyGazeSlidePhoto(key: "\(Self.keyText(of: source))#\(retryCount)", image: loading.displayImage(for: source))
    }

    /// 読み方を、写真の鍵の文字にする（読み先が変わったら鍵も変わるように）
    private static func keyText(of source: PostImageSource) -> String {
        switch source {
        case let .remote(url):
            "remote:\(url.absoluteString)"
        case let .storage(path):
            "storage:\(path)"
        case .unavailable:
            "unavailable"
        }
    }
}

// MARK: - 写真 1 枚の層

/// 写真 1 枚の層（写真・（上下の黒い薄い幕）・読み込み中のくるくる・読めなかったときの文と「やり直す」） ⭐️
///
/// 1 枚の投稿ではそのまま、2 枚以上の投稿では横めくりの 1 ページとして使う（同じ部品。写しを作らない）。
/// 読み込みの状態は「写真の鍵（読み先＋やり直しの回数）」ごとに持つ。鍵が変わったら（やり直した・投稿の写真が差し替わった）、
/// 前の鍵の結果は使わない。これで、古い読み込みの知らせが遅れて届いても、今の写真の状態を書き換えない。
private struct SkyGazeSlidePhotoView: View {
    // MARK: - Types

    /// 写真の読み込みの状態
    private enum LoadPhase: Equatable {
        /// 読み込み中（まだ写真が出ていない）
        case loading
        /// 写真が出た
        case loaded
        /// 読めなかった（読み込みの失敗・読み方が決まらない）
        case failed
    }

    /// ある鍵の写真の、読み込みの結果（成功か失敗が届いたときだけ作る）
    private struct SettledLoad: Equatable {
        /// どの写真の結果か（`SkyGazeSlidePhotoMaker.makePhoto` の鍵）
        let key: String
        /// 結果（`.loaded` か `.failed`）
        let phase: LoadPhase
    }

    // MARK: - Properties

    /// 写真（鍵と KFImage）を作る口
    let photoMaker: SkyGazeSlidePhotoMaker
    /// 何枚目の写真か（0 始まり）
    let photoIndex: Int
    /// 識別子に付ける「何枚目か」（1 始まり）。写真が 1 枚の投稿は nil（識別子は 5.2 のまま）
    let photoNumber: Int?
    /// この層の中に、上下の黒い薄い幕を重ねるか
    ///
    /// 1 枚の投稿は、ここで写真と状態の表示の間に幕を挟む（5.2 の順のまま）。
    /// 2 枚以上の投稿は false にし、幕は横めくりの上に 1 枚だけ重ねる（`SkyGazeSlidePhotoPages`）。
    let showsScrims: Bool
    /// この層の幕を見せるか（「空だけ表示」（6.2）で、濃さだけ変えて消す。`showsScrims` が false なら使わない）
    var scrimsVisible: Bool = true
    /// 写真と状態の表示（くるくる・読めなかったときの板）の下に空ける量（pt。同じ量なので、写真と中心がそろう。幕には掛けない）
    let photoBottomInset: CGFloat
    /// 写真・余白（ボタン以外）を 1 回押したときの処理（nil なら何も付けない＝5.2・5.3 の見本は今までと同じ）
    var onTap: (() -> Void)?

    /// 「やり直す」を押した回数（写真の鍵に入れて、KFImage を作り直させる）
    @State private var retryCount = 0
    /// 最後に届いた読み込みの結果（今の写真の鍵と違えば使わない）
    @State private var settledLoad: SettledLoad?
    /// 0.5 秒たっても写真が出なかった写真の鍵（くるくるを出す。今の写真の鍵と違えば出さない）
    @State private var spinnerDueKey: String?

    /// 写真を持つ投稿
    private var post: Post {
        photoMaker.post
    }

    // MARK: - Body

    var body: some View {
        let photo = photoMaker.makePhoto(at: photoIndex, retryCount: retryCount, loading: SkyGazePhotoLoading.current)
        let phase = displayedPhase(of: photo)
        let photoKey = photo.key
        let hasImage = photo.image != nil
        ZStack {
            // 2. 写真（安全領域の中に収める＝ignoresSafeArea を付けない）
            // 読めなかった間は KFImage を外す。残すと、Kingfisher の KFImage は失敗の後にまた画面に出たとき、
            // 黙って読み直す（8.6.2 の KFImageRenderer の onAppear を現物で確認）ため。読み直すのは「やり直す」だけにする
            if let image = photo.image, phase != .failed {
                photoView(image, key: photo.key, isLoaded: phase == .loaded)
                    // タブバーの裏に潜ると、そこが切れて見えるため、その分だけ上に収める。
                    // 層いっぱいに広げた枠の外側に付けるので、この層の大きさ（＝押せる範囲）は変わらない
                    .padding(.bottom, photoBottomInset)
            }

            // 3. 上下の黒い薄い幕（画面いっぱい・指を受けない）。空だけ表示では濃さだけ 0 にする（6.2）
            if showsScrims {
                SkyGazeSlideScrims()
                    .modifier(SkyGazeChromeFade(isHidden: !scrimsVisible))
            }

            // くるくる・読めなかったときの文とボタン（幕で暗くならないよう一番上。空だけ表示でも消さない）
            statusView(phase: phase, key: photo.key)
                // 写真と同じ量だけ上げて、写真と中心をそろえる
                .padding(.bottom, photoBottomInset)
        }
        // 写真・余白の 1 回押し（空だけ表示の切り替え・6.2）。「やり直す」のボタンは子なので、先にボタンが指を受ける
        .modifier(SkyGazeChromeTap(onTap: onTap))
        // 写真の鍵ごとに 0.5 秒を数える（画面から外れた・鍵が変わったら、SwiftUI が待ちを取り消す）
        .task(id: photoKey) {
            await revealSpinnerIfStillLoading(key: photoKey, hasImage: hasImage)
        }
    }

    // MARK: - Subviews

    /// 写真（端を切らない形・読み上げは「空の写真」の画像 1 つ）
    ///
    /// `.id(key)` で、鍵が変わったら KFImage を作り直す（Kingfisher の KFImage は、読み先と縮め方の名前が同じなら作り直さず、
    /// 読み直さないため。「やり直す」はこれで読み直させる）。
    /// 写真が出るまでは読み上げから隠し、識別子も付けない（読み込み中の空の枠を「空の写真」と読まないため。UI テストも、出た写真の枠だけを読む）。
    private func photoView(_ image: KFImage, key: String, isLoaded: Bool) -> some View {
        image
            .onSuccess { _ in
                settledLoad = SettledLoad(key: key, phase: .loaded)
            }
            .onFailure { error in
                // 取り消し（画面から外れて読み込みを止めた）は失敗にしない。また画面に出たときに Kingfisher が読み直す
                guard !error.isTaskCancelled else { return }
                // URL（トークン付き）はログに出さない。投稿の ID・何枚目か（0 始まり）・Kingfisher の失敗の番号だけを残す
                print("⚠️ SkyGazeSlideView: 写真を読み込めなかった post=\(post.id) photo=\(photoIndex) code=\(error.errorCode)")
                settledLoad = SettledLoad(key: key, phase: .failed)
            }
            .resizable()
            // 端を切らない（.scaledToFit と同じ）。本番と見本で 1 か所だけ
            .aspectRatio(contentMode: .fit)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("空の写真")
            .accessibilityAddTraits(.isImage)
            // 識別子は写真が出てから付ける。読み上げから隠しても、UI テストからは要素が見えたため
            // （iOS 27 のシミュレーターで、読み込み中の空の枠が 402×402 の「空の写真」として見つかった。2026-12-20）
            .accessibilityIdentifier(isLoaded ? SkyGazeSlideView.photoIdentifier(postID: post.id, photoNumber: photoNumber) : "")
            .accessibilityHidden(!isLoaded)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(key)
    }

    /// 読み込みの状態に合わせた表示（読み込み中のくるくる・読めなかったときの文とボタン。写真が出たら何も出さない）
    @ViewBuilder
    private func statusView(phase: LoadPhase, key: String) -> some View {
        switch phase {
        case .loading:
            if spinnerDueKey == key {
                spinner
            }
        case .failed:
            failureView
        case .loaded:
            EmptyView()
        }
    }

    /// 小さい白のくるくる（0.5 秒たっても写真が出ないときだけ）
    private var spinner: some View {
        ProgressView()
            .progressViewStyle(.circular)
            .tint(.white)
            .accessibilityLabel("読み込み中")
            .accessibilityIdentifier(SkyGazeSlideView.spinnerIdentifier(postID: post.id, photoNumber: photoNumber))
        #if DEBUG
            .onAppear {
                // UI テストが「すぐ読める写真では、くるくるが一度も出ない」を数で確かめる（見本の計測が読む）
                SkyGazeSlideDiagnostics.recordSpinnerAppeared(postID: post.id)
            }
        #endif
    }

    /// 読めなかったときの文と「やり直す」（ボタンだけが指を受ける。ほかの所の縦の払いは、外の縦のページ送りへ届く）
    ///
    /// 見た目は画面の状態の「やり直す」と同じ部品（`SkyGazeActionPanel`。sky-gaze 6.1 で 1 つにまとめた）。識別子は今のまま。
    private var failureView: some View {
        SkyGazeActionPanel(
            message: SkyGazeActionPanel.Message(
                text: "写真を読み込めませんでした",
                identifier: SkyGazeSlideView.failureTextIdentifier(postID: post.id, photoNumber: photoNumber)
            ),
            buttonTitle: "やり直す",
            buttonIdentifier: SkyGazeSlideView.retryButtonIdentifier(postID: post.id, photoNumber: photoNumber)
        ) {
            retry()
        }
    }

    // MARK: - Private Methods

    /// 今の写真の、読み込みの状態（読み方が決まらなければ失敗。結果が届いていなければ読み込み中）
    private func displayedPhase(of photo: SkyGazeSlidePhoto) -> LoadPhase {
        guard photo.image != nil else { return .failed }
        guard let settledLoad, settledLoad.key == photo.key else { return .loading }
        return settledLoad.phase
    }

    /// 0.5 秒たっても写真が出ていなければ、くるくるを出す
    ///
    /// `.task(id:)` から呼ぶ。画面から外れた・鍵が変わったら SwiftUI が取り消すので、そこで待ちをやめる。
    /// 画面に戻ったら、また 0.5 秒から数える。
    /// - Parameters:
    ///   - key: 数え始めた写真の鍵
    ///   - hasImage: 読む KFImage があるか（無ければ、すぐ「読めなかった」を出すので、くるくるは要らない）
    private func revealSpinnerIfStillLoading(key: String, hasImage: Bool) async {
        if spinnerDueKey != nil {
            spinnerDueKey = nil
        }
        guard hasImage else { return }
        do {
            try await Task.sleep(nanoseconds: SkyGazeSlideTiming.spinnerDelayNanoseconds)
        } catch {
            // 取り消された（画面から外れた・鍵が変わった）。待ちをやめる
            return
        }
        // もう結果が届いていれば（写真が出た・読めなかった）出さない
        guard settledLoad?.key != key else { return }
        spinnerDueKey = key
    }

    /// 「やり直す」（鍵を変えて KFImage を作り直し、読み直させる。前の鍵の結果は使わなくなる）
    private func retry() {
        retryCount += 1
    }
}

// MARK: - 複数枚の横めくり

/// 写真が 2 枚以上の投稿の中身（横めくり・上下の黒い薄い幕・何枚目かのドット） ⭐️（sky-gaze 5.3）
///
/// 下から順に重ねる（余白のグラデーションは、外の `SkyGazeSlideView` が後ろに敷いている）:
/// 1. 横めくり（自前の `SkyGazeHorizontalPager`。1 ページ＝写真 1 枚の層 `SkyGazeSlidePhotoView`）
/// 2. 上下の黒い薄い幕（横へ動かさない）
/// 3. 何枚目かのドット ●○○（画面の上の段・安全領域の中・横は中央。幕の上に載せる）
///
/// 決まり:
/// - 今の枚目は、横めくりが止まったときの知らせ（`onIndexChange`）だけで変える。払っている途中にドットを動かさない
/// - 読むのは、今の枚目と左右の隣だけ（`SkyGazePhotoPaging.shouldLoad`）。それより離れたページは何も置かず（透明）、
///   後ろの余白の色だけが見える。`KFImage` を木に置かないので、読み始めない。窓の外へ出た写真も、木から外れる（読み込みの状態も捨てる）。
///   速く続けて払うと、止まるまで今の枚目が変わらないので、窓の外のページ（余白の色だけ）が一瞬見えることがある（利用者が許した動き）
/// - 最初はいつも 1 枚目（`initialIndex: 0`）。今の枚目はこの部品の中の状態で、外では覚えない
/// - 縦のページ送りの今のページでなくなったら（`isCurrentPage` が true から false に変わったら）、横めくりを作り直して 1 枚目に戻す
///   （利用者の決定: 縦に別の空へ行って戻ったら 1 枚目）。縦のページ送りは、隣へ行って戻っただけでは入れ物を作り直さないので、
///   ここで自分で戻す。戻すのは今のページでなくなったときだけ（縦に少し引いて同じページへ戻っただけでは、今のページは変わらない）。
///   止まった枚目が 1 枚目でも作り直す（横の払いがまだ止まりきっていないことがあり、作り直せば、遅れて届く「止まった」の知らせも来なくなる）
/// - 作り直す前の古い横めくりから遅れて届いた「止まった」の知らせは捨てる（知らせに、作ったときの世代 `pagerGeneration` を持たせて比べる。
///   捨てないと、1 枚目に戻した直後に古い枚目が書き込まれ、ドットと読む窓が画面とずれる）
/// - 写真の数が変わって、止まった枚目が範囲の外になったら、範囲に寄せた枚目を書き戻す（横めくりも自分で端へ寄るが、知らせてこないため。
///   書き戻さないと、数が元に戻ったときに、ドットと読む窓だけが前の枚目へ戻り、見えている写真が余白だけになる）
private struct SkyGazeSlidePhotoPages: View {
    // MARK: - Properties

    /// 写真（鍵と KFImage）を作る口
    let photoMaker: SkyGazeSlidePhotoMaker
    /// 写真の数（2 以上）
    let photoCount: Int
    /// この 1 枚が、縦のページ送りの今のページか（true から false に変わったら、1 枚目に戻す）
    let isCurrentPage: Bool
    /// 上下の黒い薄い幕を出すか
    let showsScrims: Bool
    /// 何枚目かのドットを出すか（空だけ表示では幕と一緒に消す。6.2）
    let showsPhotoDots: Bool
    /// 写真の下に空ける量（pt。横めくりの外側には付けず、各ページの写真 1 枚の層へ渡す。中のページは、画面の中の位置から安全領域を受け取るため）
    let photoBottomInset: CGFloat
    /// 写真・余白を 1 回押したときの処理（横めくりの各ページの、写真 1 枚の層に付ける。6.2）
    let onTap: (() -> Void)?

    /// 横めくりが最後に止まった枚目（0 始まり。はじめは 1 枚目）
    @State private var settledIndex = 0
    /// 横めくりを作り直した回数（横めくりの `.id` に入れる。変えると、横めくりが 1 枚目から作り直される）
    @State private var pagerGeneration = 0

    // MARK: - Body

    var body: some View {
        let count = photoCount
        // 写真の数が減って、止まった枚目が無くなった回の備え（横めくりは自分で端へ寄るが、そのときは知らせてこない。
        // 寄せた枚目は、下の onChange(of: photoCount) が状態へ書き戻す）
        let currentIndex = SkyGazePhotoPaging.clampedIndex(settledIndex, count: count)
        let maker = photoMaker
        // この回の横めくりの世代（下の知らせに閉じ込めて、届いたときの世代と比べる）
        let generation = pagerGeneration
        // 1 回押しの処理（各ページの中身を作る下のクロージャに閉じ込める）
        let tap = onTap
        // 写真の下に空ける量（同じく、下のクロージャに閉じ込める）
        let bottomInset = photoBottomInset
        ZStack {
            // 1. 横めくり。外側で ignoresSafeArea を付けると、中のページは画面の中の位置から安全領域を受け取る
            // （`SkyGazeHorizontalPager` の説明）。写真の層は ignoresSafeArea を付けないので、写真は安全領域の中に収まる
            SkyGazeHorizontalPager(
                pageCount: count,
                initialIndex: 0,
                onIndexChange: { index in
                    // 作り直す前の古い横めくりから遅れて届いた知らせは捨てる（1 枚目に戻した後に、古い枚目を書き込ませない）
                    guard generation == pagerGeneration else { return }
                    settledIndex = index
                },
                content: { index in
                    if SkyGazePhotoPaging.shouldLoad(index: index, currentIndex: currentIndex, count: count) {
                        // 幕はページの中に入れない（横めくりの上に 1 枚だけ重ねる）。
                        // 1 回押しはページの中（写真 1 枚の層）に付ける。横めくりのスクロールはこの外側にあるので、横の払いを止めない（6.2）
                        SkyGazeSlidePhotoView(
                            photoMaker: maker,
                            photoIndex: index,
                            photoNumber: index + 1,
                            showsScrims: false,
                            photoBottomInset: bottomInset,
                            onTap: tap
                        )
                    } else {
                        // 窓の外: 何も置かない（後ろの余白の色だけが見える。KFImage を木に置かない）
                        Color.clear
                    }
                }
            )
            // 作り直した回数を id にする（位置を外から決められるのは作るときの 1 回だけなので、1 枚目へ戻すには作り直す）
            .id(pagerGeneration)
            .ignoresSafeArea()

            // 2. 上下の黒い薄い幕（画面いっぱい・指を受けない・横へ動かさない）。空だけ表示では濃さだけ 0 にする（6.2）
            SkyGazeSlideScrims()
                .modifier(SkyGazeChromeFade(isHidden: !showsScrims))

            // 3. 何枚目かのドット（安全領域の上の端から少し下・横は中央。指を受けない）
            VStack(spacing: 0) {
                SkyGazePhotoDots(
                    count: count,
                    currentIndex: currentIndex,
                    identifier: SkyGazeSlideView.photoDotsIdentifier(postID: photoMaker.post.id)
                )
                .padding(.top, SkyGazePhotoDotsMetrics.topPadding)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            // 空だけ表示では濃さだけ 0 にし、読み上げからも外す（6.2・利用者の決定でドットも消す）
            .modifier(SkyGazeChromeFade(isHidden: !showsPhotoDots))
        }
        .onChange(of: isCurrentPage) { isCurrent in
            // 今のページでなくなった（縦のページ送りが止まって、今のページがほかへ移った）ときだけ、1 枚目に戻す
            guard !isCurrent else { return }
            returnToFirstPhoto()
        }
        .onChange(of: photoCount) { newCount in
            // 写真の数が変わって、止まった枚目が範囲の外になったら、範囲に寄せた枚目を書き戻す（横めくりが黙って寄った先と同じ枚目）
            let clampedIndex = SkyGazePhotoPaging.clampedIndex(settledIndex, count: newCount)
            if clampedIndex != settledIndex {
                settledIndex = clampedIndex
            }
        }
    }

    // MARK: - Private Methods

    /// 1 枚目に戻す（止まった枚目を 1 枚目にし、横めくりを作り直す）
    private func returnToFirstPhoto() {
        settledIndex = 0
        pagerGeneration += 1
    }
}

// MARK: - 上下の黒い薄い幕

/// 上下の黒い薄い幕（白い雲の上でも、上下に載る文字を読めるようにする。要件 6 の 7）
///
/// 画面いっぱいに敷き、指を受けない（縦の払い・ボタンの邪魔をしない）。読み上げからも隠す。
/// 濃さは仮の数字（design.md「写真の読み方の細かい決め」。文字が載る 6.1 で、画像を見て決め直す）。
private struct SkyGazeSlideScrims: View {
    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                // 上: 上の端の濃さから、画面の高さの 25% の所で 0 へ
                LinearGradient(
                    colors: [Color.black.opacity(SkyGazeSlideScrim.topEdgeOpacity), Color.black.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: proxy.size.height * SkyGazeSlideScrim.topHeightRatio)
                Spacer(minLength: 0)
                // 下: 画面の高さの 45% の所の 0 から、下の端の濃さへ
                LinearGradient(
                    colors: [Color.black.opacity(0), Color.black.opacity(SkyGazeSlideScrim.bottomEdgeOpacity)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: proxy.size.height * SkyGazeSlideScrim.bottomHeightRatio)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 上下の黒い薄い幕の数字（仮。6.1 で決め直す）
enum SkyGazeSlideScrim {
    /// 上の幕の高さ（画面の高さに対する割合）
    static let topHeightRatio: CGFloat = 0.25
    /// 下の幕の高さ（画面の高さに対する割合）
    static let bottomHeightRatio: CGFloat = 0.45
    /// 上の幕の、上の端の黒の濃さ（ここから 0 へ）
    static let topEdgeOpacity: Double = 0.35
    /// 下の幕の、下の端の黒の濃さ（0 からここへ）
    static let bottomEdgeOpacity: Double = 0.5
}

// MARK: - 待ち時間

/// 1 枚の中身の待ち時間
private enum SkyGazeSlideTiming {
    /// くるくるを出すまで待つ時間（0.5 秒。それより早く写真が出たら、くるくるは出さない。利用者の決定）
    static let spinnerDelayNanoseconds: UInt64 = 500_000_000
}

// MARK: - 試験用の数（DEBUG だけ）

#if DEBUG
    /// sky-gaze 5.2 の試験用の数 ⭐️（DEBUG だけ）
    ///
    /// 「すぐ読める写真では、くるくるが一度も出ない」を、UI テストが時刻でなく数で確かめられるようにする
    /// （見本の計測が、投稿の ID ごとの数を画面に出す）。
    @MainActor
    enum SkyGazeSlideDiagnostics {
        /// 数が変わったときの知らせ（見本の計測が受け取り、表示を描き直す）
        static let didChangeNotification = Notification.Name("SkyGazeSlideDiagnostics.didChange")

        /// 投稿の ID ごとの、くるくるが画面に出た回数
        fileprivate(set) static var spinnerAppearCounts: [String: Int] = [:]

        /// くるくるが画面に出たことを数え、知らせる
        fileprivate static func recordSpinnerAppeared(postID: String) {
            spinnerAppearCounts[postID, default: 0] += 1
            NotificationCenter.default.post(name: didChangeNotification, object: nil)
        }
    }
#endif
