//
//  SkyGazeOverlay.swift
//  Soramoyou
//
//  「空を仰ぐ」の重ね表示（撮った人・札・いいね・コメント・お気に入り） ⭐️（sky-gaze 6.1・要件 6・13.2・13.4）
//
//  置き場所（design.md「画面の形 — 要件 6・7」の絵）:
//  - 右の縦の列: いいね（件数つき）→ コメント（件数つき）→ お気に入り（件数なし）
//  - 左下: 撮った人（丸いアイコン＋名前）→ その下に札（時間帯・空の種類・場所）→ その下に曲名と音のボタン（7.3。部品は `SkyGazeSoundButton.swift`）
//  全部を安全領域の中に置く（タブバー・ノッチ・ホームバーに重ねない。要件 6.8）。上の段（何枚目かのドット ●○○・6.4 の「…」）には置かない。
//
//  何を出すか（撮った人を出すか・名前・札の並び・場所の文字・読み上げの名前）は、純関数 `SkyGazeOverlayContent` の 1 か所で決める
//  （`SkyGazeViewContent` と同じ作り方。単体の試験 `SkyGazeOverlayContentTests` で固定する）。
//
//  値の受け取り方:
//  この重ね表示は、縦のページ送り（`SkyGazePager`。UIKit の包み）の 1 ページの中に載る。ページの中身は別の UIHostingController に
//  載るので、SwiftUI の `@EnvironmentObject`（LikeManager・FavoriteManager）は、ここまで届かない見込み。
//  そこで、ここでは `@EnvironmentObject` を読まず、いいね済みか・件数・押したときの処理を、全部「値とクロージャ」で受け取る
//  （外の `SkyGazeView` が環境から読んで渡す。`PostLikeButton`・`PostFavoriteButton` も、もともと値で受ける部品）。
//
//  指を奪わない:
//  ボタンと撮った人の欄だけが指を受ける。札は `allowsHitTesting(false)` にし、空いている所に `contentShape` や色の下地を敷かない。
//  縦の払い・横の払い（複数枚の横めくり）・写真の 1 回押し（空だけ表示）が、下の写真へ届くようにするため。
//
//  見た目（2026-12-23 利用者の決定）: 札は半透明の黒い丸い札に白い文字。右のボタンは白いアイコンと数字に影だけ（板や丸い下地は敷かない）。
//  撮った人の名前は白い文字に影。上下の黒い薄い幕は 1 枚の中身（`SkyGazeSlideView` の `showsScrims`）のまま。
//
//  文字の大きさが最大（アクセシビリティの大きさ）のとき（design.md 234 行・要件 13.4）:
//  札を 1 行に減らし、左下の欄は収まらなければスクロールできる形にする。右の列とは横に並べるので、重ならない。
//
//  本番の画面でも使うので `#if DEBUG` では包まない。
//  ⚠️ 型の名前と識別子には、DEBUG の入口の起動の引数の文字を入れない（`SkyGazeView.swift` の冒頭と同じ決まり）。
//

import SwiftUI

// MARK: - 何を出すか（純関数）

/// 重ね表示に何を出すか ⭐️（投稿・撮った人・見る人から決める純関数の結果）
///
/// View を使わない・副作用の無い値にして、単体の試験で「何を出すか」を固定する。
struct SkyGazeOverlayContent: Equatable {
    // MARK: - Types

    /// 撮った人の欄に出すもの
    struct Author: Equatable {
        /// 出す名前（プロフィールが引けない・名前が空なら「ユーザー」）
        let name: String
        /// アイコンの URL の文字（引けない・無いなら nil。nil なら既定のアイコン）
        let photoURL: String?
        /// 押したらプロフィールを開くか（自分の投稿は開かない。HomeView・TagDetailView と同じ方針）
        let opensProfile: Bool

        /// 撮った人を読むときの言葉（「投稿者 名前」。開けるかどうかに関わらず同じ）
        ///
        /// 重ね表示の読み上げの名前（下の `accessibilityLabel`）と、VoiceOver で進んだ先の知らせ（6.6 の `SkyGazeVoiceOverRule`）が
        /// 同じ言葉を使うよう、ここ 1 か所で作る。
        var spokenName: String {
            "投稿者 \(name)"
        }

        /// 読み上げの名前（開けるときは HomeView のカードの撮った人の欄と同じ文）
        var accessibilityLabel: String {
            opensProfile ? "\(spokenName) のプロフィールを開く" : spokenName
        }
    }

    /// 札の種類（並ぶ順もこの順。design.md の絵の「夕方 夕焼け 東京都 渋谷区」）
    enum TagKind: String, Equatable, CaseIterable {
        /// 時間帯
        case timeOfDay
        /// 空の種類
        case skyType
        /// 場所（都道府県と市区町村だけ）
        case place
    }

    /// 札 1 枚
    struct Tag: Equatable {
        /// 札の種類
        let kind: TagKind
        /// 札の文字
        let text: String
        /// 札のアイコン（SF Symbols の名前）
        let systemImage: String
    }

    // MARK: - Properties

    /// 撮った人の欄（nil なら欄そのものを出さない＝ゲスト。要件 10.5）
    let author: Author?
    /// 札（投稿に保存されている物だけ。要件 6.5）
    let tags: [Tag]

    // MARK: - Constants

    /// 撮った人のプロフィールが引けないときの名前（design.md「状態」の「ユーザー」と既定のアイコン）
    static let fallbackAuthorName = "ユーザー"
    /// 場所の札のアイコン（HomeView のカードの位置情報と同じ）
    static let placeSystemImage = "location.fill"

    // MARK: - 決める（純関数）

    /// 投稿・撮った人・見る人から、重ね表示に何を出すかを決める（副作用なし）
    /// - Parameters:
    ///   - post: この 1 枚の投稿
    ///   - author: 撮った人の公開プロフィール（`SkyGazeViewModel.author(for:)` の結果。まだ・読めない・ゲストは nil）
    ///   - viewerId: 見ている人の uid（ゲストは nil）
    /// - Returns: 出すもの
    nonisolated static func make(post: Post, author: PublicProfile?, viewerId: String?) -> SkyGazeOverlayContent {
        SkyGazeOverlayContent(
            author: makeAuthor(post: post, author: author, viewerId: viewerId),
            tags: makeTags(post: post)
        )
    }

    /// 撮った人の欄を決める
    ///
    /// - ゲスト（`viewerId` が nil）: 欄そのものを出さない（Firestore のルールで、ゲストは公開プロフィールを読めないため。要件 10.5）
    /// - ログイン中でプロフィールが引けない・名前が空: 「ユーザー」と既定のアイコン（design.md「状態」）
    /// - 自分の投稿: 押してもプロフィールを開かない（HomeView.swift・TagDetailView.swift の onAuthorTapped と同じ方針）
    /// - Parameters:
    ///   - post: この 1 枚の投稿
    ///   - author: 撮った人の公開プロフィール
    ///   - viewerId: 見ている人の uid（ゲストは nil）
    /// - Returns: 撮った人の欄。ゲストなら nil
    nonisolated static func makeAuthor(post: Post, author: PublicProfile?, viewerId: String?) -> Author? {
        guard let viewerId else { return nil }
        let name = nonEmpty(author?.displayName) ?? fallbackAuthorName
        return Author(
            name: name,
            photoURL: nonEmpty(author?.photoURL),
            opensProfile: post.userId != viewerId
        )
    }

    /// 札を決める（投稿に保存されている物だけを、時間帯 → 空の種類 → 場所 の順に）
    ///
    /// アイコンと名前は HomeView のカードと同じ物（`TimeOfDay`・`SkyType` の `iconName`・`displayName`）。
    /// - Parameter post: この 1 枚の投稿
    /// - Returns: 札（何も保存されていなければ空）
    nonisolated static func makeTags(post: Post) -> [Tag] {
        var tags: [Tag] = []
        if let timeOfDay = post.timeOfDay {
            tags.append(Tag(kind: .timeOfDay, text: timeOfDay.displayName, systemImage: timeOfDay.iconName))
        }
        if let skyType = post.skyType {
            tags.append(Tag(kind: .skyType, text: skyType.displayName, systemImage: skyType.iconName))
        }
        if let place = placeText(prefecture: post.location?.prefecture, city: post.location?.city) {
            tags.append(Tag(kind: .place, text: place, systemImage: placeSystemImage))
        }
        return tags
    }

    /// 場所の文字（「都道府県 市区町村」の形）
    ///
    /// 片方しか無ければある方だけ。どちらも無ければ nil（場所の札を出さない）。
    /// 目印の名前（`landmark`）と緯度・経度は受け取らない（要件 6.6。引数に無いので、ここからは出せない）。
    /// 空白だけの文字は「無い」と同じに扱う（空の札を出さないため）。
    /// - Parameters:
    ///   - prefecture: 都道府県
    ///   - city: 市区町村
    /// - Returns: 場所の文字。どちらも無ければ nil
    nonisolated static func placeText(prefecture: String?, city: String?) -> String? {
        let parts = [nonEmpty(prefecture), nonEmpty(city)].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " ")
    }

    /// いいねのボタンの読み上げの名前（例: 「いいね、128 件」）
    nonisolated static func likeAccessibilityLabel(count: Int) -> String {
        "いいね、\(count) 件"
    }

    /// いいねのボタンに足す読み上げの印（付いているときだけ「選択済み」。付いていなければ何も足さない）
    ///
    /// 名前（「いいね、128 件」）は変えず、付いているかは印で伝える（2026-12-23 指揮の決定）。`PostLikeButton` の中は変えない。
    /// - Parameter isLiked: いいね済みか
    /// - Returns: 足す印
    nonisolated static func likeAccessibilityTraits(isLiked: Bool) -> AccessibilityTraits {
        isLiked ? .isSelected : []
    }

    /// コメントのボタンの読み上げの名前（例: 「コメント、3 件」）
    nonisolated static func commentAccessibilityLabel(count: Int) -> String {
        "コメント、\(count) 件"
    }

    // MARK: - Private

    /// 前後の空白を除いて、空なら nil にする
    private nonisolated static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

// MARK: - 重ね表示

/// 「空を仰ぐ」の重ね表示 ⭐️
///
/// 1 枚の中身（`SkyGazeSlideView`）の上に、同じ大きさで重ねる。ここでは `@EnvironmentObject` を読まない（ファイルの冒頭の説明）。
struct SkyGazeOverlay: View {
    // MARK: - Properties

    /// この 1 枚の投稿の ID（識別子に入れる。縦のページ送りは前後のページも木に載せるので、隣のページのボタンと取り違えないため）
    let postID: String
    /// 何を出すか（純関数 `SkyGazeOverlayContent.make` の結果）
    let content: SkyGazeOverlayContent
    /// いいね済みか
    let isLiked: Bool
    /// 出すいいね数
    let likeCount: Int
    /// 出すコメント数
    let commentCount: Int
    /// お気に入り済みか
    let isFavorited: Bool
    /// いいねを押したとき
    let onLike: () -> Void
    /// コメントを押したとき（外の `SkyGazeView` がコメントのシートを開く。ゲストにはシートを開かず、案内を出す）
    let onComment: () -> Void
    /// お気に入りを押したとき
    let onFavorite: () -> Void
    /// 撮った人の名前かアイコンを押したとき（プロフィールを開ける欄のときだけ呼ぶ）
    let onAuthor: () -> Void
    /// 右上の「…」のメニューに並べる項目（`SkyGazePostMenuContent.items` の結果。空なら「…」を出さない。sky-gaze 6.4）
    let menuItems: [SkyGazePostMenuItem]
    /// 「…」のメニューの項目を押したとき（sky-gaze 6.4）
    let onMenuItem: (SkyGazePostMenuItem) -> Void
    /// 曲名と音のボタンに出す値（曲が無い・取り下げ済み・引けなかった投稿は nil＝何も出さない。sky-gaze 7.3）
    let sound: SkyGazeOverlaySound?
    /// 音のボタンを押したとき（sky-gaze 7.3）
    let onSound: () -> Void

    /// 文字の大きさの設定（アクセシビリティの大きさのときは、撮った人の名前を 2 行まで出し、左下の欄の高さの上限を上げる）
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // MARK: - Body

    var body: some View {
        // GeometryReader は安全領域の中の大きさを受け取る（ignoresSafeArea を付けないので、タブバー・ノッチ・ホームバーに重ねない）。
        // GeometryReader も HStack も、何も描かない所は指を受けない（下の写真へ届く）
        GeometryReader { proxy in
            HStack(alignment: .bottom, spacing: SkyGazeOverlayMetrics.columnSpacing) {
                leftColumn(maxHeight: proxy.size.height * leftColumnMaxHeightRatio)
                    .frame(maxWidth: .infinity, alignment: .bottomLeading)
                rightColumn
            }
            .padding(.horizontal, SkyGazeOverlayMetrics.edgePadding)
            .padding(.bottom, SkyGazeOverlayMetrics.edgePadding)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
        }
        // 右上の「…」（sky-gaze 6.4。design.md の図どおり、ドットと同じ上の段・安全領域の中）。
        // 重ね表示の一部なので、空だけ表示では外の SkyGazeChromeFade でほかのボタンと一緒に消える（押せない）。
        // 全面の入れ物に contentShape は付けない（付けると、何も描いていない所の指が下の写真へ届かなくなる）
        .overlay(alignment: .topTrailing) {
            if !menuItems.isEmpty {
                SkyGazePostMenuButton(postID: postID, items: menuItems, onSelect: onMenuItem)
                    .padding(.trailing, SkyGazeOverlayMetrics.edgePadding)
            }
        }
    }

    // MARK: - 左下（撮った人・札）

    /// 左下の欄の高さの上限の割合（文字がアクセシビリティの大きさのときだけ、少し高くする）
    private var leftColumnMaxHeightRatio: CGFloat {
        dynamicTypeSize.isAccessibilitySize
            ? SkyGazeOverlayMetrics.leftColumnMaxHeightRatioForAccessibilitySizes
            : SkyGazeOverlayMetrics.leftColumnMaxHeightRatio
    }

    /// 左下の欄（撮った人 → 札）
    ///
    /// 収まるときはそのまま、収まらないとき（文字が最大など）だけスクロールできる形にする（`ViewThatFits`。iOS 16 から）。
    /// 収まるときにスクロールを木に置かないのは、置くとその所から始めた縦の払いをスクロールが取ってしまうため。
    /// - Parameter maxHeight: 欄の高さの上限（画面の上の段＝ドット・「…」に届かないように）
    private func leftColumn(maxHeight: CGFloat) -> some View {
        ViewThatFits(in: .vertical) {
            leftStack
            ScrollView(.vertical, showsIndicators: true) {
                leftStack
            }
        }
        .frame(maxHeight: maxHeight, alignment: .bottomLeading)
    }

    /// 撮った人・札・曲名と音のボタンを縦に並べたもの
    private var leftStack: some View {
        VStack(alignment: .leading, spacing: SkyGazeOverlayMetrics.leftColumnSpacing) {
            if let author = content.author {
                authorRow(author)
            }
            if !content.tags.isEmpty {
                tagRow
            }
            // 曲名と音のボタン（sky-gaze 7.3）。曲を出せない投稿では、並びの間も空けない
            if let sound {
                SkyGazeSoundRow(postID: postID, sound: sound, onTap: onSound)
            }
        }
    }

    /// 撮った人の欄（丸いアイコン＋名前。開けるときだけボタン）
    @ViewBuilder
    private func authorRow(_ author: SkyGazeOverlayContent.Author) -> some View {
        if author.opensProfile {
            Button(action: onAuthor) {
                authorLabel(author)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(author.accessibilityLabel)
            .accessibilityIdentifier(Self.authorIdentifier(postID: postID))
        } else {
            // 自分の投稿: 押しても何も起きないので、ボタンにせず指も受けない（下の写真へ届く）
            authorLabel(author)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(author.accessibilityLabel)
                .accessibilityIdentifier(Self.authorIdentifier(postID: postID))
                .allowsHitTesting(false)
        }
    }

    /// 撮った人の欄の中身（44pt の高さ以上。押せる範囲は中身の四角）
    private func authorLabel(_ author: SkyGazeOverlayContent.Author) -> some View {
        HStack(spacing: 8) {
            SkyGazeOverlayAvatar(photoURL: author.photoURL)
                .frame(width: SkyGazeOverlayMetrics.avatarSize, height: SkyGazeOverlayMetrics.avatarSize)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 1))
                .accessibilityHidden(true)
            Text(author.name)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundColor(.white)
                // 文字が最大のときは 2 行まで（それより長い名前は切る）
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .shadow(
                    color: PostReactionOverlayMetrics.shadowColor,
                    radius: PostReactionOverlayMetrics.shadowRadius,
                    x: 0,
                    y: PostReactionOverlayMetrics.shadowYOffset
                )
        }
        .frame(minWidth: PostReactionOverlayMetrics.minTapSize, minHeight: PostReactionOverlayMetrics.minTapSize, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// 札の列（指を受けない）
    ///
    /// 横に並べ、収まらなければ縦に積む（`ViewThatFits`）。文字が最大のときも同じ。
    /// 前は、文字が最大のとき横 1 行に固定していて、文字が途中で切れて読めなかった（2026-12-30 利用者の決定で変更）。
    private var tagRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SkyGazeOverlayMetrics.tagSpacing) {
                tagChips
            }
            VStack(alignment: .leading, spacing: SkyGazeOverlayMetrics.tagSpacing) {
                tagChips
            }
        }
        // 縦に積んでも左下の欄（画面の半分弱）を埋めないよう、文字の大きさに上限を付ける（曲の失敗の文と同じ上限）
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        // 札は押せない。指を受けないので、ここから始めた縦・横の払いと写真の 1 回押しは下へ届く
        .allowsHitTesting(false)
    }

    /// 札を 1 枚ずつ（半透明の黒い丸い札に白い文字。2026-12-23 利用者の決定）
    private var tagChips: some View {
        ForEach(content.tags, id: \.kind) { tag in
            HStack(spacing: 4) {
                Image(systemName: tag.systemImage)
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
                Text(tag.text)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(Color.black.opacity(SkyGazeOverlayMetrics.tagBackgroundOpacity))
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(Self.tagIdentifier(postID: postID, kind: tag.kind))
        }
    }

    // MARK: - 右の列（いいね・コメント・お気に入り）

    /// 右の縦の列（どれも 44pt 四方以上・白いアイコンと数字に影だけ）
    private var rightColumn: some View {
        VStack(spacing: SkyGazeOverlayMetrics.rightColumnSpacing) {
            // いいね: 色と触覚の決まりがある共通の部品。読み上げの名前は外から付ける（`.card`・`.detail` の読み上げは変えない）
            PostLikeButton(isLiked: isLiked, count: likeCount, style: .overlay, action: onLike)
                .accessibilityLabel(SkyGazeOverlayContent.likeAccessibilityLabel(count: likeCount))
                // 付いているときだけ「選択済み」の印を足す（名前は変えない）
                .accessibilityAddTraits(SkyGazeOverlayContent.likeAccessibilityTraits(isLiked: isLiked))
                .accessibilityIdentifier(Self.likeButtonIdentifier(postID: postID))
            commentButton
            // お気に入り: 読み上げの名前は部品の中の「お気に入りに追加／お気に入りから外す」のまま
            PostFavoriteButton(isFavorited: isFavorited, style: .overlay, action: onFavorite)
                .accessibilityIdentifier(Self.favoriteButtonIdentifier(postID: postID))
        }
    }

    /// コメントのボタン（アイコンの下に件数。見た目の数は `.overlay` のいいねと同じ）
    private var commentButton: some View {
        Button(action: onComment) {
            VStack(spacing: PostReactionOverlayMetrics.iconCountSpacing) {
                Image(systemName: "bubble.right")
                    .font(PostReactionOverlayMetrics.iconFont)
                Text("\(commentCount)")
                    .font(PostReactionOverlayMetrics.countFont)
            }
            .foregroundColor(.white)
            .shadow(
                color: PostReactionOverlayMetrics.shadowColor,
                radius: PostReactionOverlayMetrics.shadowRadius,
                x: 0,
                y: PostReactionOverlayMetrics.shadowYOffset
            )
            // 44pt 四方の枠と contentShape は label の中に付ける（押せる範囲を広げるため）
            .frame(minWidth: PostReactionOverlayMetrics.minTapSize, minHeight: PostReactionOverlayMetrics.minTapSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SkyGazeOverlayContent.commentAccessibilityLabel(count: commentCount))
        .accessibilityIdentifier(Self.commentButtonIdentifier(postID: postID))
    }

    // MARK: - 識別子（UI テストが読む）

    /// いいねのボタン
    static func likeButtonIdentifier(postID: String) -> String {
        "SkyGazeOverlay.likeButton.\(postID)"
    }

    /// コメントのボタン
    static func commentButtonIdentifier(postID: String) -> String {
        "SkyGazeOverlay.commentButton.\(postID)"
    }

    /// お気に入りのボタン
    static func favoriteButtonIdentifier(postID: String) -> String {
        "SkyGazeOverlay.favoriteButton.\(postID)"
    }

    /// 撮った人の欄
    static func authorIdentifier(postID: String) -> String {
        "SkyGazeOverlay.author.\(postID)"
    }

    /// 札 1 枚（種類ごと）
    static func tagIdentifier(postID: String, kind: SkyGazeOverlayContent.TagKind) -> String {
        "SkyGazeOverlay.tag.\(kind.rawValue).\(postID)"
    }
}

// MARK: - 撮った人のアイコン

/// 撮った人の丸いアイコン（HomeView のカードの撮った人の欄と同じ読み方）
///
/// 読むのは `StorageImageURL.url(from:)` を通った URL だけ（通らない URL は読まずに既定のアイコン）。
private struct SkyGazeOverlayAvatar: View {
    /// アイコンの URL の文字（nil なら既定のアイコン）
    let photoURL: String?

    var body: some View {
        if let url = StorageImageURL.url(from: photoURL) {
            AsyncImage(url: url) { phase in
                switch phase {
                case let .success(image):
                    image.resizable().scaledToFill()
                default:
                    placeholder
                }
            }
        } else {
            placeholder
        }
    }

    /// 既定のアイコン（読めない・読み込み中・URL が無い）
    private var placeholder: some View {
        Circle()
            .fill(.ultraThinMaterial)
            .overlay(
                Image(systemName: "person.fill")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.8))
            )
    }
}

// MARK: - 見た目の数

/// 重ね表示の置き場所と大きさの数
enum SkyGazeOverlayMetrics {
    /// 安全領域の端から離す幅（pt。左右と下）
    static let edgePadding: CGFloat = 12
    /// 左下の欄と右の列の間（pt。横に並べるので、ここが空く＝重ならない）
    static let columnSpacing: CGFloat = 12
    /// 右の列のボタンの間（pt）
    static let rightColumnSpacing: CGFloat = 12
    /// 左下の欄の、撮った人と札の間（pt）
    static let leftColumnSpacing: CGFloat = 6
    /// 札の間（pt）
    static let tagSpacing: CGFloat = 6
    /// 撮った人のアイコンの大きさ（pt）
    static let avatarSize: CGFloat = 32
    /// 札の後ろの黒の濃さ（HomeView のカードの写真の左下の印と同じ 0.5）
    static let tagBackgroundOpacity: Double = 0.5
    /// 左下の欄の高さの上限（安全領域の高さに対する割合。上の段のドット・「…」に届かないように）
    static let leftColumnMaxHeightRatio: CGFloat = 0.45
    /// 文字がアクセシビリティの大きさのときの、左下の欄の高さの上限（同じ割合）。
    /// 札を縦に積む分だけ高くなり、0.45 だと小さい画面（幅 375pt・高さ 667pt）で一番下の曲名と音のボタンが切れたため（2026-12-30 利用者の決定）
    static let leftColumnMaxHeightRatioForAccessibilitySizes: CGFloat = 0.52
}
