// ⭐️ 読み取り口が受け付けるクエリと集計の形の閉じた集合（タスク 7.1・15.1・23.1・31.1・要件 1.4・4.1・4.2・7.19・10.2・10.4・10.5・12.3）
package com.yoshidometoru.soramoyou.data.remote.read

import com.yoshidometoru.soramoyou.contract.PostId
import com.yoshidometoru.soramoyou.contract.Uid
import com.yoshidometoru.soramoyou.contract.model.SkyType
import com.yoshidometoru.soramoyou.contract.model.TimeOfDay
import com.yoshidometoru.soramoyou.data.model.FollowListKind
import com.yoshidometoru.soramoyou.data.remote.RawDocument
import java.time.Instant

/**
 * 読み取り口（[FirestoreReader.query]）が受け付けるクエリの形（設計書の QuerySpec。:681）。
 * 形は sealed の閉じた集合で表す（要件 1.4：定義済みのインデックスがあるクエリだけを投げる）。
 * 形ごとの条件・並び順・件数は [DefaultFirestoreReader] の計画（[QueryPlan]）にだけ書く。
 *
 * M1 では公開投稿のフィード（設計書のクエリ×インデックス表の 1）を、M2 で自分の投稿と他人の公開投稿（表の 2・3。タスク 15.1）を置いた。
 * M5 で、退会の取得（表の 6〜9。タスク 31.1）として [DrainByField]・[AllOwned] を足した。
 * 組1 で、ギャラリー・検索・カレンダーの形（[GalleryPosts] から [OwnPostsForCalendar] まで）を足した。どれも firestore.indexes.json に今ある
 * インデックスにそのまま当たる（QuerySpecIndexTest が確かめる。エミュレータはインデックスの不足を教えてくれない）。
 *
 * 続きの起点（`after`）は、同じ形のクエリのページから得たものだけを渡す。
 */
sealed interface QuerySpec {

    /**
     * 公開投稿のフィード：`posts` の `visibility == public` を `createdAt` の新しい順に [PAGE_SIZE] 件（要件 4.1・4.2）。
     * インデックスは複合 `visibility+createdAt`（iOS の firestore.indexes.json:3-16。iOS の同じ形は FirestoreService.swift:278-286）。
     *
     * 件数は引数にせず固定する（設計書 :682 は引数だが、形を閉じた集合に限る趣旨に合わせて 20 件に固定した）。
     *
     * @property after 続きの起点（前のページの [RawPage.cursor]）。null なら先頭から。
     */
    data class PublicFeed(val after: RawCursor?) : QuerySpec {
        companion object {
            /** 1 ページの件数（iOS のフィードと同じ 20 件。要件 4.1）。 */
            const val PAGE_SIZE: Int = 20
        }
    }

    /**
     * 自分の投稿：`posts` の `userId == uid` を、公開範囲で絞らずに `createdAt` の新しい順に [PAGE_SIZE] 件（要件 10.2）。
     * インデックスは複合 `userId+createdAt`（iOS の firestore.indexes.json:17-30。iOS の同じ形は FirestoreService.swift:413-420）。
     * 非公開・フォロワー限定の投稿も含むので、rules（`isOwner`）が通るのは [uid] がログイン中の本人のときだけである。
     *
     * @property uid ログイン中のユーザーの uid。
     * @property after 続きの起点（前のページの [RawPage.cursor]）。null なら先頭から。
     */
    data class OwnPosts(val uid: Uid, val after: RawCursor?) : QuerySpec {
        companion object {
            /** 1 ページの件数（iOS の ProfileViewModel.postsPageSize と同じ 50 件。2026-10-06 ユーザー判断）。 */
            const val PAGE_SIZE: Int = PROFILE_POSTS_PAGE_SIZE
        }
    }

    /**
     * 他人の公開投稿：`posts` の `visibility == public` かつ `userId == uid` を `createdAt` の新しい順に [PAGE_SIZE] 件（要件 10.4・10.5）。
     * インデックスは複合 `visibility+userId+createdAt`（iOS の firestore.indexes.json:45-62。iOS の同じ形は FirestoreService.swift:481-490）。
     *
     * 公開範囲を指定する引数は持たせない。公開範囲の条件を外したクエリは、rules が非公開の投稿を含みうるものとして
     * クエリ全体を拒否するので（要件 10.5）、この形からは外せないようにしている。
     *
     * @property uid プロフィールを開いた相手の uid。
     * @property after 続きの起点（前のページの [RawPage.cursor]）。null なら先頭から。
     */
    data class UserPublicPosts(val uid: Uid, val after: RawCursor?) : QuerySpec {
        companion object {
            /** 1 ページの件数（iOS の UserProfileViewModel の `limit: 50` と同じ。2026-10-06 ユーザー判断）。 */
            const val PAGE_SIZE: Int = PROFILE_POSTS_PAGE_SIZE
        }
    }

    /**
     * 退会で空にする取得：[target] のコレクションから、[uid] に関わる文書を先頭から [PAGE_SIZE] 件取る（設計書のクエリ×インデックス表の 6・7。要件 12.3）。
     * 呼び出し側は、取れた文書を消してから**同じ形で先頭から取り直し**、空になるまで繰り返す。そのため続きの起点（`after`）は持たない。
     * 並び順は付けない（付けると複合インデックスが要り、deploy 漏れで退会が丸ごと失敗する経路が増える。iOS FirestoreService.swift:956-958）。
     *
     * 組み合わせは [DrainTarget] に閉じ、件数は [PAGE_SIZE] に固定する（要件 1.4）。
     *
     * **取得元は常にサーバー**（呼び出し側が [ReadSource.DEFAULT] を渡しても [DefaultFirestoreReader] が SERVER にする）。
     * 通信が切れたときにキャッシュの一部を「全部消えた」と誤認して、残りを消さずに退会を終えないため（iOS FirestoreService.swift:960-965）。
     *
     * @property target 取る対象（コレクションと、uid を照合するフィールドの組）。
     * @property uid 退会するユーザーの uid（ログイン中の本人）。
     */
    data class DrainByField(val target: DrainTarget, val uid: Uid) : QuerySpec {
        companion object {
            /**
             * 1 回に取る件数（iOS の followsPageSize・reactionsPageSize と同じ 50 件）。
             * follows の rules は list に `request.query.limit <= 50` を課し、上限なしの取得は拒否される（firestore.rules の follows の list）。
             */
            const val PAGE_SIZE: Int = 50
        }
    }

    /**
     * 退会で消す、自分の文書の全件取得：[collection] の [uid] の文書を、件数の上限なしで全て取る（設計書の表の 8・9。要件 12.3）。
     * iOS も投稿・下書き・お気に入りは上限なしで取って一括削除する（FirestoreService.swift:925-941）。続きの起点は持たず、並び順も付けない。
     *
     * 取得元は [DrainByField] と同じ理由で**常にサーバー**。全件の取りこぼしは、投稿が退会後も公開のまま見え続ける実害になる
     * （iOS FirestoreService.swift:920-921）。
     *
     * @property collection 取る対象のコレクション。
     * @property uid 退会するユーザーの uid（ログイン中の本人）。
     */
    data class AllOwned(val collection: OwnedCollection, val uid: Uid) : QuerySpec

    /**
     * ギャラリーの新着：公開の投稿を、時間帯・空の種類（どちらも null なら絞らない）で絞り、`createdAt` の新しい順に [PAGE_SIZE] 件。
     * iOS の同じ形は PostQueryBuilder.swift:102-131（buildGalleryQuery）で、件数は GalleryViewModel.swift:100（30 件）。
     * インデックスは絞り方で変わる：`visibility+createdAt`・`visibility+timeOfDay+createdAt`・`visibility+skyType+createdAt`・
     * `visibility+timeOfDay+skyType+createdAt`（4 つともある）。
     *
     * @property after 続きの起点。null なら先頭から。
     */
    data class GalleryPosts(val timeOfDay: TimeOfDay?, val skyType: SkyType?, val after: RawCursor?) : QuerySpec {
        companion object {
            /** 1 ページの件数（iOS の GalleryViewModel の pageSize と同じ 30 件）。 */
            const val PAGE_SIZE: Int = 30
        }
    }

    /**
     * ギャラリーの人気：公開の投稿を `likesCount` の多い順に [GalleryPosts.PAGE_SIZE] 件。インデックスは複合 `visibility+likesCount`。
     * 絞り込みは受け取らない。iOS も絞り込み中は新着に固定する（インデックスを増やさないため：GalleryViewModel.swift:180-185）。
     */
    data class GalleryPopular(val after: RawCursor?) : QuerySpec

    /**
     * ギャラリーの「色で探す」：公開の投稿のうち `skyColors` に [color] を含むものを、`createdAt` の新しい順に全部。
     * iOS の同じ形は FirestoreService.swift:885-893（searchByColor）で、**件数の上限が無い**（続きも読まない）。
     * インデックスは複合 `visibility+skyColors+createdAt`。
     *
     * @property color `#0000FF` の形の文字（SkyColorPreset の hex）。完全一致で探す。
     */
    data class GalleryColor(val color: String) : QuerySpec

    /**
     * ランキングの元になる、[from] から [to] までに押されたいいねを、新しい順に最大 [LIMIT] 件。
     * iOS の同じ形は FirestoreService.swift:1365-1372（fetchLikes(from:to:limit:)）で、件数は RankingService.swift:59。
     * 範囲も並びも `createdAt` だけなので、単一フィールドの自動のインデックスで足りる。ここに等値の条件を足さないこと。
     */
    data class LikesInPeriod(val from: Instant, val to: Instant) : QuerySpec {
        companion object {
            /** 読む件数の上限（iOS の likeReadLimit と同じ 3000 件。達したら期間の古い側を数え漏らしている）。 */
            const val LIMIT: Int = 3000
        }
    }

    /**
     * 検索：公開の投稿を [condition] で絞り、`createdAt` の新しい順に [LIMIT] 件（続きは読まない）。
     * iOS の同じ形は PostQueryBuilder.swift:42-86（buildSearchQuery）で、件数は SearchViewModel.swift:68。
     *
     * ⚠️ iOS は「ハッシュタグ＋時間帯」「ハッシュタグ＋空の種類」も 1 つの問い合わせにするが、その組み合わせのインデックスは
     * firestore.indexes.json に無いので、形を作っていない。タグで読んで端末側で絞る（searchPlanOf。利用者の決定 2026-12-23）。
     */
    data class SearchPosts(val condition: SearchCondition) : QuerySpec {
        companion object {
            /** 読む件数の上限（iOS と同じ 50 件）。 */
            const val LIMIT: Int = 50
        }
    }

    /**
     * タグ詳細：公開の投稿のうち `hashtags` に [tag] を含むものを、`createdAt` の新しい順に [PAGE_SIZE] 件。
     * iOS の同じ形は TagFeedService.swift の fetchPostsByHashtag で、件数は TagDetailViewModel.swift の pageSize。
     * インデックスは複合 `visibility+hashtags+createdAt`。
     *
     * @property tag `#` を含まない、投稿に保存されたままの文字（完全一致なので、小文字にするなどの変更をしない）。
     * @property after 続きの起点。null なら先頭から。
     */
    data class TagPosts(val tag: String, val after: RawCursor?) : QuerySpec {
        companion object {
            /** 1 ページの件数（iOS と同じ 20 件）。 */
            const val PAGE_SIZE: Int = 20
        }
    }

    /**
     * 空カレンダー・連続日数・過去の今日の元になる、自分の投稿：公開範囲で絞らずに `createdAt` の新しい順に最大 [LIMIT] 件（続きは読まない）。
     * iOS も同じ 1 回の取得から出す（CalendarDiaryViewModel.swift・OnThisDayViewModel.swift の fetchLimit。形は FirestoreService.swift:469-474）。
     * [OwnPosts] と同じく、rules が通るのは [uid] がログイン中の本人のときだけ。インデックスは複合 `userId+createdAt`。
     */
    data class OwnPostsForCalendar(val uid: Uid) : QuerySpec {
        companion object {
            /** 読む件数の上限（iOS と同じ 1000 件。達したら古い投稿が欠ける）。 */
            const val LIMIT: Int = 1000
        }
    }

    /**
     * ある人のフォロワー・フォロー中の一覧：`follows` を、[kind] が FOLLOWERS なら `followeeId == owner`、FOLLOWING なら
     * `followerId == owner` で絞り、`createdAt` の新しい順に [PAGE_SIZE] 件（要件 3.1・3.15）。
     * iOS の同じ形は FollowRepository.swift の fetchFollowers・fetchFollowing。
     * インデックスは複合 `followeeId+createdAt`・`followerId+createdAt`（2 つともある）。
     *
     * **取得元は常にサーバー**（通信が切れたときにキャッシュを読んで「0 件で成功」にしないため）。
     *
     * @property owner 一覧の持ち主の uid。
     * @property after 続きの起点。null なら先頭から。
     */
    data class Follows(val kind: FollowListKind, val owner: Uid, val after: RawCursor?) : QuerySpec {
        companion object {
            /** 1 ページの件数。follows の list の上限（50 件）以内。 */
            const val PAGE_SIZE: Int = 30
        }
    }

    // ── 組4（あなた向け・反応してくれた人・お気に入り・コメント）。5 つとも取得元は常にサーバー ──

    /**
     * この人たちの公開投稿：`posts` の `visibility == public` かつ `userId` が [uids] のどれかを、`createdAt` の新しい順に [PAGE_SIZE] 件。
     * iOS の同じ形は ForYouFeedSourceBuilder.swift。インデックスは複合 `visibility+userId+createdAt`。
     *
     * @property uids 1〜[MAX_ANY_OF] 人。31 人以上は呼ぶ側が `chunked(MAX_ANY_OF)` で分け、0 人なら呼ばない。
     * @property after 続きの起点。null なら先頭から。
     */
    data class PublicPostsByUsers(val uids: List<Uid>, val after: RawCursor?) : QuerySpec {
        init {
            requireAnyOfSize(uids.size)
        }

        companion object {
            /** 1 ページの件数（iOS のあなた向けと同じ 20 件）。 */
            const val PAGE_SIZE: Int = 20
        }
    }

    /**
     * このタグのどれかが付いた公開投稿：`posts` の `visibility == public` かつ `hashtags` に [tags] のどれかを含むものを、
     * `createdAt` の新しい順に [PAGE_SIZE] 件。iOS の同じ形は ForYouFeedSourceBuilder.swift。
     * インデックスは複合 `visibility+hashtags+createdAt`。
     *
     * @property tags 1〜[MAX_ANY_OF] 個。`#` を含まない、投稿に保存されたままの文字。
     * @property after 続きの起点。null なら先頭から。
     */
    data class PublicPostsByTags(val tags: List<String>, val after: RawCursor?) : QuerySpec {
        init {
            requireAnyOfSize(tags.size)
        }

        companion object {
            /** 1 ページの件数（iOS のあなた向けと同じ 20 件）。 */
            const val PAGE_SIZE: Int = 20
        }
    }

    /**
     * この投稿たちへのいいね：`likes` の `postId` が [postIds] のどれかを、最大 [LIMIT] 件（続きは読まない）。
     * 並び順は付けない（付けると複合インデックスが要る）。件数が [LIMIT] に達したら、数え漏らしている。
     *
     * @property postIds 1〜[MAX_ANY_OF] 件。
     */
    data class LikesOnPosts(val postIds: List<PostId>) : QuerySpec {
        init {
            requireAnyOfSize(postIds.size)
        }

        companion object {
            /** 読む件数の上限。 */
            const val LIMIT: Int = 500
        }
    }

    /**
     * 自分のお気に入り：`users/{uid}/favorites` を `createdAt`（保存した日時）の新しい順に [PAGE_SIZE] 件。
     * 条件が無く並びも 1 項目だけなので、単一フィールドの自動のインデックスで足りる。
     *
     * @property uid ログイン中のユーザーの uid。
     * @property after 続きの起点。null なら先頭から。
     */
    data class Favorites(val uid: Uid, val after: RawCursor?) : QuerySpec {
        companion object {
            /** 1 ページの件数（iOS の FavoritesViewModel と同じ 30 件）。 */
            const val PAGE_SIZE: Int = 30
        }
    }

    /**
     * 投稿のコメント：`comments` の `postId == postId` を `createdAt` の新しい順に [PAGE_SIZE] 件。
     * インデックスは複合 `postId+createdAt`。
     *
     * @property after 続きの起点。null なら先頭から。
     */
    data class Comments(val postId: PostId, val after: RawCursor?) : QuerySpec {
        companion object {
            /** 1 ページの件数。 */
            const val PAGE_SIZE: Int = 20
        }
    }

    companion object {
        /** 「どれかに当たる」条件（`in`・`array-contains-any`）に並べられる値の数の上限（Firestore の決まり）。 */
        const val MAX_ANY_OF: Int = 30
    }
}

/** 「どれかに当たる」条件の値の数 [size] が 1〜[QuerySpec.MAX_ANY_OF] であることを確かめる。 */
private fun requireAnyOfSize(size: Int) {
    require(size in 1..QuerySpec.MAX_ANY_OF) { "値の数が 1〜${QuerySpec.MAX_ANY_OF} でない: $size" }
}

/**
 * [QuerySpec.SearchPosts] の絞り方。インデックスのある、条件 1 つの形だけを置く。
 * iOS でハッシュタグと色の両方を選んだときは、[Hashtag] で読んでから端末の側で色を絞る（PostQueryBuilder.swift:53-56・:149-155）。
 */
sealed interface SearchCondition {
    /** `hashtags` に [tag] を含む（`#` を含まない文字。完全一致）。インデックスは複合 `visibility+hashtags+createdAt`。 */
    data class Hashtag(val tag: String) : SearchCondition

    /** `skyColors` に [color] を含む（`#0000FF` の形。完全一致）。インデックスは複合 `visibility+skyColors+createdAt`。 */
    data class Color(val color: String) : SearchCondition

    /** 時間帯。インデックスは複合 `visibility+timeOfDay+createdAt`。 */
    data class ByTimeOfDay(val timeOfDay: TimeOfDay) : SearchCondition

    /** 空の種類。インデックスは複合 `visibility+skyType+createdAt`。 */
    data class BySkyType(val skyType: SkyType) : SearchCondition
}

/**
 * [QuerySpec.DrainByField] が取る対象。コレクション名と照合するフィールド名は [DefaultFirestoreReader] の計画（[QueryPlan]）にだけ書く。
 * 名前は退会の段階（contract の `DeletionStage`）に揃えてある。
 */
enum class DrainTarget {
    /** 自分がフォローした側：`follows` の `followerId == uid`。 */
    FOLLOWS_AS_FOLLOWER,

    /** 自分がフォローされた側：`follows` の `followeeId == uid`。 */
    FOLLOWS_AS_FOLLOWEE,

    /** 自分が付けたいいね：`likes` の `userId == uid`。 */
    LIKES,

    /** 自分が書いたコメント：`comments` の `userId == uid`。 */
    COMMENTS,
}

/** [QuerySpec.AllOwned] が取る対象のコレクション（設計書の OwnedCollection）。コレクション名は [DefaultFirestoreReader] の計画にだけ書く。 */
enum class OwnedCollection {
    /** 自分の投稿：`posts` の `userId == uid`。 */
    POSTS,

    /** 自分の下書き：`drafts` の `userId == uid`。 */
    DRAFTS,

    /** 自分のお気に入り：`users/{uid}/favorites` の全件。 */
    FAVORITES,
}

/** プロフィールの投稿一覧（自分・他人）の 1 ページの件数。2 つの形で同じ値を使うため 1 か所に置く。 */
private const val PROFILE_POSTS_PAGE_SIZE: Int = 50

/**
 * 読み取り口（[FirestoreReader.count]）が受け付ける集計の形（設計書の CountSpec。:688）。[QuerySpec] と同じく閉じた集合で表す（要件 1.4）。
 * 集計は常にサーバーで行い、ドキュメントの中身は読まない（件数だけ。取得の上限に左右されない）。
 * 形ごとの条件は [DefaultFirestoreReader] の計画（[CountPlan]）にだけ書く。
 *
 * M4 で、投稿数の数え直し（タスク 23.1）に使う 2 つを置いた。どちらも等値の条件だけなので複合インデックスは要らない
 * （iOS が本番で同じ形を実行している：FirestoreService.swift:678-684）。
 */
sealed interface CountSpec {

    /**
     * 自分の全投稿数：`posts` の `userId == uid` を、公開範囲で絞らずに数える（設計書のクエリ×インデックス表の 4。要件 7.19）。
     * 非公開・フォロワー限定の投稿も含むので、rules（`isOwner`）が通るのは [uid] がログイン中の本人のときだけである。
     *
     * @property uid ログイン中のユーザーの uid。
     */
    data class OwnPosts(val uid: Uid) : CountSpec

    /**
     * 自分の公開投稿数：`posts` の `userId == uid` かつ `visibility == public` を数える（表の 5。要件 7.19）。
     * 公開プロフィール（他人に見せる値）に書く数なので、非公開・フォロワー限定の投稿の件数を含めない。
     *
     * @property uid ログイン中のユーザーの uid。
     */
    data class OwnPublicPosts(val uid: Uid) : CountSpec

    /**
     * 自分の投稿 1 件がサーバーにあるか（1 か 0）：`posts` の `userId == uid` かつ文書 ID が [postId] のものを数える。
     * 文書を読む方法（get）では、無い文書の読み取りも rules が断るので、「無い」と「読めない」を区別できない。
     * 集計なら、無ければ 0、読めなければ失敗になる。端末のキャッシュや、まだ送っていない書き込みも結果に混ざらない。
     *
     * @property uid ログイン中のユーザーの uid。
     */
    data class OwnPost(val uid: Uid, val postId: PostId) : CountSpec
}

/**
 * 読み取りの取得元（設計書 :689）。SERVER はキャッシュを使わない（退会の取得などで、キャッシュの一部を全件と誤認しないため）。
 * 退会の取得（[QuerySpec.DrainByField]・[QuerySpec.AllOwned]）とフォローの一覧（[QuerySpec.Follows]）、
 * 組4 の 5 つの形（[QuerySpec.PublicPostsByUsers] から [QuerySpec.Comments] まで）は、ここで何を渡しても SERVER で読む。
 */
enum class ReadSource { DEFAULT, SERVER }

/**
 * 続きの起点。前のページの最後の 1 件（変換前の生のドキュメント）を指す。
 * 中身は SDK のスナップショットだが、SDK の型を外に出さないよう不透明な値として持つ（[FirebaseFirestoreReadClient] だけが戻す）。
 * 作れるのはこのモジュールの中（読み取り口）だけで、等しさは同じ値かどうか（同一性）で決まる。
 */
class RawCursor internal constructor(internal val token: Any)

/**
 * クエリの結果（設計書の RawPage）。表示用への変換はしない（投稿は PostDocumentReader。タスク 7.2）。
 *
 * @property documents 変換前の生のドキュメントの列（クエリの順）。
 * @property cursor 最後の 1 件を起点とするカーソル。結果が 0 件なら null。
 *   変換できずに飛ばす投稿も含めた生の最後の 1 件なので、末尾が壊れた投稿でも同じページを読み直さない（設計書「フィード読み込み」）。
 */
class RawPage(val documents: List<RawDocument>, val cursor: RawCursor?)
