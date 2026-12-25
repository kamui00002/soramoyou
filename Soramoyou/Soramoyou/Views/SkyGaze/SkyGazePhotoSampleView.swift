//
//  SkyGazePhotoSampleView.swift
//  Soramoyou
//
//  「空を仰ぐ」の 1 枚の中身（写真と余白）を、通信しない「描いた絵」で試す見本（sky-gaze 5.2・DEBUG だけ） ⭐️
//
//  起動の引数 `-SkyGazePhotoSample` のときだけ、ContentView の代わりに出る（SoramoyouApp.swift の `SkyGazePreviewSwitch`）。
//  色の見本（`-SkyGazePreview`・`SkyGazePagerSampleView`）とは別の画面で、あちらは変えない。
//  縦のページ送り（`SkyGazePager`）の中身に、本番の 1 枚の中身（`SkyGazeSlideView`）をそのまま使う。
//  写真だけを、通信しない読み先（コードで描いた絵）に差し替える。縮め方・倍率・端を切らない形・状態の出し方は本番と同じ道を通る。
//
//  ページ（上から順）:
//  - 横長（3000×2000）・縦長（2000×3000）・正方形（2000×2000）・パノラマ（6000×1200）・縦のパノラマ（1200×6000）
//    縦のパノラマは、高さで大きさが決まる唯一の形（ほかは iPhone の縦向きでは幅で決まる）。写真が安全領域の上下に収まるかを、これで確かめる
//    四隅に色違いの四角、外周に白い枠、真ん中に丸と十字を描く（端が切れたら目で分かる）。余白の色が見えるよう、色のある skyColors を付ける
//  - 最初の 1 回だけ失敗し、「やり直す」を押すと読めるページ（やり直しの回数が 0 のときは必ず失敗する。ページを作り直すと、また 0 から）
//  - 読み込みが遅いページ（起動の引数 `-SkyGazePhotoSampleSlowSeconds <秒>` で待つ秒数を変えられる。既定 3 秒）
//  - 写真が 3 枚の投稿・10 枚の投稿（sky-gaze 5.3。横めくりと、何枚目かのドット ●○○ を試す。並びの最後に足した）
//    絵は枚目ごとに形と色を変える（横長 1500×1000・縦に長い 1000×2200・正方形 1200×1200 の繰り返し）。
//    縦に長い絵は安全領域の上の端まで届くので、明るい絵の上にドットが載ったときの見え方を確かめられる。
//    3 枚の投稿は、余白の色も明るくしてある（明るい空の上のドットの見え方を確かめる）
//  - 写真が 2 枚で、2 枚目が最初の 1 回だけ失敗する投稿（sky-gaze 5.3。横めくりのページの中の「やり直す」が、上に重ねた幕とドットに邪魔されずに押せるかを試す）
//  - ほぼ真っ白な雲の写真・ほぼ真っ黒な夜の写真（sky-gaze 6.1。重ね表示の文字が、どんな明るさの写真の上でも読めるかを画像で見る。並びの最後に足した）
//    重ね表示が載る左下と右下に何も描かないよう、四隅の四角・外周の枠・真ん中の丸と十字・名前は描かない。余白の色も白と黒に寄せる
//
//  ほかの起動の引数:
//  - `-SkyGazePhotoSampleStart <ページの名前>`: 最初に見せるページ（landscape・portrait・square・panorama・vertical-panorama・fail-once・slow・multi-3・multi-10・multi-fail・white-cloud・night。既定は landscape）
//  - `-SkyGazePhotoSampleHUDAtBottom`: 計測の文字を左下に出す（既定は左上。左上だと、画面の上の段に出るドットに重なって見えないため。5.3）
//  - `-SkyGazePhotoSampleOverlay`: 1 枚の中身の上に、本番の重ね表示（`SkyGazeOverlay`）を重ねる（sky-gaze 6.1）。
//    付けないときは今までと同じ木のまま（5.2・5.3 の UI テストの画面を変えないため）。
//    見る人はログイン中に固定し、撮った人の名前は「見本のユーザー」・アイコンは既定（通信しない）。
//    いいね・お気に入りは見本の中だけで切り替わる（LikeManager・FavoriteManager には触らない）。コメント・撮った人を押しても何もしない
//  - `-SkyGazePhotoSampleComments`: 重ね表示の見本で、コメントのボタンから本番のコメントのシート（`SkyGazeCommentSheet`）を開く（sky-gaze 6.3。
//    `-SkyGazePhotoSampleOverlay` と一緒に付ける）。付けないときは、今までどおりコメントを押しても何もしない
//    （6.2 の UI テストはコメントを押した後にほかのボタンを押すので、シートが開くと邪魔になるため）。
//    コメントの読み書きは通信しない偽物（`SkyGazeSampleCommentService`・`SkyGazeSampleAuthService`）。どの投稿にも見本のコメントが 3 件ある
//    （ボタンの件数の見本の値 3 と合わせる）。送ったコメントは見ている人の物なので「…」から消せる。
//    計測に「コメント読み」（コメントを読んだ回数）を足す。シートの付け方・書きかけ・開くかの決まりは本番と同じ部品を通る
//  - 重ね表示の見本の右上の「…」（sky-gaze 6.4）は、引数なしでいつも出て、押した後も本番と同じ部品（`SkyGazePostMenuPresenter`）で動く。
//    通報・ブロックを送るのは本物の `PostDetailViewModel` に、通信しない偽の Firestore（`SkyGazeSampleSafetyService`）と偽の認証を差した物。
//    「詳しく見る」は本物の詳細画面の代わりに、通信しない板（`SkyGazeSampleDetailBoard`）を出す。閉じたら「読み直しの口」を数える。
//    ブロックできても、見本では投稿を抜かない（見本には VM が無い）。知らせ（.userBlocked）を受けた数と中の uid を計測に出す。
//  - `-SkyGazePhotoSampleViewer guest|own`: 見る人を変える（guest＝ゲスト・own＝撮った人と同じ人。知らない値・無いときは今までの「他の人」）
//    guest のときは、いいね・お気に入り・コメント・通報・ブロックを押すと、本番と同じ部品（`SkyGazeGuestNoticePresenter`）で
//    「ログインが必要です」の案内を出し、書き込まない（sky-gaze 6.5。いいね・お気に入りの見本の集合も切り替えない）
//  - `-SkyGazePhotoSampleMenuFail report|block`: 偽の保存を失敗させる（通報か、ブロックか。知らない値・無いときは失敗させない）
//  - `-SkyGazePhotoSampleSound silent|audible`: 重ね表示の見本の投稿に曲を付け、曲名と音のボタンを出す（sky-gaze 7.3。
//    `-SkyGazePhotoSampleOverlay` と一緒に付ける。知らない値・無いときは曲を付けない＝今までと同じ木）。
//    silent は音を出さない（UI テスト用）・audible はその場で作った短い音を本物の再生の部品で鳴らす（7.4 の実機用）。
//    曲が付くのは multi-10（曲 1）・multi-fail（一覧に無い ID）・white-cloud（曲 1）・night（曲 2）。部品は SkyGazeSoundSampleView.swift
//    この引数があるときだけ、「詳しく見る」の板に「後ろを次の空へ」のボタンが出る（板を開いたまま、後ろの今のページを次へ移す。
//    本番で、詳細の中でブロックすると後ろのページが移るのと同じ道。覆われている間に移っても鳴らないことを見る）。
//    同じときに「閉じて、少し後に後ろを次の空へ」のボタンも出る（閉じる動きの途中で後ろのページを移す。それでも鳴らないことを見る）
//
//  左上の小さい文字が計測。UI テスト（SkyGazePhotoUITests）は、ここを識別子（SkyGazePhotoSample.*）で読む。
//  - current: 今のページ（`onSettle` で変わる）
//  - safeArea: 画面の安全領域の枠（画面の座標で "x,y,幅,高さ"。写真がこの中に収まっているかを UI テストが比べる）
//  - spinnerCounts: ページごとの、くるくるが画面に出た回数（`SkyGazeSlideDiagnostics`）
//
//  見本の写真は、起動ごとに違う鍵でメモリにだけ入れる（ディスクに残すと、次の起動で遅いページ・失敗のページがすぐ出てしまうため）。
//

#if DEBUG
    import Combine

    // コメントの読み書きの偽物が、本物の `fetchComments` の型（DocumentSnapshot）を使うため（6.3）
    import FirebaseFirestore
    import Kingfisher
    import SwiftUI
    import UIKit

    // MARK: - 画面

    /// 写真と余白の見本 ⭐️（DEBUG だけ）
    struct SkyGazePhotoSampleView: View {
        // MARK: - Properties

        /// 並び・今のページ・写真の読み先
        @StateObject private var model = SkyGazePhotoSampleModel()

        /// コメントの書きかけ（コメントの見本だけ・6.3。本番の SkyGazeView と同じく画面が持ち、body では文字を読まない）
        @State private var commentDraft = SkyGazeCommentDraft.empty

        /// 「…」のメニューを押した後の状態（6.4。本番の SkyGazeView と同じく画面の @State で持つ）
        ///
        /// モデルの @Published に持たせると、ダイアログを閉じるときに SwiftUI が画面の更新の中で書き込み、
        /// 「Publishing changes from within view updates」の警告が出た（12/24 に 4 件）。本番と同じ持ち方にそろえる。
        @State private var postMenuState = SkyGazePostMenuState()

        /// 詳細の板が閉じ終わった回数（7.3。本番の SkyGazeView と同じく、数えて音の配線へ渡すだけ）
        @State private var coverDismissCount = 0

        /// ゲストに出している「ログインが必要です」の案内（6.5。本番の SkyGazeView と同じく画面の @State で、ほかの状態とは別に持つ）
        ///
        /// モデルの @Published には置かない（メニューの状態と同じく、実行時の警告を避けるため）。
        @State private var guestNotice: SkyGazeGuestNotice?

        // MARK: - Body

        var body: some View {
            // GeometryReader は安全領域の中に置かれるので、その枠が「画面の安全領域」になる（UI テストの物差し）
            GeometryReader { proxy in
                // 計測の文字は左上（起動の引数 `-SkyGazePhotoSampleHUDAtBottom` のときだけ左下。上の段のドットに重ねないため）
                ZStack(alignment: model.isHUDAtBottom ? .bottomLeading : .topLeading) {
                    if model.showsOverlay {
                        // 重ね表示の見本（6.2）: 空だけ表示を必ず戻すきっかけを、本番の SkyGazeView と同じ部品で見張る
                        pager
                            .modifier(SkyGazeChromeAutoReveal(
                                isChromeHidden: $model.isChromeHidden,
                                screenContent: .pages,
                                pageKind: model.currentPageKind
                            ))
                            // コメントのシート（6.3）: 本番の SkyGazeView と同じ部品で付ける。
                            // 開く投稿が入るのは `-SkyGazePhotoSampleComments` のときだけ（付けないときは、ずっと閉じたまま）
                            .modifier(SkyGazeCommentSheetPresenter(
                                target: $model.commentTarget,
                                draft: $commentDraft,
                                makeViewModel: { [model] in model.makeCommentViewModel() },
                                onCountChanged: { [model] postID, delta in
                                    model.applyCommentCountChange(postID: postID, delta: delta)
                                }
                            ))
                            // 「…」のメニューの後のダイアログと詳細画面（6.4）: 本番の SkyGazeView と同じ部品で付ける。
                            // 送り手は本物の PostDetailViewModel に偽の Firestore と認証を差した物、詳細画面は通信しない板
                            .modifier(SkyGazePostMenuPresenter(
                                state: $postMenuState,
                                makeViewModel: { [model] in model.makePostDetailViewModel() },
                                makeDetail: { [model] post in
                                    // 音の見本のときだけ、板に「後ろを次の空へ」を足す（7.3。ほかの見本の板は今までと同じ木のまま）
                                    SkyGazeSampleDetailBoard(
                                        post: post,
                                        // クロージャに `@MainActor in` を書く。書かないと、`nil` との三項演算子の型が決まらず組めない
                                        onAdvance: model.sound == nil ? nil : { @MainActor in model.advanceCurrentPage() }
                                    )
                                },
                                onDetailClosed: { [model] postID in model.recordDetailClosed(postID: postID) },
                                // 閉じる動きが終わった（7.3。本番と同じ口）
                                onDetailDismissed: { coverDismissCount += 1 }
                            ))
                            // ゲストへの案内（6.5）: 本番の SkyGazeView と同じ部品で付ける。見る人がゲストのときだけ入る
                            .modifier(SkyGazeGuestNoticePresenter(notice: $guestNotice))
                            // 曲（7.3）: 本番の SkyGazeView と同じ配線を付ける。音の見本の引数が無ければ、何も付けない
                            .modifier(SkyGazeSampleSoundAttachment(
                                sound: model.sound,
                                pages: model.pages,
                                currentPage: model.currentPage,
                                isCovered: postMenuState.detailPost != nil,
                                coverDismissCount: coverDismissCount,
                                post: { [model] page in model.post(for: page) }
                            ))
                    } else {
                        // 引数が無いときは今までと同じ
                        pager
                    }

                    SkyGazePhotoSampleHUD(model: model, safeAreaFrame: proxy.frame(in: .global))
                        // 計測の文字は払いの邪魔をしない（読み上げの要素としては残るので、UI テストから読める）
                        .allowsHitTesting(false)
                }
            }
        }

        /// 縦のページ送り（本番の 1 枚の中身を並べる）
        private var pager: some View {
            // 空だけ表示か（6.2）を body の中で読む（ページの中で読むのは下のクロージャの中だけ。本番の SkyGazeView の保険と同じ理由）
            let _ = model.isChromeHidden
            return SkyGazePager(
                pages: model.pages,
                currentPage: model.currentPage,
                onSettle: { model.currentPage = $0 }
            ) { page in
                model.slide(for: page, onMenuItem: { item, post in
                    // ゲストの通報・ブロックは、本番と同じ決まりで案内を出して止める（6.5。「詳しく見る」は門を通さない）
                    if let action = SkyGazeGuestAction.make(menuItem: item),
                       let notice = SkyGazeGuestNotice.make(for: action, viewerUserId: model.viewerID)
                    {
                        guestNotice = notice
                        return
                    }
                    // 「…」の項目を押したら、その場で画面の @State に書く（本番の SkyGazeView と同じ。見る人はモデルの見本の値）
                    postMenuState = postMenuState.selecting(item, post: post, viewerUserId: model.viewerID)
                }, onGuestNotice: { notice in
                    // いいね・お気に入り・コメントの案内（モデルが本番と同じ決まりで決めたもの）を画面の @State に書く
                    guestNotice = notice
                })
            }
            .ignoresSafeArea()
        }
    }

    // MARK: - ページの種類

    /// 見本のページの種類（名前は起動の引数 `-SkyGazePhotoSampleStart` でも使う）
    enum SkyGazePhotoSampleKind: String, CaseIterable {
        /// 横長（3000×2000）
        case landscape
        /// 縦長（2000×3000）
        case portrait
        /// 正方形（2000×2000）
        case square
        /// パノラマ（6000×1200）
        case panorama
        /// 縦のパノラマ（1200×6000。高さで大きさが決まる）
        case verticalPanorama = "vertical-panorama"
        /// 最初の 1 回だけ失敗し、やり直すと読める（絵は横長と同じ大きさ）
        case failOnce = "fail-once"
        /// 読み込みが遅い（絵は縦長と同じ大きさ）
        case slow
        /// 写真が 3 枚の投稿（横めくりと、何枚目かのドット。sky-gaze 5.3）
        case multi3 = "multi-3"
        /// 写真が 10 枚の投稿（1 投稿の上限。ドットが 10 個。sky-gaze 5.3）
        case multi10 = "multi-10"
        /// 写真が 2 枚の投稿。2 枚目は最初の 1 回だけ失敗し、やり直すと読める（横めくりのページの中の「やり直す」。sky-gaze 5.3）
        case multiFail = "multi-fail"
        /// ほぼ真っ白な雲の写真（重ね表示の文字が明るい写真の上で読めるか。sky-gaze 6.1）
        case whiteCloud = "white-cloud"
        /// ほぼ真っ黒な夜の写真（重ね表示の文字が暗い写真の上で読めるか。sky-gaze 6.1）
        case night

        /// 投稿の ID（識別子の後ろに付く。UI テストはこの名前で写真・くるくる・失敗の文・やり直すボタンを探す）
        var postID: String {
            "sample-\(rawValue)"
        }

        /// 写真の数（複数枚の種類だけ 2 以上。ほかは 1）
        var photoCount: Int {
            switch self {
            case .landscape, .portrait, .square, .panorama, .verticalPanorama, .failOnce, .slow, .whiteCloud, .night:
                1
            case .multi3:
                3
            case .multi10:
                10
            case .multiFail:
                2
            }
        }

        /// 複数枚の種類の、絵の大きさ（ピクセル）の繰り返し（横長・縦に長い・正方形）
        ///
        /// 2 つ目の縦に長い形（1000×2200）は、iPhone の縦向きで高さが決まり、安全領域の上の端まで届く
        /// （上の段のドットが、絵の上に載る）。絵は小さめにする（見本を開くときに全部描くので、大きいと起動が遅くなるため）。
        private static let multiPixelSizes = [
            CGSize(width: 1500, height: 1000),
            CGSize(width: 1000, height: 2200),
            CGSize(width: 1200, height: 1200),
        ]

        /// 描く絵の大きさ（ピクセル）
        /// - Parameter photoIndex: 何枚目か（0 始まり。複数枚の種類だけ、枚目で形を変える）
        func pixelSize(photoIndex: Int) -> CGSize {
            switch self {
            case .landscape, .failOnce:
                CGSize(width: 3000, height: 2000)
            case .portrait, .slow:
                CGSize(width: 2000, height: 3000)
            case .square:
                CGSize(width: 2000, height: 2000)
            case .panorama:
                CGSize(width: 6000, height: 1200)
            case .verticalPanorama:
                CGSize(width: 1200, height: 6000)
            case .multi3, .multi10, .multiFail:
                Self.multiPixelSizes[photoIndex % Self.multiPixelSizes.count]
            case .whiteCloud, .night:
                // 縦に長い形（iPhone の縦向きで高さが決まり、横もほぼいっぱい）。重ね表示が載る左下と右下が、写真の上に来るようにする
                CGSize(width: 1000, height: 2000)
            }
        }

        /// 確かめの印（外周の枠・四隅の四角・真ん中の丸と十字・名前）を描くか
        ///
        /// 白い雲・夜の写真には描かない（重ね表示が載る左下と右下に色の四角があると、「ほぼ真っ白・ほぼ真っ黒の上で読めるか」を見られないため）
        var drawsGuides: Bool {
            switch self {
            case .whiteCloud, .night:
                false
            default:
                true
            }
        }

        /// 重ね表示の札に出す、投稿に保存された時間帯・空の種類・場所（重ね表示の見本だけ。ほかの種類は nil）
        ///
        /// 場所には目印の名前（landmark）も入れておく（重ね表示に出ないことを、画面で確かめるため）。緯度・経度は 0（出さない値）。
        var overlayDetails: (timeOfDay: TimeOfDay, skyType: SkyType, location: Location)? {
            switch self {
            case .whiteCloud:
                (
                    timeOfDay: TimeOfDay.afternoon,
                    skyType: SkyType.cloudy,
                    location: Location(latitude: 0, longitude: 0, city: "渋谷区", prefecture: "東京都", landmark: "見本の目印")
                )
            case .night:
                (
                    timeOfDay: TimeOfDay.night,
                    skyType: SkyType.clear,
                    location: Location(latitude: 0, longitude: 0, city: "札幌市", prefecture: "北海道", landmark: "見本の目印")
                )
            case .multi3:
                (
                    timeOfDay: TimeOfDay.evening,
                    skyType: SkyType.sunset,
                    location: Location(latitude: 0, longitude: 0, city: "鎌倉市", prefecture: "神奈川県", landmark: "見本の目印")
                )
            default:
                nil
            }
        }

        /// 投稿に付ける見本の曲の ID（音の見本の引数があるときだけ使う。sky-gaze 7.3。曲を付けない種類は nil）
        ///
        /// 並びの最後の 3 枚は、一覧に無い ID → 曲 1 → 曲 2 の順になる（白い雲と夜が、曲つきの連続）
        var sampleTrackID: String? {
            switch self {
            case .multi10, .whiteCloud:
                SkyGazeSampleMusicCatalog.firstTrackID
            case .night:
                SkyGazeSampleMusicCatalog.secondTrackID
            case .multiFail:
                SkyGazeSampleMusicCatalog.withdrawnTrackID
            default:
                nil
            }
        }

        /// 余白の色（投稿に保存された空の色の代わり。写真の地の色と見分けられる色にする）
        var skyColors: [String] {
            switch self {
            case .landscape:
                ["#FF8A65", "#5E35B1"]
            case .portrait:
                ["#1E88E5", "#0D47A1"]
            case .square:
                ["#26A69A"]
            case .panorama:
                ["#FFB74D", "#F06292", "#4FC3F7"]
            case .verticalPanorama:
                ["#AED581", "#33691E"]
            case .failOnce:
                ["#78909C", "#37474F"]
            case .slow:
                ["#90CAF9", "#1565C0"]
            case .multi3:
                // 明るい空（白に近い色）。この上でドットが見えるかを確かめる
                ["#E1F5FE", "#FFFFFF"]
            case .multi10:
                ["#FFCC80", "#EF5350"]
            case .multiFail:
                ["#B0BEC5", "#455A64"]
            case .whiteCloud:
                // 白に寄せる（写真の横のわずかな余白も明るくする）
                ["#FFFFFF", "#EEF1F5"]
            case .night:
                // 黒に寄せる（#000000 だけだと標準の 3 色になる決まりなので、ほぼ黒にする）
                ["#05070C", "#020306"]
            }
        }

        /// 絵の地の色
        /// - Parameter photoIndex: 何枚目か（0 始まり。複数枚の種類だけ、枚目で色を変える）
        func fillColor(photoIndex: Int) -> UIColor {
            switch self {
            case .landscape:
                UIColor(red: 0.56, green: 0.77, blue: 1.0, alpha: 1)
            case .portrait:
                UIColor(red: 0.65, green: 0.84, blue: 0.65, alpha: 1)
            case .square:
                UIColor(red: 1.0, green: 0.88, blue: 0.51, alpha: 1)
            case .panorama:
                UIColor(red: 0.81, green: 0.58, blue: 0.85, alpha: 1)
            case .verticalPanorama:
                UIColor(red: 1.0, green: 0.8, blue: 0.6, alpha: 1)
            case .failOnce:
                UIColor(red: 0.95, green: 0.75, blue: 0.75, alpha: 1)
            case .slow:
                UIColor(red: 0.75, green: 0.85, blue: 0.95, alpha: 1)
            case .multi3, .multi10, .multiFail:
                // 枚目ごとに色相をずらした、明るい色（隣の枚目と見分けられ、明るい絵の上のドットの見え方も確かめられる）
                UIColor(hue: CGFloat(photoIndex % 10) / 10, saturation: 0.25, brightness: 1, alpha: 1)
            case .whiteCloud:
                // ほぼ真っ白（白い雲）
                UIColor(white: 0.97, alpha: 1)
            case .night:
                // ほぼ真っ黒（少し青い夜）
                UIColor(red: 0.02, green: 0.03, blue: 0.06, alpha: 1)
            }
        }

        /// 絵に描く名前
        /// - Parameter photoIndex: 何枚目か（0 始まり。複数枚の種類だけ、「何枚中の何枚目か」を入れる）
        func title(photoIndex: Int) -> String {
            switch self {
            case .landscape:
                "横長"
            case .portrait:
                "縦長"
            case .square:
                "正方形"
            case .panorama:
                "パノラマ"
            case .verticalPanorama:
                "縦のパノラマ"
            case .failOnce:
                "1回だけ失敗"
            case .slow:
                "遅い"
            case .multi3, .multi10, .multiFail:
                "\(photoCount)枚の\(photoIndex + 1)"
            case .whiteCloud:
                // 名前は描かない（drawsGuides が false）が、網羅のために持つ
                "白い雲"
            case .night:
                "夜"
            }
        }
    }

    /// 見本の絵 1 枚（ページの種類と、その中の何枚目か。描いた絵の置き場の鍵にも使う）
    struct SkyGazeSamplePicture: Hashable {
        /// ページの種類
        let kind: SkyGazePhotoSampleKind
        /// 何枚目か（0 始まり。写真が 1 枚の種類は 0 だけ）
        let photoIndex: Int
    }

    // MARK: - 並びと読み先

    /// 見本の並び・今のページ・写真の読み先 ⭐️（DEBUG だけ）
    @MainActor
    final class SkyGazePhotoSampleModel: ObservableObject {
        // MARK: - Constants

        /// 遅いページの待つ秒数を変える起動の引数
        static let slowSecondsArgument = "-SkyGazePhotoSampleSlowSeconds"
        /// 最初に見せるページを変える起動の引数
        static let startArgument = "-SkyGazePhotoSampleStart"
        /// 計測の文字を左下に出す起動の引数（既定は左上。上の段に出るドットに重ねないため。sky-gaze 5.3）
        static let hudAtBottomArgument = "-SkyGazePhotoSampleHUDAtBottom"
        /// 遅いページの待つ秒数の既定
        static let defaultSlowSeconds: Double = 3
        /// 1 枚の中身の上に重ね表示を重ねる起動の引数（sky-gaze 6.1）
        static let overlayArgument = "-SkyGazePhotoSampleOverlay"
        /// 見本の投稿を撮った人の uid（今までの見本と同じ値）
        static let sampleAuthorID = "sample"
        /// 重ね表示の見本で、見ている人の uid（撮った人と違う値にして、撮った人の欄を「押せる」形で出す）
        static let sampleViewerID = "sample-viewer"
        /// 重ね表示の見本の、撮った人の名前（人の名前に見えない文字にする）
        static let sampleAuthorName = "見本のユーザー"
        /// 重ね表示の見本の、いいね数（付けていないとき）
        static let sampleLikeCount = 128
        /// 重ね表示の見本の、コメント数
        static let sampleCommentCount = 3
        /// 重ね表示の見本で、コメントのボタンからコメントのシートを開く起動の引数（sky-gaze 6.3）
        static let commentsArgument = "-SkyGazePhotoSampleComments"
        /// 重ね表示の見本で、見る人を変える起動の引数（後ろに guest か own。sky-gaze 6.4）
        static let viewerArgument = "-SkyGazePhotoSampleViewer"
        /// 重ね表示の見本で、偽の通報・ブロックの保存を失敗させる起動の引数（後ろに report か block。sky-gaze 6.4）
        static let menuFailArgument = "-SkyGazePhotoSampleMenuFail"
        /// 重ね表示の見本の投稿に曲を付ける起動の引数（後ろに silent か audible。sky-gaze 7.3）
        static let soundArgument = "-SkyGazePhotoSampleSound"
        /// 偽の保存を失敗させたときの理由の文（「エラー」の本文に出る）
        static let sampleFailureMessage = "見本の失敗です"

        // MARK: - Properties

        /// 並び（種類の順）
        let pages: [SkyGazePage]
        /// 今のページ（`onSettle` で変わる）
        @Published var currentPage: SkyGazePage?
        /// 計測の文字を左下に出すか（起動の引数 `-SkyGazePhotoSampleHUDAtBottom`）
        let isHUDAtBottom: Bool
        /// 1 枚の中身の上に重ね表示を重ねるか（起動の引数 `-SkyGazePhotoSampleOverlay`）
        let showsOverlay: Bool
        /// 重ね表示の見本で、いいねを付けた投稿（見本の中だけ。LikeManager には触らない）
        @Published private var likedPostIDs: Set<String> = []
        /// 重ね表示の見本で、お気に入りにした投稿（見本の中だけ。FavoriteManager には触らない）
        @Published private var favoritedPostIDs: Set<String> = []
        /// 空だけ表示か（重ね表示の見本だけ・6.2。本番ではタブの側が持つものを、ここで持つ。計測の「空だけ」に出す）
        @Published var isChromeHidden = false
        /// コメントのボタンからコメントのシートを開くか（起動の引数 `-SkyGazePhotoSampleComments`。重ね表示の見本のときだけ true になりうる）
        let showsComments: Bool
        /// コメントのシートで開いている投稿（nil なら閉じている。コメントの見本だけ値が入る。6.3）
        @Published var commentTarget: SkyGazeCommentTarget?
        /// 投稿ごとのコメント数（コメントの見本で増減した投稿だけ入る。無ければ `sampleCommentCount`）
        @Published private(set) var commentCounts: [String: Int] = [:]
        /// コメントを読んだ回数（偽物の `fetchComments` が呼ばれた回数。計測の「コメント読み」に出す）
        @Published private(set) var commentFetchCount = 0

        /// コメントの読み書きの偽物（コメントの見本で最初にシートを開いたときに作る。通信しない）
        private var commentService: SkyGazeSampleCommentService?

        /// 重ね表示の見本で、見ている人の uid（ゲストは nil。起動の引数 `-SkyGazePhotoSampleViewer`。既定は `sampleViewerID`。6.4）
        let viewerID: String?
        /// 偽の保存を失敗させるもの（起動の引数 `-SkyGazePhotoSampleMenuFail`。nil なら失敗させない。6.4）
        let menuFailure: SkyGazeSampleMenuFailure?
        /// 偽の通報が呼ばれた回数（成功も失敗も数える。計測の「通報」）
        @Published private(set) var reportAttempts = 0
        /// 偽のブロックが呼ばれた回数（成功も失敗も数える。計測の「ブロック」）
        @Published private(set) var blockAttempts = 0
        /// 受けた `.userBlocked` の知らせの中の uid（受けた順。計測の「知らせ」）
        @Published private(set) var blockedNotices: [String] = []
        /// 詳細画面を閉じた後の「読み直しの口」が呼ばれた投稿の ID（呼ばれた順。計測の「読み直し」）
        @Published private(set) var detailRefreshes: [String] = []
        /// 通報・ブロックの偽物（最初に送り手を作るときに作る。通信しない）
        private var safetyService: SkyGazeSampleSafetyService?
        /// `.userBlocked` の購読
        private var userBlockedObserver: NSObjectProtocol?
        /// 音の部品と、その偽の曲の一覧（起動の引数 `-SkyGazePhotoSampleSound` があるときだけ。sky-gaze 7.3）
        let sound: SkyGazeSoundController?
        let soundCatalog: SkyGazeSampleMusicCatalog?
        /// 音の部品の変化の購読
        private var soundObserver: AnyCancellable?

        /// 遅いページの待つ秒数
        private let slowSeconds: Double
        /// 起動ごとに変える鍵の頭（見本の写真を、前の起動のキャッシュと取り違えないため）
        private let launchToken = UUID().uuidString
        /// 種類ごとの投稿（余白の色と識別子に使う）
        private let postsByID: [String: (kind: SkyGazePhotoSampleKind, post: Post)]

        // MARK: - Initialization

        /// 初期化
        /// - Parameter arguments: 起動の引数（遅いページの秒数・最初のページを読む）
        init(arguments: [String] = ProcessInfo.processInfo.arguments) {
            // 音の見本（7.3）。重ね表示の見本のときだけ（ボタンが重ね表示の中にあるため）
            let soundMode = arguments.contains(Self.overlayArgument)
                ? Self.argumentValue(after: Self.soundArgument, in: arguments).flatMap(SkyGazeSampleSoundMode.init(rawValue:))
                : nil
            let catalog = soundMode.map { SkyGazeSampleMusicCatalog(mode: $0) }
            soundCatalog = catalog
            if let soundMode, let catalog {
                sound = soundMode.makeController(catalog: catalog)
            } else {
                sound = nil
            }
            var postsByID: [String: (kind: SkyGazePhotoSampleKind, post: Post)] = [:]
            for kind in SkyGazePhotoSampleKind.allCases {
                // 写真の情報の中身は使わない（読み先は見本の口で差し替える）。枚数だけは本番と同じく `images.count` で伝えるので、
                // 中身の無い写真の情報を枚数ぶん入れる（1 枚の種類は 1 つ。横めくりにするかは、本番と同じ決まりで決まる）
                let images = (0 ..< kind.photoCount).map { index in
                    let size = kind.pixelSize(photoIndex: index)
                    return ImageInfo(url: "", width: Int(size.width), height: Int(size.height), order: index)
                }
                // 重ね表示の札に出す値は、重ね表示の見本の種類だけに入れる（ほかの種類は今までと同じ nil）
                let details = kind.overlayDetails
                postsByID[kind.postID] = (
                    kind,
                    Post(
                        id: kind.postID,
                        userId: Self.sampleAuthorID,
                        images: images,
                        // 曲は、音の見本の引数があるときだけ付ける（無いときの投稿は今までと同じ）
                        musicTrackId: soundMode == nil ? nil : kind.sampleTrackID,
                        location: details?.location,
                        skyColors: kind.skyColors,
                        timeOfDay: details?.timeOfDay,
                        skyType: details?.skyType
                    )
                )
            }
            self.postsByID = postsByID
            let overlay = arguments.contains(Self.overlayArgument)
            // 重ね表示の見本だけ、最後に写真の無いページ（1 巡した）を 1 枚足す（6.2: 空だけ表示のまま写真の無いページに着いたら戻す、を試すため）。
            // 引数が無いときの並びは今までと同じ
            pages = SkyGazePhotoSampleKind.allCases.map { .post($0.postID) } + (overlay ? [.finished] : [])
            isHUDAtBottom = arguments.contains(Self.hudAtBottomArgument)
            showsOverlay = overlay
            // コメントのシートは、重ね表示の見本のときだけ開く（ボタンが重ね表示の中にあるため）
            showsComments = overlay && arguments.contains(Self.commentsArgument)
            // 見る人と、偽の保存の失敗（6.4）。知らない値・無いときは既定（他の人・失敗なし）に倒す
            viewerID = Self.parseViewerID(from: arguments)
            menuFailure = Self.argumentValue(after: Self.menuFailArgument, in: arguments).flatMap(SkyGazeSampleMenuFailure.init(rawValue:))
            slowSeconds = Self.parseSlowSeconds(from: arguments)
            let startKind = Self.parseStartKind(from: arguments) ?? .landscape
            currentPage = .post(startKind.postID)
            // 絵は最初に全部描いておく（読み込みの時間を「描く時間」で伸ばさないため。
            // 伸びると、すぐ読めるはずのページでも 0.5 秒を越えて、くるくるが出てしまう）
            SkyGazeSampleDrawing.prepareAll()
            // ブロックできたときの知らせ（.userBlocked）を数える（6.4。本番では VM がこれを受けてその人の投稿を抜く。見本では抜かない）
            if overlay {
                userBlockedObserver = NotificationCenter.default.addObserver(
                    forName: .userBlocked,
                    object: nil,
                    queue: .main
                ) { [weak self] notification in
                    let uid = notification.userInfo?[Notification.blockedUserIdKey] as? String ?? ""
                    // SkyGazeViewModel の購読と同じ形（主スレッドへ渡して書く）
                    Task { @MainActor in
                        self?.blockedNotices.append(uid)
                    }
                }
            }
            // 音の部品の変化でも画面を描き直す（ページの中のボタンは、縦のページ送りの更新で作り直されるため。
            // 本番では SkyGazeView が音の部品を直に観測している）
            soundObserver = sound?.objectWillChange.sink { [weak self] _ in
                self?.objectWillChange.send()
            }
        }

        deinit {
            if let userBlockedObserver {
                NotificationCenter.default.removeObserver(userBlockedObserver)
            }
        }

        // MARK: - 1 枚の中身

        /// 1 枚の中身（本番の `SkyGazeSlideView`。写真だけ、見本の読み先に差し替える）
        /// - Parameters:
        ///   - page: ページ
        ///   - onMenuItem: 「…」の項目を押したとき（項目とその投稿。状態は画面の @State が持つ。6.4）
        ///   - onGuestNotice: ゲストがいいね・お気に入り・コメントを押したときの案内（状態は画面の @State が持つ。6.5）
        @ViewBuilder
        func slide(
            for page: SkyGazePage,
            onMenuItem: @escaping (SkyGazePostMenuItem, Post) -> Void,
            onGuestNotice: @escaping (SkyGazeGuestNotice) -> Void
        ) -> some View {
            if case let .post(id) = page, let entry = postsByID[id] {
                if showsOverlay {
                    // 重ね表示の見本（sky-gaze 6.1）: 本番の SkyGazeView と同じく、1 枚の中身の上に重ねる。
                    // 空だけ表示（6.2）も本番と同じ形でつなぐ（幕とドットを消す・写真と余白の 1 回押し・重ね表示の出し入れ）
                    ZStack {
                        slideView(entry: entry, page: page, isChromeHidden: isChromeHidden, onTap: { [weak self] in
                            self?.toggleChrome()
                        })
                        overlay(for: entry.post, onMenuItem: onMenuItem, onGuestNotice: onGuestNotice)
                            .modifier(SkyGazeChromeFade(isHidden: isChromeHidden))
                    }
                    // VoiceOver の「次の空」「前の空」（6.6）: 本番の SkyGazeView と同じ部品を、1 ページの中身の全体に付ける
                    .modifier(voiceOverPaging(for: page))
                } else {
                    // 引数が無いときは今までと同じ中身だけ（重ね表示を置かない。5.2・5.3 の UI テストの画面を変えない）
                    slideView(entry: entry, page: page, isChromeHidden: false, onTap: nil)
                }
            } else {
                // 引数が無いときの見本の並びは投稿のページだけなので、ここに来るのは重ね表示の見本の最後のページ（1 巡した）だけ
                Color.black
                    .ignoresSafeArea()
                    // 本番と同じ部品を付ける（6.6。入れ物の識別子を本番と揃えるため。ここは重ね表示の見本だけが通る）。
                    // ⚠️ このページは読み上げる要素が無いので、VoiceOver の焦点が来ず「前の空」を選べない見込み（実機では未確認）
                    .modifier(voiceOverPaging(for: page))
            }
        }

        /// VoiceOver の「次の空」「前の空」の付け方（6.6。重ね表示の見本だけ）
        ///
        /// 並びと行き先の決まりは本番と同じ部品（`SkyGazeVoiceOverPaging`・`SkyGazeVoiceOverRule`）。
        /// 移すのは見本の今のページ（本番の VM の `pageDidSettle` の代わり。ページ送りは「外から今のページが変わった」道で移る）。
        /// 読ませる口は本番と同じ `.live`（実機の VoiceOver で聞いて確かめるため）。
        /// - Parameter page: この中身のページ
        private func voiceOverPaging(for page: SkyGazePage) -> SkyGazeVoiceOverPaging {
            SkyGazeVoiceOverPaging(
                page: page,
                pages: pages,
                move: { [weak self] destination in
                    self?.currentPage = destination
                },
                announcement: { [weak self] destination in
                    self?.voiceOverAnnouncement(for: destination)
                },
                announcer: .live
            )
        }

        /// 進んだ先で読む文（6.6。投稿・撮った人・見る人は、重ね表示の見本と同じ物を渡す）
        /// - Parameter page: 行き先のページ
        /// - Returns: 読む文。知らせないなら nil
        private func voiceOverAnnouncement(for page: SkyGazePage) -> String? {
            var post: Post?
            if case let .post(id) = page {
                post = postsByID[id]?.post
            }
            return SkyGazeVoiceOverRule.announcement(
                for: SkyGazeViewPageContent.make(page: page, post: post),
                // 撮った人は重ね表示の見本と同じ「見本のユーザー」（通信しない）
                author: post.map { PublicProfile(id: $0.userId, displayName: Self.sampleAuthorName) },
                viewerId: viewerID
            )
        }

        /// 本番の 1 枚の中身（写真だけ、見本の読み先に差し替える）
        /// - Parameters:
        ///   - isChromeHidden: 空だけ表示か（幕とドットを消す。重ね表示の見本だけ true になりうる）
        ///   - onTap: 写真・余白の 1 回押し（重ね表示の見本だけ。nil なら何も付けない＝今までと同じ）
        private func slideView(
            entry: (kind: SkyGazePhotoSampleKind, post: Post),
            page: SkyGazePage,
            isChromeHidden: Bool,
            onTap: (() -> Void)?
        ) -> some View {
            SkyGazeSlideView(
                post: entry.post,
                // 本番と同じ口（今のページでなくなったら、複数枚の横めくりが 1 枚目に戻る）
                isCurrentPage: page == currentPage,
                showsScrims: !isChromeHidden,
                showsPhotoDots: !isChromeHidden,
                onTap: onTap,
                samplePhotoProvider: { [launchToken, slowSeconds] photoIndex, retryCount in
                    Self.provider(
                        for: SkyGazeSamplePicture(kind: entry.kind, photoIndex: photoIndex),
                        retryCount: retryCount,
                        launchToken: launchToken,
                        slowSeconds: slowSeconds
                    )
                }
            )
        }

        /// 本番の重ね表示（sky-gaze 6.1）。何を出すかは本番と同じ純関数で決める
        ///
        /// 見る人はログイン中（`sampleViewerID`）・撮った人は「見本のユーザー」（アイコンの URL は無し＝通信しない）。
        /// いいね・お気に入りは見本の中の集合だけを切り替える。コメント・撮った人を押しても何もしない。
        /// 見る人がゲストのときは、いいね・お気に入り・コメントを押すと、本番と同じ決まり（`SkyGazeGuestNotice.make`）で案内を出し、
        /// 集合は切り替えない・シートも開かない（6.5）。ログイン中の動きは今までと同じ。
        private func overlay(
            for post: Post,
            onMenuItem: @escaping (SkyGazePostMenuItem, Post) -> Void,
            onGuestNotice: @escaping (SkyGazeGuestNotice) -> Void
        ) -> some View {
            let postID = post.id
            let isLiked = likedPostIDs.contains(postID)
            return SkyGazeOverlay(
                postID: postID,
                content: SkyGazeOverlayContent.make(
                    post: post,
                    author: PublicProfile(id: post.userId, displayName: Self.sampleAuthorName),
                    // 見る人（6.4 で起動の引数から変えられるようにした。既定は今までと同じ `sampleViewerID`）
                    viewerId: viewerID
                ),
                isLiked: isLiked,
                likeCount: Self.sampleLikeCount + (isLiked ? 1 : 0),
                // 増減していない投稿は見本の値（3）のまま（コメントの見本で送った・消した分だけ変わる。6.3）
                commentCount: commentCounts[postID] ?? Self.sampleCommentCount,
                isFavorited: favoritedPostIDs.contains(postID),
                onLike: { [weak self, viewerID] in
                    // ゲストは集合を切り替えずに案内を出す（6.5。本番と同じ決まり。見る人は値で受け取る＝self が無くてもゲスト扱いにしない）
                    if let notice = SkyGazeGuestNotice.make(for: .like, viewerUserId: viewerID) {
                        onGuestNotice(notice)
                        return
                    }
                    // 入っていれば外し、無ければ入れる
                    self?.likedPostIDs.formSymmetricDifference([postID])
                },
                onComment: { [weak self, viewerID] in
                    // ゲストはシートを開かずに案内を出す（6.5。本番と同じく、コメントの見本の引数が無くても出す）
                    if let notice = SkyGazeGuestNotice.make(for: .comment, viewerUserId: viewerID) {
                        onGuestNotice(notice)
                        return
                    }
                    // コメントの見本（`-SkyGazePhotoSampleComments`）のときだけ、本番と同じ決まりで開く投稿を決める（6.3）。
                    // 見る人はログイン中に固定（`sampleViewerID`）なので、いつも開く。付けないときは今までどおり何もしない
                    guard let self, self.showsComments else { return }
                    self.commentTarget = SkyGazeCommentTarget.make(
                        postID: postID,
                        postUserID: post.userId,
                        // 見る人（既定は今までと同じ `sampleViewerID`。ゲストの見本では開かない）
                        viewerUserId: self.viewerID
                    )
                },
                onFavorite: { [weak self, viewerID] in
                    // ゲストは集合を切り替えずに案内を出す（6.5。いいねと同じ）
                    if let notice = SkyGazeGuestNotice.make(for: .favorite, viewerUserId: viewerID) {
                        onGuestNotice(notice)
                        return
                    }
                    // 入っていれば外し、無ければ入れる
                    self?.favoritedPostIDs.formSymmetricDifference([postID])
                },
                onAuthor: {
                    // 見本ではプロフィールを開かない（本番は SkyGazeView が全画面で開く）
                },
                // 右上の「…」（6.4）。何を出すか・押した後どうなるかは本番と同じ決まり
                menuItems: SkyGazePostMenuContent.items(postUserID: post.userId, viewerUserId: viewerID),
                onMenuItem: { item in
                    // 押した項目と投稿を画面へ渡す（状態は画面の @State が持つ）
                    onMenuItem(item, post)
                },
                // 曲名と音のボタン（7.3）。音の見本の引数が無ければ nil（今までと同じ木）
                sound: sound.flatMap { SkyGazeOverlaySound.make(trackId: post.musicTrackId, controller: $0) },
                onSound: { [weak self] in
                    guard let trackId = post.musicTrackId else { return }
                    self?.sound?.soundButtonTapped(trackId: trackId)
                }
            )
        }

        /// ページから投稿を引く（音の配線が、曲の ID を引くのに使う。7.3）
        func post(for page: SkyGazePage) -> Post? {
            guard case let .post(id) = page else { return nil }
            return postsByID[id]?.post
        }

        /// 今のページを、並びの次へ移す（音の見本の詳細の板が、覆われたまま呼ぶ。7.3）
        ///
        /// 本番で、詳細の中のブロックにより後ろの今のページが次へ移るのと同じ「外から今のページが変わった」道を通す。
        /// 次が無い・今のページが無いときは何もしない。
        func advanceCurrentPage() {
            guard let currentPage,
                  let index = pages.firstIndex(of: currentPage),
                  pages.indices.contains(index + 1) else { return }
            self.currentPage = pages[index + 1]
        }

        // MARK: - 「…」のメニュー（6.4）

        /// 通報・ブロックを送る本物の `PostDetailViewModel` を作る（付け方の部品が 1 回だけ呼ぶ）
        ///
        /// Firestore と認証だけを通信しない偽物に差す（Storage は作るだけで通信しない）。
        func makePostDetailViewModel() -> PostDetailViewModel {
            let service = safetyService ?? SkyGazeSampleSafetyService(
                failure: menuFailure,
                failureMessage: Self.sampleFailureMessage,
                onReport: { [weak self] in self?.reportAttempts += 1 },
                onBlock: { [weak self] in self?.blockAttempts += 1 }
            )
            safetyService = service
            return PostDetailViewModel(
                firestoreService: service,
                authService: SkyGazeSampleAuthService(viewerID: viewerID),
                storageService: StorageService()
            )
        }

        /// 詳細画面（見本の板）を閉じた後の「読み直しの口」（本番は VM の refreshPost。見本は呼ばれた ID を数える）
        func recordDetailClosed(postID: String) {
            detailRefreshes.append(postID)
        }

        /// 起動の引数から見る人を読む（guest＝nil・own＝撮った人と同じ uid・それ以外と無いとき＝今までの `sampleViewerID`）
        private static func parseViewerID(from arguments: [String]) -> String? {
            switch argumentValue(after: viewerArgument, in: arguments) {
            case "guest":
                nil
            case "own":
                sampleAuthorID
            default:
                sampleViewerID
            }
        }

        /// 起動の引数で、名前の次に置かれた値（無ければ nil）
        private static func argumentValue(after name: String, in arguments: [String]) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }

        /// 今のページの種類（空だけ表示から見て、投稿のページか。本番と同じ純関数で決める）
        var currentPageKind: SkyGazeChromePageKind {
            SkyGazeChromePageKind.make(currentPage.map { page in
                var post: Post?
                if case let .post(id) = page {
                    post = postsByID[id]?.post
                }
                return SkyGazeViewPageContent.make(page: page, post: post)
            })
        }

        /// 写真・余白を 1 回押したとき（決まりは本番と同じ SkyGazeChromeRule）
        private func toggleChrome() {
            isChromeHidden = SkyGazeChromeRule.isHidden(
                after: .tap(pageKind: .post, isVoiceOverRunning: UIAccessibility.isVoiceOverRunning),
                wasHidden: isChromeHidden
            )
        }

        // MARK: - コメント（6.3・コメントの見本だけ）

        /// コメントのシートが持つ、コメントの読み書きの部品を作る（シートを開くたびに 1 回呼ばれる）
        ///
        /// 読み書きの偽物は、最初に呼ばれたときに 1 つ作り、後は使い回す（送ったコメントが、閉じて開き直しても残るように）。
        /// 見る人は `sampleViewerID` に固定（送ったコメントを「自分のコメント」として「…」から消せる）。
        func makeCommentViewModel() -> CommentViewModel {
            let service = commentService ?? SkyGazeSampleCommentService(
                postIDs: SkyGazePhotoSampleKind.allCases.map(\.postID),
                commentCount: Self.sampleCommentCount,
                authorID: Self.sampleAuthorID,
                authorName: Self.sampleAuthorName,
                onFetch: { [weak self] in
                    // 読んだ回数を計測に出す（ボタンを押すまで 0・開くたびに +1 になることを UI テストが見る）
                    self?.commentFetchCount += 1
                }
            )
            commentService = service
            return CommentViewModel(firestoreService: service, authService: SkyGazeSampleAuthService(viewerID: Self.sampleViewerID))
        }

        /// コメントを送れた・消せたときに、ボタンの件数を増減する（決まりは本番の VM と同じ `SkyGazeCommentCount`）
        /// - Parameters:
        ///   - postID: 投稿の ID
        ///   - delta: 増減（+1 か −1）
        func applyCommentCountChange(postID: String, delta: Int) {
            commentCounts[postID] = SkyGazeCommentCount.applying(delta, to: commentCounts[postID] ?? Self.sampleCommentCount)
        }

        /// 計測に出す、今のページの名前（無ければ "none"）
        var currentLabel: String {
            guard case let .post(id) = currentPage else { return "none" }
            return id
        }

        // MARK: - Private Methods

        /// 絵（種類と何枚目か）とやり直しの回数から、写真の読み先を作る
        ///
        /// 鍵は「起動ごとの頭＋種類」（複数枚の種類だけ、後ろに何枚目かを付けて枚ごとに分ける）。
        /// 失敗のページは、やり直しの回数が 0 のときは必ず失敗し、1 以上で読める
        /// （ページを作り直すと回数が 0 に戻るので、また失敗する。読めた後はメモリのキャッシュから出る）。
        /// 2 枚目が失敗する投稿（multi-fail）は、2 枚目だけが同じ動きをする。
        private nonisolated static func provider(
            for picture: SkyGazeSamplePicture,
            retryCount: Int,
            launchToken: String,
            slowSeconds: Double
        ) -> any ImageDataProvider {
            let kind = picture.kind
            var cacheKey = "SkyGazePhotoSample-\(launchToken)-\(kind.rawValue)"
            if kind.photoCount > 1 {
                cacheKey += "-\(picture.photoIndex + 1)"
            }
            switch kind {
            case .failOnce where retryCount == 0:
                return SkyGazeSampleFailingPhotoProvider(cacheKey: cacheKey)
            case .multiFail where picture.photoIndex == 1 && retryCount == 0:
                return SkyGazeSampleFailingPhotoProvider(cacheKey: cacheKey)
            case .slow:
                return SkyGazeSampleDrawnPhotoProvider(cacheKey: cacheKey, picture: picture, delaySeconds: slowSeconds)
            default:
                return SkyGazeSampleDrawnPhotoProvider(cacheKey: cacheKey, picture: picture, delaySeconds: 0)
            }
        }

        /// 遅いページの待つ秒数を読む（無い・読めない・負の数なら既定）
        private static func parseSlowSeconds(from arguments: [String]) -> Double {
            guard let index = arguments.firstIndex(of: slowSecondsArgument),
                  arguments.indices.contains(index + 1),
                  let value = Double(arguments[index + 1]),
                  value >= 0 else { return defaultSlowSeconds }
            return value
        }

        /// 最初に見せるページを読む（無い・読めない名前なら nil）
        private static func parseStartKind(from arguments: [String]) -> SkyGazePhotoSampleKind? {
            guard let index = arguments.firstIndex(of: startArgument),
                  arguments.indices.contains(index + 1) else { return nil }
            return SkyGazePhotoSampleKind(rawValue: arguments[index + 1])
        }
    }

    // MARK: - 見本の写真の読み先

    /// コードで描いた絵を返す読み先（通信しない。遅いページは待ってから返す）
    struct SkyGazeSampleDrawnPhotoProvider: ImageDataProvider {
        /// キャッシュの鍵
        let cacheKey: String
        /// 描く絵（種類と何枚目か）
        let picture: SkyGazeSamplePicture
        /// 返すまで待つ秒数（0 なら待たない）
        let delaySeconds: Double

        func data(handler: @escaping @Sendable (Result<Data, any Error>) -> Void) {
            // Kingfisher はここを main から呼ぶことがある。大きな絵を描くので、main を止めないよう裏で描く
            let picture = picture
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delaySeconds) {
                if let data = SkyGazeSampleDrawing.jpegData(for: picture) {
                    handler(.success(data))
                } else {
                    handler(.failure(SkyGazeSampleError.drawingFailed))
                }
            }
        }
    }

    /// 必ず失敗する読み先（失敗のページの、やり直す前）
    struct SkyGazeSampleFailingPhotoProvider: ImageDataProvider {
        /// キャッシュの鍵（読めたときと同じ鍵。読めた後は、キャッシュから出る）
        let cacheKey: String

        func data(handler: @escaping @Sendable (Result<Data, any Error>) -> Void) {
            DispatchQueue.global(qos: .userInitiated).async {
                handler(.failure(SkyGazeSampleError.intentionalFailure))
            }
        }
    }

    /// 見本の読み先の失敗
    enum SkyGazeSampleError: Error {
        /// 失敗のページで、わざと失敗させた
        case intentionalFailure
        /// 絵を描けなかった
        case drawingFailed
    }

    // MARK: - コメントの読み書きの偽物（6.3）

    /// コメントの読み書きの偽物 ⭐️（通信しない。コメントの見本だけ）
    ///
    /// `FirestoreServiceProtocol` の既定の実装は試験のターゲットにしか無いので、本物の `FirestoreService` を継承し、
    /// コメントの 3 つ（読む・送る・消す）と、送るときに呼ばれるプロフィールの読み込みだけを上書きする。
    /// ほかの処理は呼ばない（呼ばれたら本物へ行くが、`CommentViewModel` が呼ぶのはこの 4 つだけ）。
    /// 作るとき（親の初期化）は Firestore の入口を受け取るだけで、通信はしない。
    final class SkyGazeSampleCommentService: FirestoreService {
        /// 投稿ごとのコメント（新しい順）。`CommentViewModel` の呼び出しは主スレッドの外で走りうるので、鍵をかけて読み書きする
        private var commentsByPostID: [String: [Comment]]
        /// 鍵
        private let lock = NSLock()
        /// 読まれたときに呼ぶ（読んだ回数を計測に出すため）
        private let onFetch: @MainActor () -> Void

        /// 初期化
        /// - Parameters:
        ///   - postIDs: コメントを置く投稿の ID
        ///   - commentCount: 投稿ごとに置く見本のコメントの数（ボタンの件数の見本の値と合わせる）
        ///   - authorID: 見本のコメントを書いた人の uid（見ている人と違う値＝見本のコメントは「…」から消せない）
        ///   - authorName: 見本のコメントを書いた人の名前（人の名前に見えない文字）
        ///   - onFetch: 読まれたときに呼ぶ
        init(
            postIDs: [String],
            commentCount: Int,
            authorID: String,
            authorName: String,
            onFetch: @escaping @MainActor () -> Void
        ) {
            let now = Date()
            var commentsByPostID: [String: [Comment]] = [:]
            for postID in postIDs {
                // 新しい順に並べる（1 件目が一番新しい。数分ずつ古くする）
                commentsByPostID[postID] = (0 ..< commentCount).map { index in
                    Comment(
                        userId: authorID,
                        postId: postID,
                        content: "見本のコメント \(index + 1)",
                        createdAt: now.addingTimeInterval(-Double(index + 1) * 300),
                        authorName: authorName
                    )
                }
            }
            self.commentsByPostID = commentsByPostID
            self.onFetch = onFetch
            super.init()
        }

        /// コメントを読む（見本のコメントと、送ったコメントを返す。続きは無い）
        override func fetchComments(
            postId: String,
            limit _: Int,
            lastDocument _: DocumentSnapshot?
        ) async throws -> (comments: [Comment], lastDocument: DocumentSnapshot?, hasMore: Bool) {
            await onFetch()
            return (comments: withLock { commentsByPostID[postId] ?? [] }, lastDocument: nil, hasMore: false)
        }

        /// コメントを送る（先頭に足す。投稿の件数は持たない＝ボタンの件数は画面の側が増やす）
        override func addComment(
            postId: String,
            userId: String,
            content: String,
            authorName: String?,
            authorPhotoURL: String?
        ) async throws -> Comment {
            let comment = Comment(userId: userId, postId: postId, content: content, authorName: authorName, authorPhotoURL: authorPhotoURL)
            withLock { commentsByPostID[postId, default: []].insert(comment, at: 0) }
            return comment
        }

        /// コメントを消す
        override func deleteComment(commentId: String, postId: String, userId _: String) async throws {
            withLock { commentsByPostID[postId]?.removeAll { $0.id == commentId } }
        }

        /// 送るときの、見ている人のプロフィール（通信しない。名前とアイコンは無し＝コメントは「ユーザー」と出る）
        override func fetchUser(userId: String) async throws -> User {
            User(id: userId)
        }

        /// 鍵をかけて実行する
        private func withLock<T>(_ body: () -> T) -> T {
            lock.lock()
            defer { lock.unlock() }
            return body()
        }
    }

    /// 見ている人を固定する、認証の偽物 ⭐️（通信しない。コメントの見本と「…」のメニューの見本）
    ///
    /// `CommentViewModel`・`PostDetailViewModel` が呼ぶのは `currentUser()` だけ。ほかは呼ばれない見込みなので、失敗か何もしないにする。
    final class SkyGazeSampleAuthService: AuthServiceProtocol {
        /// 見ている人の uid（ゲストは nil。6.4 でゲストの見本のために nil も受けるようにした）
        private let viewerID: String?

        /// 初期化
        /// - Parameter viewerID: 見ている人の uid（ゲストは nil）
        init(viewerID: String?) {
            self.viewerID = viewerID
        }

        func signIn(email _: String, password _: String) async throws -> User {
            throw SkyGazeSampleError.intentionalFailure
        }

        func signUp(email _: String, password _: String) async throws -> User {
            throw SkyGazeSampleError.intentionalFailure
        }

        func signInAnonymously() async throws -> User {
            throw SkyGazeSampleError.intentionalFailure
        }

        func signOut() async throws {}

        func deleteAccount() async throws {}

        func reauthenticate(email _: String, password _: String) async throws {}

        func currentUser() -> User? {
            viewerID.map { User(id: $0) }
        }

        func observeAuthState() -> AsyncStream<User?> {
            let viewerID = viewerID
            return AsyncStream { continuation in
                continuation.yield(viewerID.map { User(id: $0) })
                continuation.finish()
            }
        }
    }

    // MARK: - 通報・ブロックの偽物（6.4）

    /// 偽の保存を失敗させるもの（起動の引数 `-SkyGazePhotoSampleMenuFail` の値）
    enum SkyGazeSampleMenuFailure: String {
        /// 通報の保存を失敗させる
        case report
        /// ブロックの保存を失敗させる
        case block
    }

    /// 偽の保存の失敗（理由の文は `localizedDescription` で「エラー」の本文に出る）
    struct SkyGazeSampleSafetyError: LocalizedError {
        /// 理由の文
        let message: String

        var errorDescription: String? {
            message
        }
    }

    /// 通報・ブロックの偽物 ⭐️（通信しない。「…」のメニューの見本だけ）
    ///
    /// 本物の `FirestoreService` を継承し、`PostDetailViewModel` の通報・ブロックが呼ぶ 2 つだけを上書きする（6.3 のコメントの偽物と同じ形）。
    /// 呼ばれた回数は、成功も失敗も数える（UI テストが「送った数」と「ゲストは 0」を見る）。
    final class SkyGazeSampleSafetyService: FirestoreService {
        /// 失敗させるもの（nil なら失敗させない）
        private let failure: SkyGazeSampleMenuFailure?
        /// 失敗させたときの理由の文
        private let failureMessage: String
        /// 通報が呼ばれたとき
        private let onReport: @MainActor () -> Void
        /// ブロックが呼ばれたとき
        private let onBlock: @MainActor () -> Void

        /// 初期化
        /// - Parameters:
        ///   - failure: 失敗させるもの
        ///   - failureMessage: 失敗させたときの理由の文
        ///   - onReport: 通報が呼ばれたとき
        ///   - onBlock: ブロックが呼ばれたとき
        init(
            failure: SkyGazeSampleMenuFailure?,
            failureMessage: String,
            onReport: @escaping @MainActor () -> Void,
            onBlock: @escaping @MainActor () -> Void
        ) {
            self.failure = failure
            self.failureMessage = failureMessage
            self.onReport = onReport
            self.onBlock = onBlock
            super.init()
        }

        /// 通報を「保存」する（通信しない。失敗させるときは投げる）
        override func reportPost(postId _: String, reporterId _: String, reportedUserId _: String, reason _: String) async throws {
            await onReport()
            if failure == .report {
                throw SkyGazeSampleSafetyError(message: failureMessage)
            }
        }

        /// ブロックを「保存」する（通信しない。失敗させるときは投げる）
        override func blockUser(userId _: String, blockedUserId _: String) async throws {
            await onBlock()
            if failure == .block {
                throw SkyGazeSampleSafetyError(message: failureMessage)
            }
        }
    }

    /// 「詳しく見る」で出す、詳細画面の代わりの板 ⭐️（通信しない。「…」のメニューの見本だけ）
    ///
    /// 本物の `PostDetailView` は LikeManager・FavoriteManager を環境から読み、開くとすぐ読みに行くので、見本では使わない。
    /// 見出しと「閉じる」だけ（本物と同じく、閉じるのは「閉じる」のボタン）。
    struct SkyGazeSampleDetailBoard: View {
        /// 開いた投稿
        let post: Post
        /// 板を開いたまま、後ろの今のページを次へ移す（音の見本だけ。nil ならボタンを出さない。7.3）
        var onAdvance: (@MainActor () -> Void)?
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            NavigationView {
                content
                    .navigationTitle("投稿詳細")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button("閉じる") { dismiss() }
                        }
                    }
            }
            .navigationViewStyle(.stack)
        }

        /// 板の中身（ボタンを出さないときは、今までと同じく文字だけ）
        @ViewBuilder
        private var content: some View {
            if let onAdvance {
                VStack(spacing: 24) {
                    boardText
                    Button("後ろを次の空へ") { onAdvance() }
                        .accessibilityIdentifier(Self.advanceButtonIdentifier)
                    Button("閉じて、少し後に後ろを次の空へ") { dismissThenAdvance(onAdvance) }
                        .accessibilityIdentifier(Self.dismissThenAdvanceButtonIdentifier)
                }
            } else {
                boardText
            }
        }

        /// 板の文字
        private var boardText: some View {
            Text("見本の詳細: \(post.id)")
                .accessibilityIdentifier(Self.boardIdentifier)
        }

        /// 板を閉じ始め、少し待ってから、後ろの今のページを次へ移す（7.3）
        ///
        /// 本番で、詳細の中のブロックの後に「閉じ始める → 後の Task でページが移る」となる順を真似る。
        /// 約 0.1 秒の待ちを入れるのは、閉じる動きの途中（始まりより後・終わりより前）でページが移る形を必ず作るため。
        /// 本番は待ちなしの Task の 1 跳びで、閉じ始めるのと同じ画面更新にまとまるかは未確認。
        /// - Parameter onAdvance: 後ろの今のページを次へ移す口
        private func dismissThenAdvance(_ onAdvance: @escaping @MainActor () -> Void) {
            dismiss()
            // 板が消えても取り消されない Task にする（`.task` だと、板と一緒に取り消されてページが移らないため）
            Task { @MainActor in
                do {
                    try await Task.sleep(nanoseconds: 100_000_000)
                } catch {
                    // この Task を取り消す所は無いので、ここには来ない見込み。来たら移さない（UI テストの前提の確かめで分かる）
                    return
                }
                onAdvance()
            }
        }

        /// 板の文字の識別子（UI テストが読む）
        static let boardIdentifier = "SkyGazeSampleDetail.board"
        /// 「後ろを次の空へ」のボタンの識別子（UI テストが押す。7.3）
        static let advanceButtonIdentifier = "SkyGazeSampleDetail.advanceButton"
        /// 「閉じて、少し後に後ろを次の空へ」のボタンの識別子（UI テストが押す。7.3）
        static let dismissThenAdvanceButtonIdentifier = "SkyGazeSampleDetail.dismissThenAdvanceButton"
    }

    // MARK: - 絵を描く

    /// 見本の絵を描いて JPEG にする（絵ごとに 1 回だけ描き、後は写しを返す）
    enum SkyGazeSampleDrawing {
        /// 描いた絵の置き場（絵＝種類と何枚目か、ごと。どのスレッドからも読めるよう、鍵をかけて持つ）
        private final class Store: @unchecked Sendable {
            private let lock = NSLock()
            private var dataByPicture: [SkyGazeSamplePicture: Data] = [:]

            func data(for picture: SkyGazeSamplePicture, make: () -> Data?) -> Data? {
                lock.lock()
                defer { lock.unlock() }
                if let data = dataByPicture[picture] {
                    return data
                }
                let data = make()
                dataByPicture[picture] = data
                return data
            }
        }

        /// 描いた絵の置き場
        private static let store = Store()

        /// 絵の JPEG（描けなければ nil）
        static func jpegData(for picture: SkyGazeSamplePicture) -> Data? {
            store.data(for: picture) { draw(picture) }
        }

        /// 全部の種類の絵（複数枚の種類は全部の枚目）を描いておく（見本を開いたときに 1 回。描いた後は写しを返すだけになる）
        static func prepareAll() {
            for kind in SkyGazePhotoSampleKind.allCases {
                for photoIndex in 0 ..< kind.photoCount {
                    _ = jpegData(for: SkyGazeSamplePicture(kind: kind, photoIndex: photoIndex))
                }
            }
        }

        /// 絵を描く（地の色・外周の白い枠・四隅の色違いの四角・真ん中の丸と十字・名前と大きさ）
        private static func draw(_ picture: SkyGazeSamplePicture) -> Data? {
            let kind = picture.kind
            let size = kind.pixelSize(photoIndex: picture.photoIndex)
            let format = UIGraphicsImageRendererFormat()
            // 1 ピクセル＝1 点で描く（絵のピクセルの大きさを pixelSize にそろえる）
            format.scale = 1
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: size, format: format)
            let image = renderer.image { context in
                let cgContext = context.cgContext
                let bounds = CGRect(origin: .zero, size: size)
                let shortSide = min(size.width, size.height)

                // 地の色
                kind.fillColor(photoIndex: picture.photoIndex).setFill()
                cgContext.fill(bounds)

                // 白い雲・夜の写真は地の色だけ（重ね表示が載る所に、ほかの色を置かない。sky-gaze 6.1）
                guard kind.drawsGuides else { return }

                // 外周の白い枠（端が切れると、枠が途切れて見える）
                let borderWidth = shortSide * 0.03
                UIColor.white.setStroke()
                cgContext.setLineWidth(borderWidth)
                cgContext.stroke(bounds.insetBy(dx: borderWidth / 2, dy: borderWidth / 2))

                // 四隅の色違いの四角（左上 赤・右上 緑・左下 青・右下 黄）
                let markSize = shortSide * 0.16
                let marks: [(CGPoint, UIColor)] = [
                    (CGPoint(x: 0, y: 0), .systemRed),
                    (CGPoint(x: size.width - markSize, y: 0), .systemGreen),
                    (CGPoint(x: 0, y: size.height - markSize), .systemBlue),
                    (CGPoint(x: size.width - markSize, y: size.height - markSize), .systemYellow),
                ]
                for (origin, color) in marks {
                    color.setFill()
                    cgContext.fill(CGRect(origin: origin, size: CGSize(width: markSize, height: markSize)))
                }

                // 真ん中の丸と十字
                let center = CGPoint(x: bounds.midX, y: bounds.midY)
                let radius = shortSide * 0.12
                UIColor.black.setStroke()
                cgContext.setLineWidth(shortSide * 0.015)
                cgContext.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                cgContext.move(to: CGPoint(x: center.x - radius * 1.4, y: center.y))
                cgContext.addLine(to: CGPoint(x: center.x + radius * 1.4, y: center.y))
                cgContext.move(to: CGPoint(x: center.x, y: center.y - radius * 1.4))
                cgContext.addLine(to: CGPoint(x: center.x, y: center.y + radius * 1.4))
                cgContext.strokePath()

                // 名前と大きさ（真ん中の丸の上）
                let text = "\(kind.title(photoIndex: picture.photoIndex)) \(Int(size.width))×\(Int(size.height))" as NSString
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: shortSide * 0.07),
                    .foregroundColor: UIColor.black,
                ]
                let textSize = text.size(withAttributes: attributes)
                text.draw(
                    at: CGPoint(x: center.x - textSize.width / 2, y: center.y - radius * 1.6 - textSize.height),
                    withAttributes: attributes
                )
            }
            return image.jpegData(compressionQuality: 0.9)
        }
    }

    // MARK: - 計測の表示

    /// 左上の計測の表示（値ごとに識別子を付け、値の文字だけを読めるようにする）
    private struct SkyGazePhotoSampleHUD: View {
        // MARK: - Properties

        @ObservedObject var model: SkyGazePhotoSampleModel
        /// 画面の安全領域の枠（画面の座標）
        let safeAreaFrame: CGRect
        /// ページごとの、くるくるが画面に出た回数（`SkyGazeSlideDiagnostics` の写し。知らせが来るたびに写す）
        @State private var spinnerCounts: [String: Int] = SkyGazeSlideDiagnostics.spinnerAppearCounts

        // MARK: - Body

        var body: some View {
            VStack(alignment: .leading, spacing: 1) {
                row("今", model.currentLabel, key: "current")
                row("安全領域", safeAreaText, key: "safeArea")
                row("くるくる", spinnerCountsText, key: "spinnerCounts")
                if model.showsOverlay {
                    // 空だけ表示か（6.2。本物のタブバーの代わりの目印。重ね表示の見本だけ出す＝今までの見本の計測は変えない）
                    row("空だけ", model.isChromeHidden ? "hidden" : "shown", key: "chromeHidden")
                }
                if model.showsComments {
                    // コメントを読んだ回数（6.3。コメントの見本だけ出す）。
                    // 識別子は DEBUG の入口の起動の引数の文字を含まない形にする（指揮の指示・2026-12-24）
                    row("コメント読み", "\(model.commentFetchCount)", identifier: Self.commentFetchCountIdentifier)
                }
                if model.showsOverlay {
                    // 「…」のメニューの見本の計測（6.4）。識別子は DEBUG の入口の起動の引数の文字を含まない形にする
                    row("メニュー", menuText, identifier: Self.menuCountsIdentifier)
                }
                if let sound = model.sound, let catalog = model.soundCatalog {
                    // 音の部品の計測（7.3。音の見本の引数があるときだけ出す）
                    SkyGazeSampleSoundHUD(sound: sound, catalog: catalog)
                }
            }
            .font(.caption2.monospacedDigit())
            .foregroundColor(.white)
            .padding(6)
            .background(Color.black.opacity(0.55))
            .cornerRadius(6)
            .padding(.horizontal, 8)
            .onReceive(NotificationCenter.default.publisher(for: SkyGazeSlideDiagnostics.didChangeNotification)) { _ in
                spinnerCounts = SkyGazeSlideDiagnostics.spinnerAppearCounts
            }
        }

        // MARK: - Private

        /// ページごとのくるくるの数の文字（"名前:回数" をカンマでつなぐ。全部のページを種類の順に出す）
        private var spinnerCountsText: String {
            SkyGazePhotoSampleKind.allCases
                .map { "\($0.postID):\(spinnerCounts[$0.postID] ?? 0)" }
                .joined(separator: ",")
        }

        /// 安全領域の枠の文字（"x,y,幅,高さ"。小数 2 桁）
        private var safeAreaText: String {
            String(
                format: "%.2f,%.2f,%.2f,%.2f",
                Double(safeAreaFrame.minX),
                Double(safeAreaFrame.minY),
                Double(safeAreaFrame.width),
                Double(safeAreaFrame.height)
            )
        }

        /// 1 行（見出しと値。値の Text にだけ識別子を付ける）
        private func row(_ title: String, _ value: String, key: String) -> some View {
            row(title, value, identifier: "SkyGazePhotoSample.\(key)")
        }

        /// 1 行（識別子をそのまま渡す形。6.3 で足した行に使う）
        private func row(_ title: String, _ value: String, identifier: String) -> some View {
            HStack(spacing: 4) {
                Text(title)
                Text(value)
                    .accessibilityIdentifier(identifier)
            }
        }

        /// 計測の「コメント読み」の識別子（6.3。UI テストが読む）
        static let commentFetchCountIdentifier = "SkyGazeSampleComments.fetchCount"

        /// 計測の「メニュー」の識別子（6.4。UI テストが読む）
        static let menuCountsIdentifier = "SkyGazeSampleMenu.counts"

        /// 計測の「メニュー」の文字（"report=通報の数;block=ブロックの数;notices=知らせの uid（カンマ区切り）;refresh=読み直しの ID（カンマ区切り）"）
        private var menuText: String {
            "report=\(model.reportAttempts);block=\(model.blockAttempts);"
                + "notices=\(model.blockedNotices.joined(separator: ","));refresh=\(model.detailRefreshes.joined(separator: ","))"
        }
    }
#endif
