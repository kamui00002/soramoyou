//
// そらもよう 運営の道具 — 通報された投稿の判断の部品（純関数）⭐️
//
// 通報された投稿を、運営者が 1 行ずつの命令で隠す・戻す・消すための道具（scripts/post-admin.js）が使う、
// 判断の部品。仕様は .kiro/specs/post-moderation/（design.md の「postModerationCore（純関数）」と
// 「写真 1 枚の移し方・戻し方」）。
//
// 主な部品は次のとおり（写真の集め方・置き場所の名前の行き来・続きからの判定・鍵の付け替え・中身の指紋・
// 今の結果・24 時間の期限・合言葉）。
//   - collectPhotos(postData, { ownerId, postId, bucketName })
//       投稿の文書から、その投稿者の写真の置き場所を集める。形が合わない物は、位置の名前だけを skipped に入れる。
//   - heldPathOf(originalPath, { ownerId, postId })
//       元の場所の名前 → 運営だけの場所の名前。形が合わなければ null。
//   - originalPathOf(heldPath)
//       運営だけの場所の名前 → 元の場所の名前。形が違えば null。
//   - fingerprintFields(postData)（作業 2.2）
//       投稿の文書の最上位の項目ごとの指紋（sha256 の 16 進 64 桁）。likesCount・commentsCount・visibility は入れない。
//   - diffFields(before, after)（作業 2.2）
//       指紋 2 つを比べた、違う項目。知っている名前（Post.swift の 28 項目）だけを返し、ほかは数だけ。
//   - decidePhotoStep({ direction, original, held, recordedState })（作業 2.2）
//       写真 1 枚の状態の表。元の場所と運営だけの場所に実在するかで、次にすることを決める。
//   - heldCustom(custom) / restoredCustom(custom)（作業 2.2）
//       移す・戻すときのカスタム属性（読み取り用の鍵を別名に持ちかえる・元に戻す）。
//   - latestResult({ reports, record })（作業 2.3・4.1a）
//       通報と控えのうち、最後に書いた結果（今の結果）。同じ時刻で食い違う・値が壊れているときは hold（保全中）。
//   - deadlineOf(reports)（作業 2.3）
//       結果の無い通報のうち、いちばん早いものの 24 時間の期限（ミリ秒）。無ければ null。
//   - confirmWord(purpose, { objects, fieldHashes })（作業 2.3）
//       消す・戻すの合言葉（16 進の小文字 8 桁）。対象の写真の置き場所と世代・文書の指紋から作る。
//
// ⚠️ ここに置くのは純関数（入力だけで答えが決まる処理）だけ。firebase-admin などは読まない。読むのは node:crypto だけ。
//    firebase-admin に触れないのは、① 単体の試験を Firebase 無しで流すため、② このファイルを読んだだけで
//    本番へつながる道を作らないため（firebase-admin を読むのは、柵を通った後の post-admin.js の main だけ）。
// ⚠️ skipped には「位置の名前」（例: images[0].url）だけを入れる。置き場所・URL・ファイル名・uid の値は、
//    1 文字も入れない（design.md「守る境界」: 写真の URL・鍵の値を画面・ログ・控えに出さない）。
//    TypeError の文も固定の文言にし、渡された値を入れない。
// ⚠️ 置き場所の形は、文字の一致（split("/") と Set）だけで見る。正規表現は使わない。
//
// 試験: node --test scripts/postModerationCore.test.js（リポジトリの直下で。ネットに出ない。
//   U3 と、作業 2.3 の U5・U6・U7 の一部は、functions の firebase-admin/firestore の型を借りる。通信はしない）。
//   functions/package.json の lint と test にも登録してある（functions の npm test でも流れる）。
//

"use strict";

// 指紋（sha256）を作るためだけに読む。ほかは何も読まない（冒頭の注記）。
const { createHash } = require("node:crypto");

// MARK: - 定数

/** 今の形（4 段）の 1 段目に来てよい種類。大文字や似た名前は通さない（Set.has は完全一致）。 */
const CURRENT_KINDS = new Set(["posts", "thumbnails", "originals"]);

/**
 * 古い形（3 段）の 1 段目に来てよい種類。2026-01-16 より前の投稿には、元の写真（originals）が無いので入れない。
 * （design.md「写真 1 枚の移し方・戻し方」の古い形は `{posts|thumbnails}/{uid}/{ファイル名}` だけ。）
 */
const LEGACY_KINDS = new Set(["posts", "thumbnails"]);

/** 今の形の 3 段目に来てよい公開範囲。完全一致。 */
const VISIBILITIES = new Set(["public", "followers", "private"]);

/** 運営だけの場所の 1 段目。 */
const HELD_ROOT = "moderation";

/** 解いてよい URL のホスト（StorageImageURL.swift の productionHost と同じ）。 */
const STORAGE_HOST = "firebasestorage.googleapis.com";

/** TypeError の文言（固定。渡された値を入れない＝値がログや画面に出ないため）。 */
const MESSAGES = Object.freeze({
  postData: "postModerationCore: 投稿の中身（postData）は、配列でないオブジェクトにする",
  collectOptions: "postModerationCore: collectPhotos の 2 つ目の引数は { ownerId, postId, bucketName } のオブジェクトにする",
  heldOptions: "postModerationCore: heldPathOf の 2 つ目の引数は { ownerId, postId } のオブジェクトにする",
  ownerId: "postModerationCore: ownerId は、空でなく / を含まない文字列にする",
  postId: "postModerationCore: postId は、空でなく / を含まない文字列にする",
  bucketName: "postModerationCore: bucketName は、空でない文字列にする",
  // 以下は作業 2.2 の分
  decideInput: "postModerationCore: decidePhotoStep の引数は { direction, original, held, recordedState } のオブジェクトにする",
  direction: 'postModerationCore: direction は "hold" か "restore" にする',
  original: "postModerationCore: original は、無いときは null、あるときは配列でないオブジェクトにする",
  held: "postModerationCore: held は、無いときは null、あるときは配列でないオブジェクトにする",
  heldCustomField: "postModerationCore: held.custom は、配列でないオブジェクトにする",
  custom: "postModerationCore: カスタム属性（custom）は、配列でないオブジェクトにする",
  fieldHashes: "postModerationCore: diffFields の引数は、項目の名前 → 指紋の、配列でないオブジェクトにする",
  // 以下は作業 2.3 の分
  // 作業 4.1a で latestResult の引数を { reports, record } にした（通報は ReportSnap で受ける）
  latestInput: "postModerationCore: latestResult の引数は { reports, record } の、配列でないオブジェクトにする",
  latestReports: "postModerationCore: latestResult の reports は、配列にする",
  latestReport: "postModerationCore: latestResult の reports の要素は、data が配列でないオブジェクトの { data, createTime, updateTime } にする",
  latestRecord: "postModerationCore: latestResult の record は、控えが無いときは null、あるときは配列でないオブジェクトにする",
  reports: "postModerationCore: deadlineOf の引数は、配列にする",
  report: "postModerationCore: deadlineOf の配列の要素は、{ data, createTime, updateTime } の配列でないオブジェクトにする",
  reportData: "postModerationCore: deadlineOf の要素の data は、配列でないオブジェクトにする",
  receivedReport: "postModerationCore: receivedTimeOf の引数は、{ data, createTime, updateTime } の配列でないオブジェクトにする",
  // 作業 7.2 の分
  writtenReport: "postModerationCore: writtenAfterCreation の引数は、{ data, createTime, updateTime } の配列でないオブジェクトにする",
  purpose: 'postModerationCore: confirmWord の purpose は "delete" か "accept" にする',
  confirmOptions: "postModerationCore: confirmWord の 2 つ目の引数は { objects, fieldHashes } のオブジェクトにする",
  objects: "postModerationCore: confirmWord の objects は、配列にする",
  object: "postModerationCore: confirmWord の objects の要素は、path と generation が空でない文字列のオブジェクトにする",
  confirmFieldHashes: "postModerationCore: confirmWord の fieldHashes は、null か、値が全部文字列の配列でないオブジェクトにする",
});

/** 移す・戻すの向き（decidePhotoStep の direction）。完全一致。 */
const DIRECTIONS = new Set(["hold", "restore"]);

/**
 * 読み取り用の鍵のカスタム属性の名前。Firebase Storage は、この値を写真の URL の token として受け付ける。
 * 運営だけの場所の写真にこの名前で鍵が残っていると、URL を知っている人が読めてしまう（要件 4.2）。
 */
const DOWNLOAD_TOKENS_KEY = "firebaseStorageDownloadTokens";

/**
 * 運営だけの場所で、鍵の値を持っておく別名のカスタム属性の名前（design.md「写すときの決まり」の 3）。
 * この名前では URL の token として受け付けられないので、移した先は読めない。戻すときに元の名前へ戻す。
 */
const HELD_TOKENS_KEY = "heldDownloadTokens";

/**
 * 指紋に入れない項目（design.md「restore」の「同じ」・要件 3.6）。
 * いいねとコメントの数はほかの人の操作で変わり、visibility は道具自身が private に書き換えるため、比べない。
 */
const UNFINGERPRINTED_FIELDS = new Set(["likesCount", "commentsCount", "visibility"]);

/**
 * diffFields が名前を返してよい項目（知っている名前）。
 * 出どころ: Soramoyou/Soramoyou/Models/Post.swift の toFirestoreData（124 行目から）が、投稿の文書に書く 28 項目。
 * これ以外の名前は、だれかが文書に足した物かもしれず、名前そのものに値が入っていることもあるので、数だけを返す。
 * 見分けは Set.has（完全一致）で行う。オブジェクトの添字で引くと、__proto__・constructor・toString のような
 * prototype の名前が「ある」と読めてしまうため。
 */
const KNOWN_POST_FIELDS = new Set([
  "postId",
  "userId",
  "images",
  "visibility",
  "likesCount",
  "commentsCount",
  "createdAt",
  "updatedAt",
  "caption",
  "mood",
  "frameId",
  "frameCaption",
  "frameTextColorHex",
  "frameFontStyle",
  "musicTrackId",
  "postKind",
  "collageLayout",
  "panelLabels",
  "hashtags",
  "location",
  "skyColors",
  "capturedAt",
  "timeOfDay",
  "skyType",
  "colorTemperature",
  "originalImages",
  "editSettings",
  "editRecipeV1",
]);

/** 欄の値が「無い」（欄が無い・null・空文字）ことを表す印。 */
const ABSENT = Symbol("absent");

/** 欄の値が文字列でない（形が合わない）ことを表す印。 */
const INVALID = Symbol("invalid");

/**
 * 結果（reviewResult）として受け付ける 3 種類（作業 2.3・design.md「Data Models」の reports の 2 項目）。
 * 見分けは Set.has（完全一致）。大文字・前後の空白・文字列でない値は、どれも「壊れた値」になる。
 */
const REVIEW_RESULTS = new Set(["no_violation", "violation", "hold"]);

/** 壊れた値・同じ時刻の食い違いのときに返す結果（保全中＝戻す・消すを断る側）。 */
const HOLD_RESULT = "hold";

/** 1 秒のナノ秒の数。読める時刻の nanoseconds は 0 以上、これ未満。 */
const NANOS_PER_SECOND = 1e9;

/** 1 ミリ秒のナノ秒の数（ミリ秒へは切り捨てで直す）。 */
const NANOS_PER_MILLI = 1e6;

/** 期限の長さ（受け付けた時刻から 24 時間・ミリ秒）。 */
const DEADLINE_MS = 24 * 60 * 60 * 1000;

/** 合言葉の用途（confirmWord の purpose）。完全一致。先頭に入れて、delete 用と accept 用を別の値にする。 */
const CONFIRM_PURPOSES = new Set(["delete", "accept"]);

/** 合言葉の長さ（sha256 の 16 進の頭から取る桁数）。 */
const CONFIRM_WORD_LENGTH = 8;

// MARK: - 型

/**
 * @typedef {"posts"|"thumbnails"|"originals"} PhotoKind
 * @typedef {"public"|"followers"|"private"} Visibility
 * @typedef {{ kind: PhotoKind, path: string, heldPath: string }} PhotoRef
 * @typedef {"planned"|"moved"|"missing"} PhotoState
 * @typedef {{ path: string, generation: string, size: number, crc32c: string, md5Hash: string|null,
 *   headers: { contentType?: string, cacheControl?: string, contentDisposition?: string,
 *              contentEncoding?: string, contentLanguage?: string },
 *   custom: Record<string, string> }} PhotoObject
 *   写真 1 枚の属性（scripts/postModerationStorage.js の stat が返す形）。
 * @typedef {"no_violation"|"violation"|"hold"} ReviewResult
 *   結果の 3 種類（作業 2.3）。
 * @typedef {{ data: Record<string, unknown>, createTime: unknown, updateTime: unknown }} ReportSnap
 *   通報 1 件（作業 4.1a）。data は reports の文書の中身（data()）、createTime・updateTime はスナップショットの
 *   作成時刻・更新時刻（読めるかは readTime で見る）。
 */

/**
 * 読める時刻の、秒とナノ秒の組（作業 2.3。このファイルの中だけで使う）。
 * @typedef {{ seconds: number, nanoseconds: number }} ReadTime
 */

/**
 * 元の場所を読み解いた結果（このファイルの中だけで使う）。
 * @typedef {{ kind: PhotoKind, visibility: Visibility|null, fileName: string }} ParsedOriginalPath
 *   visibility が null なのは、公開範囲の段が無い古い形（3 段）。
 */

// MARK: - 小さな確かめ

/**
 * 配列でないオブジェクトかどうか。
 * typeof は null と配列にも "object" を返すので、両方を外す（Firestore の map は、ここでは素のオブジェクトで来る）。
 *
 * @param {unknown} value
 * @returns {boolean}
 */
function isRecord(value) {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

/**
 * 置き場所の 1 段に入る ID（ownerId・postId）を確かめる。
 * "/" を含む値を通すと、段の数が変わって元の場所へ戻せなくなる（往復が壊れる）ので断る。
 *
 * @param {unknown} value
 * @param {string} message 投げる TypeError の固定の文言
 */
function assertSegmentId(value, message) {
  if (typeof value !== "string" || value === "" || value.includes("/")) {
    throw new TypeError(message);
  }
}

/**
 * 置き場所を "/" で分ける。空の段が 1 つでもあれば null（先頭・末尾の "/" や "//" を通さない）。
 *
 * @param {unknown} path
 * @returns {string[]|null}
 */
function splitSegments(path) {
  if (typeof path !== "string" || path === "") return null;
  const segments = path.split("/");
  for (const segment of segments) {
    if (segment === "") return null;
  }
  return segments;
}

// MARK: - 置き場所の形

/**
 * 元の場所の名前を読み解く。形は 2 つだけ（design.md「写真 1 枚の移し方・戻し方」）。
 *   - 今の形（4 段）: {posts|thumbnails|originals}/{uid}/{public|followers|private}/{ファイル名}
 *   - 古い形（3 段）: {posts|thumbnails}/{uid}/{ファイル名}
 * 2 段目が ownerId でなければ null（ほかの人の写真を、この投稿の写真として動かさないため）。
 * 段の数がちょうど合うことを見る。iOS の AccountStoragePaths を手本にしつつ、古い形（3 段）も受け付ける。
 *
 * @param {unknown} path
 * @param {string} ownerId 投稿者の uid
 * @returns {ParsedOriginalPath|null}
 */
function parseOriginalPath(path, ownerId) {
  const segments = splitSegments(path);
  if (segments === null) return null;
  if (segments.length === 4) {
    const [kind, uid, visibility, fileName] = segments;
    if (!CURRENT_KINDS.has(kind)) return null;
    if (uid !== ownerId) return null;
    if (!VISIBILITIES.has(visibility)) return null;
    return { kind: /** @type {PhotoKind} */ (kind), visibility: /** @type {Visibility} */ (visibility), fileName };
  }
  if (segments.length === 3) {
    const [kind, uid, fileName] = segments;
    if (!LEGACY_KINDS.has(kind)) return null;
    if (uid !== ownerId) return null;
    return { kind: /** @type {PhotoKind} */ (kind), visibility: null, fileName };
  }
  return null;
}

/**
 * 読み解いた元の場所から、運営だけの場所の名前を作る。
 * 元の場所から uid の段を抜き、頭に moderation/{uid}/{postId}/ を付ける。
 *   - 今の形: moderation/{uid}/{postId}/{kind}/{公開範囲}/{ファイル名}（6 段）
 *   - 古い形: moderation/{uid}/{postId}/{kind}/{ファイル名}（5 段）
 * 段の数が 6 と 5 で分かれるので、originalPathOf で元の形を決められる。
 *
 * @param {ParsedOriginalPath} parsed
 * @param {string} ownerId
 * @param {string} postId
 * @returns {string}
 */
function buildHeldPath(parsed, ownerId, postId) {
  if (parsed.visibility === null) {
    return `${HELD_ROOT}/${ownerId}/${postId}/${parsed.kind}/${parsed.fileName}`;
  }
  return `${HELD_ROOT}/${ownerId}/${postId}/${parsed.kind}/${parsed.visibility}/${parsed.fileName}`;
}

/**
 * 元の場所の名前から、運営だけの場所の名前を作る（originalPathOf の逆）。
 * 形が合わない（その投稿者の今の形・古い形のどちらでもない）元の場所なら null。
 *
 * @param {unknown} originalPath 元の場所の名前。例: posts/{uid}/public/{ファイル名}
 * @param {{ ownerId: string, postId: string }} options
 * @returns {string|null}
 * @throws {TypeError} options が無い・ownerId か postId が空・"/" を含む・文字列でない（文言は固定）
 */
function heldPathOf(originalPath, options) {
  if (!isRecord(options)) throw new TypeError(MESSAGES.heldOptions);
  const { ownerId, postId } = options;
  assertSegmentId(ownerId, MESSAGES.ownerId);
  assertSegmentId(postId, MESSAGES.postId);
  const parsed = parseOriginalPath(originalPath, ownerId);
  if (parsed === null) return null;
  return buildHeldPath(parsed, ownerId, postId);
}

/**
 * 運営だけの場所の名前から、元の場所の名前を作る（heldPathOf の逆）。
 * 段の数で元の形を決める（6 段＝今の形・5 段＝古い形）。種類と公開範囲は、元の場所と同じ決まりで確かめる
 * （古い形に originals は無い）。頭が moderation でない・空の段がある・形が違えば null。
 * uid の段は、ここでは持ち主と比べない（渡される持ち主が無いため。呼び手は控えの ownerId と突き合わせる）。
 *
 * @param {unknown} heldPath 運営だけの場所の名前。例: moderation/{uid}/{postId}/posts/public/{ファイル名}
 * @returns {string|null}
 */
function originalPathOf(heldPath) {
  const segments = splitSegments(heldPath);
  if (segments === null) return null;
  if (segments[0] !== HELD_ROOT) return null;
  if (segments.length === 6) {
    const [, uid, , kind, visibility, fileName] = segments;
    if (!CURRENT_KINDS.has(kind)) return null;
    if (!VISIBILITIES.has(visibility)) return null;
    return `${kind}/${uid}/${visibility}/${fileName}`;
  }
  if (segments.length === 5) {
    const [, uid, , kind, fileName] = segments;
    if (!LEGACY_KINDS.has(kind)) return null;
    return `${kind}/${uid}/${fileName}`;
  }
  return null;
}

// MARK: - URL

/**
 * Firebase Storage の写真の URL から、置き場所の名前を取り出す。合わなければ null（投げない）。
 * 確かめ方は StorageImageURL.swift の本番の決まりと同じ厳しさにする:
 *   1. new URL() で解ける（解けなければ null）
 *   2. protocol は https:、hostname はちょうど firebasestorage.googleapis.com
 *   3. ポートは無いか 443（Node の URL は https の 443 を "" に均すので、実際に来るのは "" だけ）
 *   4. 利用者名・パスワードの欄が付いていない
 *   5. パス（% のまま）を "/" で分けると、ちょうど ["", "v0", "b", <バケット>, "o", <名前>]。名前は空でない
 *   6. 名前を decodeURIComponent で解く（% が崩れていれば null）
 * クエリ（alt=media・token= など）は見ない。読み取り用の鍵の値を、ここで扱わないため。
 * hostname で比べるのは、ポートの確かめと分けるため（host で比べると、ポートの確かめと重なる）。
 *
 * @param {string} urlString
 * @param {string} bucketName 解いてよいバケット（この 1 つだけ）
 * @returns {string|null} 解いた置き場所の名前（まだ形は確かめていない）
 */
function storagePathFromUrl(urlString, bucketName) {
  let parsed;
  try {
    parsed = new URL(urlString);
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:") return null;
  if (parsed.hostname !== STORAGE_HOST) return null;
  if (parsed.port !== "" && parsed.port !== "443") return null;
  if (parsed.username || parsed.password) return null;

  const parts = parsed.pathname.split("/");
  if (parts.length !== 6) return null;
  if (parts[0] !== "" || parts[1] !== "v0" || parts[2] !== "b" || parts[4] !== "o") return null;
  if (parts[3] !== bucketName) return null;
  if (parts[5] === "") return null;

  try {
    return decodeURIComponent(parts[5]);
  } catch {
    return null;
  }
}

// MARK: - 欄の読み方

/**
 * 欄の値を読む。欄が無い（undefined）・null・空文字は ABSENT（「無い」＝ふつう）。
 * 文字列でない値は INVALID（形が合わない＝skipped に入れる）。それ以外は文字列のまま返す。
 *
 * @param {unknown} value
 * @returns {string|typeof ABSENT|typeof INVALID}
 */
function readField(value) {
  if (value === undefined || value === null || value === "") return ABSENT;
  if (typeof value !== "string") return INVALID;
  return value;
}

// MARK: - 写真の集め方

/**
 * 投稿の文書から、その投稿者の写真の置き場所を集める（design.md「集め方の決まり」・要件 4.1, 4.4）。
 *
 * 見る欄:
 *   - images[] の storagePath（本体の置き場所）・url（本体の URL）・thumbnailStoragePath・thumbnail（サムネイルの URL）
 *   - originalImages[] の storagePath・url（元の写真。サムネイルの欄は見ない）
 * 並び: images の要素の順に、本体（storagePath → url）→ サムネイル（thumbnailStoragePath → thumbnail）、
 *   その後に originalImages。同じ置き場所が何度出ても 1 つにし、最初に出た位置に残す。
 *
 * skipped に入るもの（位置の名前だけ。値は入れない）:
 *   - images・originalImages があるのに配列でない → "images"
 *   - 要素がオブジェクトでない（null・文字列・数・配列など） → "images[3]"
 *   - 本体の置き場所も URL も無い要素 → "images[2]"（その要素のサムネイルは、それでも集める。
 *     公開のサムネイルを動かさずに残すより、集めて動かす方が害が小さいため）
 *   - 欄の値が文字列でない・置き場所の形が合わない・URL が解けない → "images[0].url" のように欄の位置
 * skipped に入れないもの: 欄が無い・null・空文字、サムネイルの 2 欄がどちらも無いこと、
 *   images・originalImages が無い（null を含む）こと。
 *
 * @param {Record<string, unknown>} postData 投稿の文書の中身（posts/{postId} の data()）
 * @param {{ ownerId: string, postId: string, bucketName: string }} options
 *   ownerId: 投稿者の uid（文書の userId）。postId: 投稿 ID。bucketName: URL を解いてよいバケット
 * @returns {{ photos: PhotoRef[], skipped: string[] }}
 * @throws {TypeError} postData がオブジェクトでない・options が無い・ownerId か postId が空・"/" を含む・
 *   文字列でない・bucketName が空か文字列でない（文言は固定。渡された値を入れない）
 */
function collectPhotos(postData, options) {
  if (!isRecord(postData)) throw new TypeError(MESSAGES.postData);
  if (!isRecord(options)) throw new TypeError(MESSAGES.collectOptions);
  const { ownerId, postId, bucketName } = options;
  assertSegmentId(ownerId, MESSAGES.ownerId);
  assertSegmentId(postId, MESSAGES.postId);
  if (typeof bucketName !== "string" || bucketName === "") throw new TypeError(MESSAGES.bucketName);

  /** @type {PhotoRef[]} */
  const photos = [];
  /** @type {string[]} */
  const skipped = [];
  /** 重なりを除くための、もう入れた置き場所。 */
  const seen = new Set();

  /**
   * 置き場所の名前を 1 つ受け取る。形が合えば photos へ（重なりは除く）、合わなければ位置だけを skipped へ。
   * @param {string} path
   * @param {string} position 位置の名前（例: images[0].storagePath）
   */
  const addPath = (path, position) => {
    const parsed = parseOriginalPath(path, ownerId);
    if (parsed === null) {
      skipped.push(position);
      return;
    }
    if (seen.has(path)) return;
    seen.add(path);
    photos.push({ kind: parsed.kind, path, heldPath: buildHeldPath(parsed, ownerId, postId) });
  };

  /**
   * 置き場所の欄（storagePath・thumbnailStoragePath）を読む。
   * @param {string|typeof ABSENT|typeof INVALID} field readField の答え
   * @param {string} position
   */
  const takePathField = (field, position) => {
    if (field === ABSENT) return;
    if (field === INVALID) {
      skipped.push(position);
      return;
    }
    addPath(field, position);
  };

  /**
   * URL の欄（url・thumbnail）を読む。URL を解いてから、置き場所と同じ形の確かめをする。
   * @param {string|typeof ABSENT|typeof INVALID} field readField の答え
   * @param {string} position
   */
  const takeUrlField = (field, position) => {
    if (field === ABSENT) return;
    if (field === INVALID) {
      skipped.push(position);
      return;
    }
    const path = storagePathFromUrl(field, bucketName);
    if (path === null) {
      skipped.push(position);
      return;
    }
    addPath(path, position);
  };

  /**
   * 写真の配列（images・originalImages）を 1 つ読む。
   * 添字で回すのは、配列の穴（空きの要素）も「オブジェクトでない要素」として位置を残すため。
   * @param {unknown} list
   * @param {"images"|"originalImages"} listName
   * @param {boolean} withThumbnails サムネイルの欄も見るか（images だけ）
   */
  const collectList = (list, listName, withThumbnails) => {
    if (list === undefined || list === null) return;
    if (!Array.isArray(list)) {
      skipped.push(listName);
      return;
    }
    for (let index = 0; index < list.length; index += 1) {
      const element = list[index];
      const at = `${listName}[${index}]`;
      if (!isRecord(element)) {
        skipped.push(at);
        continue;
      }
      const storagePath = readField(element.storagePath);
      const url = readField(element.url);
      // 本体の置き場所も URL も無い写真は、その要素の位置で数える（どこにあるか、道具では分からないため）。
      if (storagePath === ABSENT && url === ABSENT) skipped.push(at);
      takePathField(storagePath, `${at}.storagePath`);
      takeUrlField(url, `${at}.url`);
      if (withThumbnails) {
        takePathField(readField(element.thumbnailStoragePath), `${at}.thumbnailStoragePath`);
        takeUrlField(readField(element.thumbnail), `${at}.thumbnail`);
      }
    }
  };

  collectList(postData.images, "images", true);
  collectList(postData.originalImages, "originalImages", false);
  return { photos, skipped };
}

// MARK: - 指紋（作業 2.2）

/**
 * ふつうのオブジェクト（prototype が Object.prototype か null）か。Firestore の map は、読むとこの形で来る。
 * Timestamp・GeoPoint・参照・Buffer などのクラスのインスタンスは、ここで外れる。
 *
 * @param {object} value null でないオブジェクト
 * @returns {boolean}
 */
function isPlainObject(value) {
  const proto = Object.getPrototypeOf(value);
  return proto === Object.prototype || proto === null;
}

/**
 * Timestamp の形か（firebase-admin を読まないので、クラスでなく形で見る）。
 * 本物の Timestamp の seconds・nanoseconds は prototype の getter なので、hasOwnProperty や Object.keys では見えない。
 * プロパティを読む（getter 越し）ことで見る。
 *
 * @param {object} value
 * @returns {boolean}
 */
function isTimestampLike(value) {
  return typeof value.toMillis === "function" && Number.isInteger(value.seconds) && Number.isInteger(value.nanoseconds);
}

/**
 * GeoPoint の形か（getter 越しに見る）。Timestamp も isEqual を持つので、Timestamp の後に見る。
 *
 * @param {object} value
 * @returns {boolean}
 */
function isGeoPointLike(value) {
  return typeof value.isEqual === "function" && typeof value.latitude === "number" && typeof value.longitude === "number";
}

/**
 * 文書の参照（DocumentReference）の形か（getter 越しに見る）。
 * 参照は自分の列挙できるキーに Firestore の本体（_firestore）を持つので、知らない型として中を歩かせない。
 *
 * @param {object} value
 * @returns {boolean}
 */
function isReferenceLike(value) {
  return typeof value.path === "string" && typeof value.id === "string" && typeof value.collection === "function";
}

/**
 * 数を、型の印付きの文字にする。-0 と 0、NaN・Infinity・-Infinity を区別できるようにする
 * （JSON.stringify は -0 を "0"、NaN と Infinity を "null" にしてしまうため使わない。
 *  String は有限の数を往復できる最短の 10 進で書くが、-0 だけは "0" になるので分ける）。
 *
 * @param {number} value
 * @returns {string}
 */
function encodeNumber(value) {
  return Object.is(value, -0) ? "n:-0" : `n:${String(value)}`;
}

/**
 * オブジェクトの、自分の列挙できるキーの中身を "{キー:値,…}" の形にする。キーは文字の順（UTF-16 の並び。
 * 地域の設定で変わる localeCompare は使わない）に並べ、JSON.stringify で包む。
 *
 * @param {object} value
 * @returns {string}
 */
function encodeEntries(value) {
  const keys = Object.keys(value).sort();
  return `{${keys.map((key) => `${JSON.stringify(key)}:${encodeValue(value[key])}`).join(",")}}`;
}

/**
 * 値を、型の印付きの文字にする（指紋の元。design.md「指紋の決まり」・要件 3.6）。
 *
 * 表し方（先頭の 1 文字が型の印。どの表し方も、どこで終わるかが中身から決まるので、区切りがあいまいにならない）:
 *   - null → "z"
 *   - undefined → "u"（Firestore の文書には来ない。投げずに印だけ持つ）
 *   - 真偽 → "b:true" / "b:false"
 *   - 数 → "n:…"（encodeNumber）
 *   - bigint → "i:" と 10 進
 *   - 文字列 → "s:" と JSON.stringify の文字（区切りの文字・引用符・対にならないサロゲートは JSON の書き方で包む）
 *   - ふつうのオブジェクト（map）→ "m{…}"（encodeEntries）。location のようなふつうの map を、形で位置の型と
 *     見なすと座標しか入らなくなるので、クラスの形の見分けより先に見る
 *   - 配列 → "a[…]"（順を保つ）
 *   - Uint8Array（Buffer を含む）→ "y:" と中身の 16 進（byteOffset から byteLength だけ。小さな Buffer は
 *     大きな ArrayBuffer を分け合うので、buffer 全体は読まない）
 *   - Timestamp の形 → "t(秒,ナノ秒)"
 *   - GeoPoint の形 → "g(緯度,経度)"（どちらも数の印付き）
 *   - 参照の形 → "r(置き場所)"（置き場所は JSON.stringify で包む）
 *   - 知らない型 → "o(コンストラクタの名前)" と、自分の列挙できるキーの中身（encodeEntries）。投げない
 *     （投げると、隠す処理がそこで止まるため）
 *       ⚠️ 限界: 列挙できる中身の無い知らない型（Date・Map・Set など）は、中身が違っても同じ指紋になる。
 *          Firestore から読んだ文書には、Timestamp・GeoPoint・参照・Buffer と、列挙できる中身を持つ型
 *          （VectorValue など）しか来ない見込みなので、この限界は受け入れる。
 *   - symbol → "x:" と JSON.stringify(String(値))（Firestore の文書には来ない。投げずに印だけ持つ）
 *
 * @param {unknown} value
 * @returns {string}
 */
function encodeValue(value) {
  if (value === null) return "z";
  switch (typeof value) {
    case "undefined":
      return "u";
    case "boolean":
      return value ? "b:true" : "b:false";
    case "number":
      return encodeNumber(value);
    case "bigint":
      return `i:${value.toString()}`;
    case "string":
      return `s:${JSON.stringify(value)}`;
    case "symbol":
      return `x:${JSON.stringify(String(value))}`;
    default:
      break;
  }
  // ここから先はオブジェクト（関数を含む）。ふつうの map を先に見る。
  if (isPlainObject(value)) return `m${encodeEntries(value)}`;
  if (Array.isArray(value)) {
    const items = [];
    // 添字で回す（配列の穴も、undefined として位置を残す）。
    for (let index = 0; index < value.length; index += 1) items.push(encodeValue(value[index]));
    return `a[${items.join(",")}]`;
  }
  if (value instanceof Uint8Array) {
    return `y:${Buffer.from(value.buffer, value.byteOffset, value.byteLength).toString("hex")}`;
  }
  if (isTimestampLike(value)) return `t(${value.seconds},${value.nanoseconds})`;
  if (isGeoPointLike(value)) return `g(${encodeNumber(value.latitude)},${encodeNumber(value.longitude)})`;
  if (isReferenceLike(value)) return `r(${JSON.stringify(value.path)})`;
  const ctor = value.constructor;
  const name = typeof ctor === "function" && typeof ctor.name === "string" ? ctor.name : "";
  return `o(${JSON.stringify(name)})${encodeEntries(value)}`;
}

/**
 * 文字の sha256 を 16 進（64 桁）で返す。
 *
 * @param {string} text
 * @returns {string}
 */
function sha256Hex(text) {
  return createHash("sha256").update(text, "utf8").digest("hex");
}

/**
 * 投稿の文書の、最上位の項目ごとの指紋（design.md「指紋の決まり」・要件 3.6）。
 * 項目の値を encodeValue で型の印付きの文字にし、その sha256 の 16 進（64 桁）を返す。
 * likesCount・commentsCount・visibility は入れない（キーごと出さない）。
 * 返すオブジェクトのキーは文字の順。Object.fromEntries で作るので、どんな名前の項目も自分のキーとして入る。
 *
 * @param {Record<string, unknown>} postData 投稿の文書の中身（posts/{postId} の data()）
 * @returns {Record<string, string>} 項目の名前 → 指紋
 * @throws {TypeError} postData が配列でないオブジェクトでない（文言は固定。collectPhotos と同じ）
 */
function fingerprintFields(postData) {
  if (!isRecord(postData)) throw new TypeError(MESSAGES.postData);
  const entries = [];
  for (const key of Object.keys(postData).sort()) {
    if (UNFINGERPRINTED_FIELDS.has(key)) continue;
    entries.push([key, sha256Hex(encodeValue(postData[key]))]);
  }
  return Object.fromEntries(entries);
}

/**
 * 控えに書く指紋で、知っている項目のほかの全部をまとめた 1 つの指紋の名前（作業 5.2a）。
 * KNOWN_POST_FIELDS に無い名前なので、diffFields は名前を返さず数だけを返す。
 * Firestore が予約する「__」で始まり「__」で終わる形は避けた。
 */
const OTHER_FIELDS_KEY = "(others)";

/**
 * 控え（moderationRecords）に書く指紋（作業 5.2a・design.md「Data Models」の控え）。控えを小さく保つため、
 * 知っている項目（KNOWN_POST_FIELDS）は fingerprintFields と同じく 1 つずつ、ほかの項目は全部まとめて
 * OTHER_FIELDS_KEY の 1 つにする（ほかの項目の名前と値を encodeEntries で並べた文字の sha256）。
 *   - ほかの項目が無ければ OTHER_FIELDS_KEY を作らない（fingerprintFields と同じ地図になる）
 *   - 投稿に OTHER_FIELDS_KEY と同じ名前の項目があっても、それは「ほかの項目」としてまとめる側に入る（ぶつからない）
 *   - likesCount・commentsCount・visibility は、どちらにも入れない（fingerprintFields と同じ）
 * 返すオブジェクトのキーは文字の順。restore（作業 6.1）は、今の文書もこの関数で作って比べる。
 *
 * @param {Record<string, unknown>} postData 投稿の文書の中身（posts/{postId} の data()）
 * @returns {Record<string, string>} 項目の名前（と OTHER_FIELDS_KEY）→ 指紋
 * @throws {TypeError} postData が配列でないオブジェクトでない（文言は固定。fingerprintFields と同じ）
 */
function recordFingerprints(postData) {
  if (!isRecord(postData)) throw new TypeError(MESSAGES.postData);
  const entries = [];
  const others = [];
  for (const key of Object.keys(postData).sort()) {
    if (UNFINGERPRINTED_FIELDS.has(key)) continue;
    if (KNOWN_POST_FIELDS.has(key)) entries.push([key, sha256Hex(encodeValue(postData[key]))]);
    else others.push([key, postData[key]]);
  }
  if (others.length > 0) {
    // Object.fromEntries は __proto__ のような名前も自分のキーとして入れる（encodeEntries は自分のキーだけを読む）
    entries.push([OTHER_FIELDS_KEY, sha256Hex(encodeEntries(Object.fromEntries(others)))]);
    entries.sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0));
  }
  return Object.fromEntries(entries);
}

/**
 * 指紋 2 つ（recordFingerprints の答え）を比べて、違う項目を返す（要件 3.6）。
 * 違う項目＝片方にしかないキー、または値が === で違うキー。
 *   - names: 違う項目のうち、知っている名前（KNOWN_POST_FIELDS）だけ。文字の順。
 *   - otherCount: それ以外の違う項目の数。知らない名前は、返り値に 1 文字も入れない
 *     （名前そのものに値が入っていることがあり、画面に出す名前を道具が決めた物だけにするため）。
 *
 * @param {Record<string, string>} before 控えのときの指紋
 * @param {Record<string, string>} after 今の指紋
 * @returns {{ names: string[], otherCount: number }}
 * @throws {TypeError} どちらかが配列でないオブジェクトでない（文言は固定）
 */
function diffFields(before, after) {
  if (!isRecord(before) || !isRecord(after)) throw new TypeError(MESSAGES.fieldHashes);
  const keys = new Set([...Object.keys(before), ...Object.keys(after)]);
  const names = [];
  let otherCount = 0;
  for (const key of keys) {
    const inBefore = Object.hasOwn(before, key);
    const inAfter = Object.hasOwn(after, key);
    const differs = inBefore !== inAfter || before[key] !== after[key];
    if (!differs) continue;
    if (KNOWN_POST_FIELDS.has(key)) {
      names.push(key);
    } else {
      otherCount += 1;
    }
  }
  names.sort();
  return { names, otherCount };
}

// MARK: - 続きからの判定（作業 2.2）

/**
 * 空でない文字列か。
 * @param {unknown} value
 * @returns {boolean}
 */
function isNonEmptyString(value) {
  return typeof value === "string" && value !== "";
}

/**
 * Storage から読んだ写真（original・held）の形を確かめる。「無い」は null だけ。
 * undefined・配列・オブジェクトでない値は、読み込みの失敗を「無い」と読み替えないよう、投げる（守る境界・要件 5.6）。
 *
 * @param {unknown} value
 * @param {string} message 投げる TypeError の固定の文言
 */
function assertPhotoOrNull(value, message) {
  if (value === null) return;
  if (!isRecord(value)) throw new TypeError(message);
}

/**
 * 元と先の中身が同じか（design.md「状態の表」の下の注記）。
 * 両方の crc32c が空でない文字列で、両方の size が有限の数で、どちらも等しいときだけ「同じ」。
 * md5Hash は、両方が空でない文字列のときだけ比べる（違えば「違う」）。片方だけなら比べない。
 * crc32c・size が欠けた・形が違うときは「違う」（conflict ＝元を消さない側に倒す）。
 *
 * @param {Record<string, unknown>} original
 * @param {Record<string, unknown>} held
 * @returns {boolean}
 */
function isSameContent(original, held) {
  if (!isNonEmptyString(original.crc32c) || !isNonEmptyString(held.crc32c)) return false;
  if (!Number.isFinite(original.size) || !Number.isFinite(held.size)) return false;
  if (original.crc32c !== held.crc32c || original.size !== held.size) return false;
  if (isNonEmptyString(original.md5Hash) && isNonEmptyString(held.md5Hash) && original.md5Hash !== held.md5Hash) {
    return false;
  }
  return true;
}

/**
 * 先（運営だけの場所）の写真に、読み取り用の鍵が付いているか。
 * held.custom に firebaseStorageDownloadTokens のキーが自分のものとしてあれば「あり」（値が空文字でも「あり」）。
 * prototype 越しのキーは「なし」。
 *
 * @param {Record<string, unknown>} held
 * @returns {boolean}
 * @throws {TypeError} held.custom が配列でないオブジェクトでない（文言は固定。2.4 の copy が custom の配列と
 *   null を断るのと同じ側）
 */
function heldHasDownloadTokens(held) {
  if (!isRecord(held.custom)) throw new TypeError(MESSAGES.heldCustomField);
  return Object.hasOwn(held.custom, DOWNLOAD_TOKENS_KEY);
}

/**
 * 写真 1 枚の、次にすること（design.md「状態の表」）。続きは、控えの state でなく Storage に実在するかで決める。
 * recordedState（控えの state）を使うのは、戻すときの「両方なし」だけ。
 *
 * 移す（direction "hold"）:
 *   | 元   | 先                         | 答え     |
 *   | あり | なし                       | copy     |
 *   | あり | あり・同じ・先に鍵なし     | finish   |
 *   | あり | あり・同じ・先に鍵あり     | copy（呼ぶ側が先を消してから写し直す） |
 *   | あり | あり・違う                 | conflict |
 *   | なし | あり                       | done     |
 *   | なし | なし                       | missing  |
 * 戻す（direction "restore"）:
 *   | 元   | 先         | 答え     |
 *   | あり | なし       | done     |
 *   | あり | あり・同じ | done（先は後始末で消す） |
 *   | あり | あり・違う | conflict |
 *   | なし | あり       | copy     |
 *   | なし | なし       | recordedState が "missing" なら done。それ以外（planned・moved・壊れた値・undefined）は missing |
 *
 * - copy: 写す → 読み戻す（移すなら、その後に元を消す）。
 * - finish: 元を消す → 読み直す。ここで見るのは「中身が同じ」と「先に鍵が無い」まで。別名の鍵（heldDownloadTokens）が
 *   元の鍵と同じかを確かめるのは呼ぶ側（3.3 の「4 の確かめ」）。
 * - done: この写真は、もうすることが無い。
 * - missing: 元にも先にも無い（移すなら控えに missing と書く。戻すなら公開範囲を変えずに 1 で終わる）。
 * - conflict: 元と先の中身が違う。触らずに知らせる（元を消さない）。
 * 「同じ」の決まりは isSameContent、「先に鍵あり」の決まりは heldHasDownloadTokens。
 * held.custom を確かめるのは、それを見る行（移す・両方あり・同じ）だけ。
 *
 * @param {{ direction: "hold"|"restore", original: PhotoObject|null, held: PhotoObject|null, recordedState: PhotoState }} input
 *   original: 元の場所の stat の答え。held: 運営だけの場所の stat の答え。無ければ null（undefined は「無い」でない）。
 *   recordedState は確かめない（戻すの「両方なし」でだけ使い、"missing" 以外は全部 missing に倒す）。
 * @returns {"copy"|"finish"|"done"|"missing"|"conflict"}
 * @throws {TypeError} 引数がオブジェクトでない・direction が 2 つ以外・original か held が null でも配列でないオブジェクトでもない・
 *   移すの「両方あり・同じ」で held.custom が配列でないオブジェクトでない（文言は固定）
 */
function decidePhotoStep(input) {
  if (!isRecord(input)) throw new TypeError(MESSAGES.decideInput);
  const { direction, original, held, recordedState } = input;
  if (!DIRECTIONS.has(direction)) throw new TypeError(MESSAGES.direction);
  assertPhotoOrNull(original, MESSAGES.original);
  assertPhotoOrNull(held, MESSAGES.held);
  const hasOriginal = original !== null;
  const hasHeld = held !== null;

  if (direction === "hold") {
    if (hasOriginal && !hasHeld) return "copy";
    if (!hasOriginal && hasHeld) return "done";
    if (!hasOriginal && !hasHeld) return "missing";
    if (!isSameContent(original, held)) return "conflict";
    return heldHasDownloadTokens(held) ? "copy" : "finish";
  }

  // 戻す（direction "restore"）
  if (hasOriginal && !hasHeld) return "done";
  if (!hasOriginal && hasHeld) return "copy";
  if (!hasOriginal && !hasHeld) return recordedState === "missing" ? "done" : "missing";
  return isSameContent(original, held) ? "done" : "conflict";
}

// MARK: - 鍵の付け替え（作業 2.2）

/**
 * 移すときのカスタム属性（design.md「写すときの決まり」の 3・要件 4.2）。
 * firebaseStorageDownloadTokens を外し、元にあればその値（そのまま。文字列以外でも）を heldDownloadTokens に入れる。
 * 元に heldDownloadTokens が既にあれば捨てる（戻すときに、元に無かった鍵を付けないため）。ほかのキーはそのまま。
 * 新しいオブジェクトを返し、渡されたものは変えない。
 *
 * @param {Record<string, string>} custom 元の写真のカスタム属性（stat の custom）
 * @returns {Record<string, string>}
 * @throws {TypeError} custom が配列でないオブジェクトでない（文言は固定）
 */
function heldCustom(custom) {
  if (!isRecord(custom)) throw new TypeError(MESSAGES.custom);
  const heldEntries = Object.keys(custom)
    .filter((key) => key !== DOWNLOAD_TOKENS_KEY && key !== HELD_TOKENS_KEY)
    .map((key) => [key, custom[key]]);
  if (Object.hasOwn(custom, DOWNLOAD_TOKENS_KEY)) heldEntries.push([HELD_TOKENS_KEY, custom[DOWNLOAD_TOKENS_KEY]]);
  return Object.fromEntries(heldEntries);
}

/**
 * 戻すときのカスタム属性（heldCustom の逆・要件 3.5）。
 * heldDownloadTokens を外し、あればその値を firebaseStorageDownloadTokens に入れる。
 * 先に付いた生の firebaseStorageDownloadTokens（コンソールで写真を開くと付くもの）は捨てる
 * （鍵は heldDownloadTokens からだけ戻す）。ほかのキーはそのまま。新しいオブジェクトを返し、渡されたものは変えない。
 * heldDownloadTokens を持たない custom なら、restoredCustom(heldCustom(x)) は x と同じ。鍵の無い x には、往復しても鍵が付かない。
 *
 * @param {Record<string, string>} custom 運営だけの場所の写真のカスタム属性（stat の custom）
 * @returns {Record<string, string>}
 * @throws {TypeError} custom が配列でないオブジェクトでない（文言は固定）
 */
function restoredCustom(custom) {
  if (!isRecord(custom)) throw new TypeError(MESSAGES.custom);
  const restoredEntries = Object.keys(custom)
    .filter((key) => key !== HELD_TOKENS_KEY && key !== DOWNLOAD_TOKENS_KEY)
    .map((key) => [key, custom[key]]);
  if (Object.hasOwn(custom, HELD_TOKENS_KEY)) restoredEntries.push([DOWNLOAD_TOKENS_KEY, custom[HELD_TOKENS_KEY]]);
  return Object.fromEntries(restoredEntries);
}

// MARK: - 読める時刻（作業 2.3）

/**
 * 読める時刻なら、その秒とナノ秒の組を返す。読めなければ null（投げない）。
 * 読める時刻＝次の全部に合うもの（firebase-admin を読まないので、クラスでなく形で見る）:
 *   - 配列でないオブジェクト。先に null・配列・オブジェクトでない値を外してから、isPlainObject を呼ぶ
 *     （isPlainObject は Object.getPrototypeOf を使うので、undefined・null を渡すと投げる。createdAt の欄が無い
 *      通報で投げると、show と pending が止まるため）
 *   - ふつうのオブジェクトでない。コンソールで書いた { seconds, nanoseconds } の map は、時刻でなく壊れた値
 *   - toMillis を持ち、seconds と nanoseconds が整数（isTimestampLike。本物の Timestamp は getter 越しに読む）
 *   - nanoseconds が 0 以上、1e9 未満
 * toMillis は呼ばない（読めない物の処理を走らせないため。ミリ秒は millisOf で式から出す）。
 *
 * @param {unknown} value
 * @returns {ReadTime|null}
 */
function readTime(value) {
  if (!isRecord(value)) return null;
  if (isPlainObject(value) || !isTimestampLike(value)) return null;
  const { seconds, nanoseconds } = value;
  if (nanoseconds < 0 || nanoseconds >= NANOS_PER_SECOND) return null;
  return { seconds, nanoseconds };
}

/**
 * 時刻 2 つの前後。秒 → ナノ秒の順に比べる（ミリ秒に丸める前の値で比べる。同じミリ秒の中の前後も分ける）。
 *
 * @param {ReadTime} a
 * @param {ReadTime} b
 * @returns {number} a が前なら負・同じなら 0・後なら正
 */
function compareTimes(a, b) {
  if (a.seconds !== b.seconds) return a.seconds < b.seconds ? -1 : 1;
  if (a.nanoseconds !== b.nanoseconds) return a.nanoseconds < b.nanoseconds ? -1 : 1;
  return 0;
}

/**
 * 時刻をミリ秒にする（秒 × 1000 ＋ ナノ秒をミリ秒へ切り捨て）。
 *
 * @param {ReadTime} time
 * @returns {number}
 */
function millisOf(time) {
  return time.seconds * 1000 + Math.floor(time.nanoseconds / NANOS_PER_MILLI);
}

// MARK: - 今の結果（作業 2.3）

/**
 * 通報 1 件が、作った後に書き換えられたか（design.md「postModerationCore」の「結果の数え方」の 1 行目の判定）。
 * 文書の更新時刻（updateTime）が作成時刻（createTime）より後のときだけ true。同じ・前・どちらかが読めないときは false。
 * 前後は秒 → ナノ秒の順に比べる（compareTimes）。等しさや reviewedAt と更新時刻の比べでは決めない。
 * countedReview と、pending の「作った後に書き換えられた通報」の件数（要確認 10・作業 7.2）が、この 1 つの判定を使う
 * （post-admin.js に判定の写しを書かないため）。
 *
 * @param {ReportSnap} report
 * @returns {boolean}
 * @throws {TypeError} report が配列でないオブジェクトでない（文言は固定）
 */
function writtenAfterCreation(report) {
  if (!isRecord(report)) throw new TypeError(MESSAGES.writtenReport);
  const created = readTime(report.createTime);
  const updated = readTime(report.updateTime);
  return created !== null && updated !== null && compareTimes(updated, created) > 0;
}

/**
 * 通報 1 件のうち、今の結果と期限に数える結果の 2 項目（design.md「postModerationCore」の「結果の数え方」・作業 4.1a）。
 * 作った後に書き換えられた通報（writtenAfterCreation）のときだけ、中身の reviewResult・reviewedAt を返す。
 * そうでなければ、2 項目の欄が無いもの（空のオブジェクト）を返す。
 *
 * @param {ReportSnap} report 形は呼ぶ側で確かめ済み（data が配列でないオブジェクト）
 * @returns {{ reviewResult?: unknown, reviewedAt?: unknown }}
 */
function countedReview(report) {
  if (!writtenAfterCreation(report)) return {};
  const { reviewResult, reviewedAt } = report.data;
  return { reviewResult, reviewedAt };
}

/**
 * 今の結果（design.md「Data Models」の「今の結果」・要件 3.7, 6.7, 7.4）。
 * 通報（reports）と控え（moderationRecords の中身）のうち、reviewedAt がいちばん新しいものの結果。
 * 読むのは reviewResult と reviewedAt の 2 つだけ。通報は countedReview で数える 2 項目だけを読み、
 * 控えは時刻を見ずにそのまま読む（作業 4.1a）。
 *
 * @param {{ reports: ReportSnap[], record: Record<string, unknown>|null }} input
 *   reports: 通報（ReportSnap）の配列。record: 控えの中身。控えが無ければ null（欄が無い・undefined は断る）
 * @returns {{ result: ReviewResult|null, reviewedAtMs: number|null, broken: boolean }}
 * @throws {TypeError} 入力・reports・要素・要素の data・record の形が違う（文言は固定）
 */
function latestResult(input) {
  if (!isRecord(input)) throw new TypeError(MESSAGES.latestInput);
  const { reports, record } = input;
  if (!Array.isArray(reports)) throw new TypeError(MESSAGES.latestReports);
  if (record !== null && !isRecord(record)) throw new TypeError(MESSAGES.latestRecord);
  const entries = [];
  // 添字で回す（配列の穴も、オブジェクトでない要素として断る）。
  for (let index = 0; index < reports.length; index += 1) {
    const report = reports[index];
    if (!isRecord(report) || !isRecord(report.data)) throw new TypeError(MESSAGES.latestReport);
    entries.push(countedReview(report));
  }
  if (record !== null) entries.push(record);
  return resultOfEntries(entries);
}

/**
 * 今の結果の決め方の本体（latestResult が、通報を数える 2 項目に絞ってから呼ぶ）。
 *
 * 要素 1 つの読み方:
 *   - 2 つとも欄が無い（undefined）→ 数えない（まだ結果を書いていない）
 *   - null は「無い」でなく壊れた値（undefined だけが「無い」）
 *   - 片方だけある → 壊れている
 *   - 結果が 3 種類（REVIEW_RESULTS）の完全一致でない → 壊れている
 *   - 時刻が読めない（readTime が null）→ 壊れている
 * 全体:
 *   - 壊れた要素が 1 つでもある → { result: "hold", reviewedAtMs: 読めた時刻のうち最も新しいもの（無ければ null）, broken: true }
 *     壊れた要素がどこにあっても（いちばん新しいものでなくても）hold にする。「読めた時刻」には、壊れた要素の
 *     読めた reviewedAt も入る
 *   - 数える要素が 0 → { result: null, reviewedAtMs: null, broken: false }
 *   - いちばん新しい時刻の要素の結果。その時刻の要素どうしで結果が食い違えば
 *     { result: "hold", reviewedAtMs: その時刻, broken: true }。同じ結果なら、その結果で broken: false
 * 並びに頼らない（配列の順を入れ替えても同じ答え）。
 *
 * @param {Array<Record<string, unknown>>} entries 数える 2 項目（通報）と控えの中身の配列。どれも配列でないオブジェクト
 * @returns {{ result: ReviewResult|null, reviewedAtMs: number|null, broken: boolean }}
 */
function resultOfEntries(entries) {
  let broken = false;
  /** 読めた reviewedAt のうち、最も新しいもの（壊れた要素の分も含む）。 */
  let newestRead = null;
  /** 壊れていない、数える要素の時刻と結果。 */
  const counted = [];
  for (const entry of entries) {
    const { reviewResult, reviewedAt } = entry;
    if (reviewResult === undefined && reviewedAt === undefined) continue;
    const time = readTime(reviewedAt);
    if (time !== null && (newestRead === null || compareTimes(time, newestRead) > 0)) newestRead = time;
    if (time === null || !REVIEW_RESULTS.has(reviewResult)) {
      broken = true;
      continue;
    }
    counted.push({ time, result: reviewResult });
  }

  if (broken) {
    return { result: HOLD_RESULT, reviewedAtMs: newestRead === null ? null : millisOf(newestRead), broken: true };
  }
  if (counted.length === 0) return { result: null, reviewedAtMs: null, broken: false };

  // 先にいちばん新しい時刻を決めてから、その時刻の要素の結果を集める（古い時刻の食い違いを答えに残さないため）。
  let newest = counted[0].time;
  for (const { time } of counted) {
    if (compareTimes(time, newest) > 0) newest = time;
  }
  const resultsAtNewest = new Set();
  for (const { time, result } of counted) {
    if (compareTimes(time, newest) === 0) resultsAtNewest.add(result);
  }
  const reviewedAtMs = millisOf(newest);
  if (resultsAtNewest.size > 1) return { result: HOLD_RESULT, reviewedAtMs, broken: true };
  const [result] = resultsAtNewest;
  return { result, reviewedAtMs, broken: false };
}

// MARK: - 24 時間の期限（作業 2.3）

/**
 * 数える 2 項目に、結果がそろっているか（結果が 3 種類のどれかで、かつ reviewedAt が読める時刻）。
 * そろっていない通報（壊れた結果を含む）は「結果の無い」通報として、期限の残りに数える。
 *
 * @param {{ reviewResult?: unknown, reviewedAt?: unknown }} review countedReview の答え
 * @returns {boolean}
 */
function hasReviewResult(review) {
  return REVIEW_RESULTS.has(review.reviewResult) && readTime(review.reviewedAt) !== null;
}

/**
 * 通報 1 件の受け付けた時刻＝文書の作成時刻（createTime。design.md「問い合わせ」の受け付けた時刻の行・作業 4.1a）。
 * data.createdAt は見ない。期限（deadlineOf）も show の表示も、これを使う（判定を 1 つにするため）。
 *
 * @param {ReportSnap} report
 * @returns {ReadTime|null} 読めなければ null
 * @throws {TypeError} report が配列でないオブジェクトでない（文言は固定）
 */
function receivedTimeOf(report) {
  if (!isRecord(report)) throw new TypeError(MESSAGES.receivedReport);
  return readTime(report.createTime);
}

/**
 * 結果の無い通報のうち、いちばん早い期限（design.md「Data Models」の「受け付けた時刻」・要件 1.2, 1.4）。
 * 結果は countedReview で数える 2 項目だけを見る（latestResult と同じ数え方）。
 * 受け付けた時刻は receivedTimeOf（文書の作成時刻）。読めなければ、その通報の期限は 0（もう過ぎた）にする
 * （null に落とすと、期限の無い通報として並びの後ろへ回り、見落とすため）。
 * 期限＝受け付けた時刻のミリ秒 ＋ 24 時間。今の時刻とは比べない（過ぎた期限もそのまま返す）。
 * 投げるのは、要素か data が配列でないオブジェクトでないときだけ。時刻の値の形では投げない。
 *
 * @param {ReportSnap[]} reports
 * @returns {number|null} 期限のミリ秒。結果の無い通報が無ければ null
 * @throws {TypeError} reports が配列でない・要素か data が配列でないオブジェクトでない（文言は固定）
 */
function deadlineOf(reports) {
  if (!Array.isArray(reports)) throw new TypeError(MESSAGES.reports);
  let earliest = null;
  // 添字で回す（配列の穴も、オブジェクトでない要素として断る）。
  for (let index = 0; index < reports.length; index += 1) {
    const report = reports[index];
    if (!isRecord(report)) throw new TypeError(MESSAGES.report);
    if (!isRecord(report.data)) throw new TypeError(MESSAGES.reportData);
    if (hasReviewResult(countedReview(report))) continue;
    const received = receivedTimeOf(report);
    const deadline = received === null ? 0 : millisOf(received) + DEADLINE_MS;
    if (earliest === null || deadline < earliest) earliest = deadline;
  }
  return earliest;
}

// MARK: - 合言葉（作業 2.3）

/**
 * 文字 2 つの順（UTF-16 の並び。地域の設定で変わる localeCompare は使わない）。
 *
 * @param {string} a
 * @param {string} b
 * @returns {number}
 */
function compareStrings(a, b) {
  if (a === b) return 0;
  return a < b ? -1 : 1;
}

/**
 * 消す・戻すの合言葉（design.md「delete」の最後の段落・要件 3.7, 6.3）。
 * 次の配列を JSON.stringify にした文字の sha256 の、16 進（小文字）の頭 8 桁:
 *   [purpose, objects を path → generation の順に並べた [path, generation] の配列,
 *    fieldHashes が null なら null・そうでなければキーの順に並べた [キー, 値] の配列]
 * 先頭に用途の語を入れるので、delete 用と accept 用は別の値になる。JSON の配列なので、置き場所や指紋の中の
 * 文字で区切りがあいまいにならない。いいねの数は指紋に入らないので、いいねの数だけの変化では変わらない。
 * objects の要素は path と generation だけを見る（ほかのキーは見ない＝PhotoObject をそのまま渡せる）。
 * 並べ替えは写しで行い、渡されたものは変えない。
 *
 * @param {"delete"|"accept"} purpose 用途
 * @param {{ objects: Array<{ path: string, generation: string }>, fieldHashes: Record<string, string>|null }} target
 *   objects: 対象の写真（置き場所と世代）。fieldHashes: 文書の指紋（recordFingerprints の答え）。文書が無いときは null
 * @returns {string} 16 進の小文字 8 桁
 * @throws {TypeError} purpose が 2 つ以外・2 つ目の引数がオブジェクトでない・objects が配列でない・要素の path か
 *   generation が空でない文字列でない・fieldHashes が null でも、値が全部文字列の配列でないオブジェクトでもない（文言は固定）
 */
function confirmWord(purpose, target) {
  if (!CONFIRM_PURPOSES.has(purpose)) throw new TypeError(MESSAGES.purpose);
  if (!isRecord(target)) throw new TypeError(MESSAGES.confirmOptions);
  const { objects, fieldHashes } = target;
  if (!Array.isArray(objects)) throw new TypeError(MESSAGES.objects);

  const pairs = [];
  // 添字で回す（配列の穴も、形の違う要素として断る）。
  for (let index = 0; index < objects.length; index += 1) {
    const object = objects[index];
    if (!isRecord(object) || !isNonEmptyString(object.path) || !isNonEmptyString(object.generation)) {
      throw new TypeError(MESSAGES.object);
    }
    pairs.push([object.path, object.generation]);
  }
  pairs.sort((a, b) => compareStrings(a[0], b[0]) || compareStrings(a[1], b[1]));

  let hashEntries = null;
  if (fieldHashes !== null) {
    if (!isRecord(fieldHashes)) throw new TypeError(MESSAGES.confirmFieldHashes);
    hashEntries = Object.keys(fieldHashes)
      .sort(compareStrings)
      .map((key) => {
        const hash = fieldHashes[key];
        if (typeof hash !== "string") throw new TypeError(MESSAGES.confirmFieldHashes);
        return [key, hash];
      });
  }

  return sha256Hex(JSON.stringify([purpose, pairs, hashEntries])).slice(0, CONFIRM_WORD_LENGTH);
}

module.exports = {
  collectPhotos,
  heldPathOf,
  originalPathOf,
  fingerprintFields,
  // 作業 5.2a: 控えに書く指紋（知っている項目は 1 つずつ・ほかはまとめて 1 つ）
  OTHER_FIELDS_KEY,
  recordFingerprints,
  diffFields,
  decidePhotoStep,
  heldCustom,
  restoredCustom,
  latestResult,
  deadlineOf,
  // 作業 4.1a: post-admin.js が受け付けた時刻を出すのに使う（期限と同じ判定にするため）
  receivedTimeOf,
  // 作業 7.2: post-admin.js の pending が、作った後に書き換えられた通報を数えるのに使う（結果の数え方と同じ判定にするため）
  writtenAfterCreation,
  confirmWord,
  // 作業 3.2: post-admin.js が記録の日時を出す前の確かめに使う（「読める時刻」の判定を 1 つにするため。2026-12-18 利用者の決定）
  readTime,
  millisOf,
  // 作業 4.2: post-admin.js の posts が、作成日時の新しい順に並べるのに使う（前後の比べ方を 1 つにするため）
  compareTimes,
};
