//
//  SkyGazeSlideView.swift
//  Soramoyou
//
//  「空を仰ぐ」の 1 枚の中身（余白のグラデーション・写真・上下の黒い薄い幕） ⭐️（sky-gaze 5.2）
//
//  下から順に重ねる（design.md「写真と余白」）:
//  1. 余白のグラデーション（`SkyGazeBackdrop.colors(for: post.skyColors)` を上から下へ。画面いっぱい）
//  2. 写真（1 枚目＝`post.images.first`。`.scaledToFit` と同じ「端を切らない」形。安全領域の中に収める）
//  3. 上下の黒い薄い幕（上は画面の高さの 25% まで・下は 45% まで。画面いっぱい。指を受けない。出す・出さないを外から切り替えられる）
//  その上に、読み込み中のくるくる・読めなかったときの文と「やり直す」を置く（幕で暗くならないよう一番上）。
//
//  読み込みの決まり（design.md「写真の読み方の細かい決め」）:
//  - 読み込み中は余白の色だけ。0.5 秒たっても写真が出ないときだけ、小さい白のくるくるを出す。写真が出たら消す。画面から外れたら待ちを止める
//  - 読めない（読み込みの失敗・読み方が決まらない `.unavailable`）ときは「写真を読み込めませんでした」と「やり直す」。
//    自動のやり直しは入れない。ボタン以外は指を奪わないので、縦の払いで次へ進める
//  - 写真は `PostImageSource.resolve` → `KFImage.post`（`SkyGazePhotoLoading.displayImage`）で読む。`KFImage(url)` を直に書かない
//
//  複数枚の横めくりと何枚目かの表示は 5.3。重ね表示・曲・コメントは PR 3 以降。
//  本番の画面でも使うので `#if DEBUG` では包まない（見本の写真に差し替える口と、試験用の数だけが DEBUG）。
//

import Kingfisher
import SwiftUI

// MARK: - 1 枚の中身

/// 「空を仰ぐ」の 1 枚の中身 ⭐️
///
/// 読み込みの状態は「写真の鍵（読み先＋やり直しの回数）」ごとに持つ。鍵が変わったら（やり直した・投稿の写真が差し替わった）、
/// 前の鍵の結果は使わない。これで、古い読み込みの知らせが遅れて届いても、今の写真の状態を書き換えない。
struct SkyGazeSlideView: View {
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
        /// どの写真の結果か（`makePhoto(loading:)` の鍵）
        let key: String
        /// 結果（`.loaded` か `.failed`）
        let phase: LoadPhase
    }

    /// 今の写真（鍵と、読み込む KFImage。読み方が決まらないときは image が nil）
    private struct Photo {
        /// 写真の鍵（読み先＋やり直しの回数。KFImage を作り直す目印と、読み込みの状態の持ち主の見分けに使う）
        let key: String
        /// 読み込む KFImage（読み方が決まらないときは nil）
        let image: KFImage?
    }

    // MARK: - Properties

    /// この 1 枚の投稿
    let post: Post
    /// 上下の黒い薄い幕を出すか（「空だけ表示」（6.2）で消せるよう、外から切り替える）
    let showsScrims: Bool

    #if DEBUG
        /// 見本だけが使う、通信しない写真の読み先を作る口（引数はやり直しの回数。0 が最初）
        ///
        /// nil なら本番の道（`PostImageSource.resolve` → `KFImage.post`）で読む。本番の呼び手が使う init には、この口が無い。
        private let samplePhotoProvider: ((Int) -> any ImageDataProvider)?
    #endif

    /// 「やり直す」を押した回数（写真の鍵に入れて、KFImage を作り直させる）
    @State private var retryCount = 0
    /// 最後に届いた読み込みの結果（今の写真の鍵と違えば使わない）
    @State private var settledLoad: SettledLoad?
    /// 0.5 秒たっても写真が出なかった写真の鍵（くるくるを出す。今の写真の鍵と違えば出さない）
    @State private var spinnerDueKey: String?

    // MARK: - Initialization

    /// 初期化（本番の画面はこれを使う）
    /// - Parameters:
    ///   - post: この 1 枚の投稿
    ///   - showsScrims: 上下の黒い薄い幕を出すか（既定は出す）
    init(post: Post, showsScrims: Bool = true) {
        self.post = post
        self.showsScrims = showsScrims
        #if DEBUG
            samplePhotoProvider = nil
        #endif
    }

    #if DEBUG
        /// 初期化（見本だけ。写真を、通信しない読み先に差し替える）
        ///
        /// 縮め方・倍率・端を切らない形・状態の出し方は本番と同じ道を通る。違うのは読み先だけ
        /// （それと、見本の写真を端末に残さないよう、メモリにだけ入れる）。
        /// - Parameters:
        ///   - post: この 1 枚の投稿（余白の色と識別子に使う。写真の情報は使わない）
        ///   - showsScrims: 上下の黒い薄い幕を出すか（既定は出す）
        ///   - samplePhotoProvider: やり直しの回数（0 が最初）から、写真の読み先を作る
        init(
            post: Post,
            showsScrims: Bool = true,
            samplePhotoProvider: @escaping (Int) -> any ImageDataProvider
        ) {
            self.post = post
            self.showsScrims = showsScrims
            self.samplePhotoProvider = samplePhotoProvider
        }
    #endif

    // MARK: - Body

    var body: some View {
        let photo = makePhoto(loading: SkyGazePhotoLoading.current)
        let phase = displayedPhase(of: photo)
        let photoKey = photo.key
        let hasImage = photo.image != nil
        ZStack {
            // 1. 余白のグラデーション（読み込み中・失敗のときも、これが先に見える。画面いっぱい）
            LinearGradient(
                colors: SkyGazeBackdrop.colors(for: post.skyColors),
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // 2. 写真（安全領域の中に収める＝ignoresSafeArea を付けない）
            // 読めなかった間は KFImage を外す。残すと、Kingfisher の KFImage は失敗の後にまた画面に出たとき、
            // 黙って読み直す（8.6.2 の KFImageRenderer の onAppear を現物で確認）ため。読み直すのは「やり直す」だけにする
            if let image = photo.image, phase != .failed {
                photoView(image, key: photo.key, isLoaded: phase == .loaded)
            }

            // 3. 上下の黒い薄い幕（画面いっぱい・指を受けない）
            if showsScrims {
                SkyGazeSlideScrims()
            }

            // くるくる・読めなかったときの文とボタン（幕で暗くならないよう一番上）
            statusView(phase: phase, key: photo.key)
        }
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
                // URL（トークン付き）はログに出さない。投稿の ID と Kingfisher の失敗の番号だけを残す
                print("⚠️ SkyGazeSlideView: 写真を読み込めなかった post=\(post.id) code=\(error.errorCode)")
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
            .accessibilityIdentifier(isLoaded ? Self.photoIdentifier(postID: post.id) : "")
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
            .accessibilityIdentifier(Self.spinnerIdentifier(postID: post.id))
        #if DEBUG
            .onAppear {
                // UI テストが「すぐ読める写真では、くるくるが一度も出ない」を数で確かめる（見本の計測が読む）
                SkyGazeSlideDiagnostics.recordSpinnerAppeared(postID: post.id)
            }
        #endif
    }

    /// 読めなかったときの文と「やり直す」（ボタンだけが指を受ける。ほかの所の縦の払いは、外の縦のページ送りへ届く）
    private var failureView: some View {
        VStack(spacing: 12) {
            Text("写真を読み込めませんでした")
                .font(.callout.weight(.semibold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier(Self.failureTextIdentifier(postID: post.id))
            Button {
                retry()
            } label: {
                Text("やり直す")
                    .font(.callout.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)
                    // 指で押しやすい大きさ（44pt 四方以上）にする
                    .frame(minWidth: 44, minHeight: 44)
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(0.9), lineWidth: 1.5)
                    )
                    .contentShape(Capsule())
            }
            .accessibilityLabel("やり直す")
            .accessibilityIdentifier(Self.retryButtonIdentifier(postID: post.id))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        // 明るい空の色の上でも白い文字が読めるよう、半透明の黒を敷く
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.black.opacity(0.35))
        )
        .padding(.horizontal, 32)
    }

    // MARK: - Private Methods

    /// 今の写真（鍵と KFImage）を作る
    ///
    /// 本番は 1 枚目（`post.images.first`）を `PostImageSource.resolve` で読み方にし、`SkyGazePhotoLoading.displayImage` で KFImage にする。
    /// 写真が無い投稿は、読み方が決まらない（`.unavailable`）と同じに扱う。
    /// - Parameter loading: 縮め方と倍率（表示と先読みで同じ値）
    /// - Returns: 今の写真
    private func makePhoto(loading: SkyGazePhotoLoading) -> Photo {
        #if DEBUG
            if let samplePhotoProvider {
                // 見本: 通信しない読み先。縮め方・倍率は本番と同じものを付け、見本の写真は端末に残さない（メモリにだけ入れる）
                let provider = samplePhotoProvider(retryCount)
                let image = loading.applied(to: KFImage(source: .provider(provider)).cacheMemoryOnly())
                return Photo(key: "sample:\(provider.cacheKey)#\(retryCount)", image: image)
            }
        #endif
        let source = post.images.first.map { PostImageSource.resolve($0, prefersThumbnail: false) } ?? .unavailable
        return Photo(key: "\(Self.keyText(of: source))#\(retryCount)", image: loading.displayImage(for: source))
    }

    /// 今の写真の、読み込みの状態（読み方が決まらなければ失敗。結果が届いていなければ読み込み中）
    private func displayedPhase(of photo: Photo) -> LoadPhase {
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

    // MARK: - 識別子（UI テストが読む）

    /// 写真の識別子
    static func photoIdentifier(postID: String) -> String {
        "SkyGazeSlide.photo.\(postID)"
    }

    /// くるくるの識別子
    static func spinnerIdentifier(postID: String) -> String {
        "SkyGazeSlide.spinner.\(postID)"
    }

    /// 「写真を読み込めませんでした」の識別子
    static func failureTextIdentifier(postID: String) -> String {
        "SkyGazeSlide.failureText.\(postID)"
    }

    /// 「やり直す」の識別子
    static func retryButtonIdentifier(postID: String) -> String {
        "SkyGazeSlide.retryButton.\(postID)"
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
