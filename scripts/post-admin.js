#!/usr/bin/env node

/**
 * 通報された投稿にすぐ対応する運営の道具 ⭐️☁️
 * spec: .kiro/specs/post-moderation/（design.md の「コマンド」「post-admin」「守る境界」・tasks.md の 3〜8）
 *
 * ■ 今あるもの: 引数の解釈・本番へつなぐ前の柵・接続（作業 3.1）と、出力とエラーの決まり（作業 3.2）と、
 *   写真 1 枚を移す・戻す手順（holdPhoto・restorePhoto。作業 3.3）と、
 *   アカウントの状態・投稿数の数え直し（readAccountState・recountPosts。作業 3.4）と、
 *   show（cmdShow。作業 4.1）と、posts（cmdPosts。作業 4.2）と、
 *   stop・unstop（cmdStop・cmdUnstop と、止める・戻す芯の setAccountDisabled。作業 5.1）と、
 *   hide の最初の手（控えを書くのと非公開にするのを 1 つのトランザクションで行う hideInTransaction。作業 5.2）と、
 *   hide（cmdHide と、隠した後の残りの手の finishHiding。作業 5.3）と、
 *   restore（判定の checkRestorable。作業 6.1。写真と公開範囲を戻して後始末をする cmdRestore。作業 6.2）と、
 *   review（通報の全件と控えに、同じ結果と日時を 1 つの batch で書く cmdReview。作業 7.1）と、
 *   pending（隠している投稿の全部と、結果の無い通報を期限の早い順に並べる cmdPending。作業 7.2）と、
 *   delete の 1 回目（消すものの一覧と合言葉を出すだけの cmdDelete と、一覧と合言葉を作る planDelete。作業 8.1）と、
 *   delete の 2 回目（--confirm で、隠す → 写真を消す → 読み直す → 文書を消す → 数え直す → 控えを消す confirmDelete。作業 8.2。
 *   形が合わない写真を残すと決めたうえで消す --leave-skipped つきと、文書が無いときの控えの skippedCount の 1 行。作業 8.3）。
 *   ほかのコマンドの処理（cmd*）は作業 4〜8 で 1 つずつ足す。まだ作っていないコマンドは、deps に触れず、
 *   何も読み書きせずに「まだ作っていない」と出して 1 で終わる。
 *
 * ■ コマンド（リポジトリの直下で node scripts/post-admin.js <コマンド> …）
 *   show <postId>                                    見る（読むだけ）
 *   takedown <postId>                                隠す＋止める
 *   hide <postId>                                    隠すだけ
 *   stop <postId>                                    止めるだけ
 *   restore <postId> [--accept <合言葉>]             投稿を戻す（--accept は中身が変わった投稿を今の中身のまま戻す）
 *   unstop <postId> | unstop --uid <uid>             アカウントを戻す
 *   posts <postId> | posts --uid <uid>               同じ人の投稿の一覧（読むだけ）
 *   delete <postId> [--confirm <合言葉> [--leave-skipped]]  消す（合言葉なしは一覧と合言葉を出すだけ）
 *   review <postId> --result no_violation|violation|hold    結果を書く
 *   pending                                          残りの一覧（読むだけ）
 *   終了コード: 0＝済んだ・1＝断った／失敗／途中・2＝引数の形が違う
 *   オプションの順番は上の形だけを受け付ける（入れ替え・重ね書き・--leave-skipped だけ、は 2）。
 *
 * ■ 本体の順番（design.md「post-admin」の main の行・要件 8.1〜8.3）
 *   1. 引数を読む。形が違えば、使い方を出して 2（何も読まない）
 *   2. エミュレーターを指す環境変数（名前が _EMULATOR_HOST で終わり、値が空でないもの）が 1 つでもあれば、名前だけを出して 1
 *   3. ここで初めて firebase-admin を読み、固定の接続先につなぐ（loadProductionDeps）
 *   4. コマンドの処理を流す
 *   ⚠️ 1・2 を通るまで firebase-admin を読まない。このファイルの一番上で読む物（soratomo-admin.js・reportDiscord.js・
 *      postModerationStorage.js と、その先）も firebase-admin を読まない（post-admin.test.js の先頭の止めで確かめている）。
 *
 * ■ 接続: Application Default Credentials（ADC。手元のログインを使う方法）だけ（要件 8.4）。
 *   鍵ファイル・プロジェクト名・バケット名を受け取る引数は無い。接続先は soratomo-admin.js の
 *   EXPECTED_PROJECT_ID と EXPECTED_BUCKET に固定する（要件 8.1）。
 *   ⚠️ 本番に流すのは、読むだけのコマンドも含めて、利用者の GO を取ってから。
 *
 * ■ 出力の決まり（design.md「Error Handling」の下の 2 行・要件 8.5〜8.7。作業 3.2）
 *   - 日時は、どれも日本時間（formatJst・formatTime）。手元の時間帯の設定（TZ）に左右されない
 *   - 記録の値は、形を確かめてから出す（shown）。合わなければ「（形が合わない）」、欄が無ければ「（無い）」
 *   - キャプション・表示名・メールアドレス・写真の URL・読み取り用の鍵・位置情報は、どの道でも出さない
 *     （出す値は、決まった形を確かめた ID・決まった語・数・日時だけ。試験の U21 が目印で見張る）
 *   - エラーは種類（code か名前）だけを出し、本文は出さない（本文に資格情報の置き場所などが入りうるため）。
 *     本文を出すのは、固定の文言の表（ERROR_MESSAGES）からしか作れない自前の PostAdminError だけ
 *
 * ■ 試験: scripts/post-admin.test.js（functions の npm test に登録。firebase-admin を読まない・本番に触れない）
 */

"use strict";

// soratomo-admin.js から借りてよい物は design.md「Architecture」の一覧だけ（変えない・要件 11.5）。
// soratomo-admin.js を読んでも、firebase-admin は読まれない（向こうも main の中でだけ読む）。
const {
  EXPECTED_PROJECT_ID,
  EXPECTED_BUCKET,
  isUid,
  isPrintableId,
  findEmulatorEnv,
  functionsRequire,
} = require("./soratomo-admin");
// 投稿 ID の形は、通報の知らせと同じものを使う（作業 2.5 で export を足した）。理由の表示名も同じ表を使う。
// コンソールの文書の場所（作業 4.1 の show）も、通報の知らせと同じ形の URL にする
const { POST_ID_PATTERN, REPORT_REASON_LABELS, firestoreConsoleUrl } = require("../functions/reportDiscord");
const { createPostPhotoGateway } = require("./postModerationStorage");
// 「読める時刻」の判定は Core と同じものを使う（今の結果・期限の判定と食い違わないため。作業 3.2・利用者の決定）。
// 写真の手順（作業 3.3）は、状態の表・鍵の付け替え・置き場所の行き来も Core から借りる（判定の写しを書かない）
// show（作業 4.1）は、写真の集め方・運営だけの場所の名前・今の結果・期限も Core から借りる
// 通報の受け付けた時刻も Core から借りる（期限と同じ判定にするため。作業 4.1a）
// posts（作業 4.2）は、作成日時の前後の比べ方も Core から借りる
// 隠すトランザクション（作業 5.2）は、控えに書く指紋も Core から借りる（知っている項目は 1 つずつ・ほかはまとめて 1 つ。作業 5.2a）
// restore の断る側（作業 6.1）は、違う項目の名前の出し方も Core から借りる（知らない項目の名前を出さないため）
// restore --accept（作業 6.3）は、合言葉の作り方も Core から借りる（delete と同じ関数で、用途の語だけを変える）
// pending（作業 7.2）は、作った後に書き換えられた通報の判定も Core から借りる（結果の数え方と同じ判定にするため）
const {
  confirmWord,
  diffFields,
  readTime,
  millisOf,
  decidePhotoStep,
  heldCustom,
  restoredCustom,
  originalPathOf,
  collectPhotos,
  heldPathOf,
  latestResult,
  deadlineOf,
  receivedTimeOf,
  compareTimes,
  recordFingerprints,
  writtenAfterCreation,
} = require("./postModerationCore");

// MARK: - 定数

/** 結果の 3 種類（要件 7.2）。soratomo-admin.js の REVIEW_RESULTS は 2 種類なので借りない */
const REVIEW_RESULTS = Object.freeze(["no_violation", "violation", "hold"]);

/** 合言葉の形（postModerationCore.confirmWord が作る 16 進の小文字 8 桁） */
const CONFIRM_WORD_PATTERN = /^[0-9a-f]{8}$/;

/** 公開範囲の 3 種類（投稿の文書の visibility） */
const VISIBILITIES = Object.freeze(["public", "followers", "private"]);

/**
 * 控えの元の公開範囲（originalVisibility）で、visibility の欄が無い古い投稿を隠したことを表す語
 * （作業 5.2 の前に利用者が決めた・design.md「Data Models」の控え）。restore は、この語なら欄を消して元と同じに戻す
 */
const ORIGINAL_VISIBILITY_ABSENT = "absent";

/** 控えの写真の state の 3 種類（design.md「Data Models」の控え） */
const RECORD_PHOTO_STATES = Object.freeze(["planned", "moved", "missing"]);

/**
 * 控えの restoredAt があるのに時刻として読めない（Core の readTime が null）ときの問題の語
 * （作業 11.1 の F1・2026-12-26 利用者の決定。コンソールで書き間違えた値を「戻した後」と読まないため）
 */
const RESTORED_AT_PROBLEM = "控えの戻した日時（restoredAt）の形が合わない";

/** エラーの種類として出してよい形（code は英数字と「/」「.」「_」「-」、名前は英字だけ） */
const ERROR_CODE_PATTERN = /^[A-Za-z0-9_./-]{1,64}$/;
const ERROR_NAME_PATTERN = /^[A-Za-z]{1,64}$/;

/** 欄が無い（undefined）ときの表示。null は「無い」でなく形が合わない値として扱う（Core の読み方と同じ） */
const ABSENT = "（無い）";
/** 値の形が決まりに合わないときの表示（要件 8.6）。値そのものは出さない */
const MALFORMED = "（形が合わない）";

/** 出してよいファイル名の形（英数字と「.」「_」「-」だけ。design.md「Error Handling」の下の 2 行） */
const FILE_NAME_PATTERN = /^[A-Za-z0-9._-]{1,128}$/;

/** 日本時間の、協定世界時からのずれ（日本は夏時間が無いので固定でよい） */
const JST_OFFSET_MS = 9 * 60 * 60 * 1000;
/** Date が表せるミリ秒の上限（ECMAScript の決まり。これを超えると Invalid Date） */
const MAX_DATE_MS = 8.64e15;

/**
 * PostAdminError の文言の表（作業 3.2・要件 8.7）。本文を出してよいエラーは、ここにある固定の文言だけ。
 * 利用者の値（ID・置き場所・キャプションなど）を文言に差し込まない。キーは作業 4〜8 で要るものだけ足す。
 */
const ERROR_MESSAGES = Object.freeze({
  commandMissing: "コマンドの表に、そのコマンドの処理が無い（道具の作りの誤り）",
});

const USAGE = [
  "使い方: node scripts/post-admin.js <コマンド> …（リポジトリの直下で）",
  "  show <postId>",
  "  takedown <postId>",
  "  hide <postId>",
  "  stop <postId>",
  "  restore <postId> [--accept <合言葉>]",
  "  unstop <postId> | unstop --uid <uid>",
  "  posts <postId> | posts --uid <uid>",
  "  delete <postId> [--confirm <合言葉> [--leave-skipped]]",
  "  review <postId> --result no_violation|violation|hold",
  "  pending",
].join("\n");

// MARK: - 値の形

/**
 * 引数として受け付ける投稿 ID か。形は POST_ID_PATTERN、加えて先頭が「-」のものは断る
 * （POST_ID_PATTERN は「--uid」のような文字も通すので、オプションと取り違えないよう自前で足す）。
 * @param {unknown} value
 * @returns {boolean}
 */
function isPostIdArg(value) {
  return typeof value === "string" && POST_ID_PATTERN.test(value) && !value.startsWith("-");
}

/**
 * 引数として受け付ける uid か（isUid の形で、先頭が「-」でない）。
 * @param {unknown} value
 * @returns {boolean}
 */
function isUidArg(value) {
  return isUid(value) && !value.startsWith("-");
}

/**
 * 合言葉の形か（16 進の小文字 8 桁）。
 * @param {unknown} value
 * @returns {boolean}
 */
function isConfirmWordArg(value) {
  return typeof value === "string" && CONFIRM_WORD_PATTERN.test(value);
}

// MARK: - 出力の組み立て（作業 3.2・要件 8.5, 8.6）

/**
 * 記録から読んだ値を、形が決まりに合うときだけそのまま出す。
 * 欄が無い（undefined）なら「（無い）」、形が合わないなら「（形が合わない）」。値そのものは出さない（要件 8.6）。
 * isValid は、出してよい形だけを true にする関数（isPrintableId・isVisibility など）。
 * @param {unknown} value
 * @param {(v: unknown) => boolean} isValid
 * @returns {string}
 */
function shown(value, isValid) {
  if (value === undefined) return ABSENT;
  return isValid(value) ? String(value) : MALFORMED;
}

/**
 * 公開範囲の 3 種類のどれかか。
 * @param {unknown} value
 * @returns {boolean}
 */
function isVisibility(value) {
  return typeof value === "string" && VISIBILITIES.includes(value);
}

/**
 * 結果の 3 種類のどれかか。
 * @param {unknown} value
 * @returns {boolean}
 */
function isReviewResult(value) {
  return typeof value === "string" && REVIEW_RESULTS.includes(value);
}

/**
 * 出してよいファイル名か（英数字と「.」「_」「-」だけ）。
 * @param {unknown} value
 * @returns {boolean}
 */
function isShowableFileName(value) {
  return typeof value === "string" && FILE_NAME_PATTERN.test(value);
}

/**
 * 通報の理由を、表示名にして出す（通報の知らせと同じ表）。表に無い値は出さない。
 * REPORT_REASON_LABELS は素のオブジェクトなので、自分の持つキーだけを引く
 * （"constructor" などで、プロトタイプの関数を拾わないため）。
 * @param {unknown} value
 * @returns {string}
 */
function reasonLabel(value) {
  if (value === undefined) return ABSENT;
  if (typeof value === "string" && Object.hasOwn(REPORT_REASON_LABELS, value)) return REPORT_REASON_LABELS[value];
  return MALFORMED;
}

/**
 * ミリ秒（協定世界時の 1970 年からの数）を、日本時間の「YYYY-MM-DD HH:mm（日本時間）」にする。
 * 9 時間を足して getUTC* で読む（手元の時間帯の設定に左右されない。Intl やローカルの getter は使わない）。
 * 秒より下は切り捨てる。整数でない・Date で表せない・西暦 1〜9999 年の外は「（形が合わない）」。
 * @param {unknown} ms
 * @returns {string}
 */
function formatJst(ms) {
  if (!Number.isSafeInteger(ms) || Math.abs(ms) > MAX_DATE_MS) return MALFORMED;
  const date = new Date(ms + JST_OFFSET_MS);
  if (Number.isNaN(date.getTime())) return MALFORMED;
  const year = date.getUTCFullYear();
  if (year < 1 || year > 9999) return MALFORMED;
  const pad = (n, width = 2) => String(n).padStart(width, "0");
  return (
    `${pad(year, 4)}-${pad(date.getUTCMonth() + 1)}-${pad(date.getUTCDate())} ` +
    `${pad(date.getUTCHours())}:${pad(date.getUTCMinutes())}（日本時間）`
  );
}

/**
 * 記録の日時（Firestore の Timestamp）を、日本時間にして出す。
 * 欄が無ければ「（無い）」。読める時刻でない（コンソールで書いた map・null・壊れた値）なら「（形が合わない）」。
 * 読める時刻の判定は Core の readTime と同じ（今の結果・期限の判定と食い違わないため）。
 * @param {unknown} value
 * @returns {string}
 */
function formatTime(value) {
  if (value === undefined) return ABSENT;
  const time = readTime(value);
  return time === null ? MALFORMED : formatJst(millisOf(time));
}

// MARK: - 引数の解釈

/**
 * コマンドラインの引数を読む。足りない・余る・形の違う引数は、何も読み書きする前に { ok: false } で止める（要件 8.3）。
 * 受け付けるのは冒頭の「コマンド」の形だけ。オプションの順番の入れ替え・重ね書きは断る。
 * @param {string[]} argv process.argv.slice(2)
 * @returns {{ ok: false } | ({ ok: true, command: string } & Object)}
 */
function parseArgs(argv) {
  if (!Array.isArray(argv)) return { ok: false };
  const [command, ...rest] = argv;
  switch (command) {
    case "show":
    case "takedown":
    case "hide":
    case "stop":
      if (rest.length !== 1 || !isPostIdArg(rest[0])) return { ok: false };
      return { ok: true, command, postId: rest[0] };
    case "restore":
      if (rest.length === 1 && isPostIdArg(rest[0])) return { ok: true, command, postId: rest[0], accept: null };
      if (rest.length === 3 && isPostIdArg(rest[0]) && rest[1] === "--accept" && isConfirmWordArg(rest[2])) {
        return { ok: true, command, postId: rest[0], accept: rest[2] };
      }
      return { ok: false };
    case "unstop":
    case "posts":
      if (rest.length === 1 && isPostIdArg(rest[0])) return { ok: true, command, postId: rest[0], uid: null };
      if (rest.length === 2 && rest[0] === "--uid" && isUidArg(rest[1])) {
        return { ok: true, command, postId: null, uid: rest[1] };
      }
      return { ok: false };
    case "delete":
      if (rest.length === 0 || !isPostIdArg(rest[0])) return { ok: false };
      if (rest.length === 1) return { ok: true, command, postId: rest[0], confirm: null, leaveSkipped: false };
      if (rest[1] !== "--confirm" || !isConfirmWordArg(rest[2])) return { ok: false };
      if (rest.length === 3) return { ok: true, command, postId: rest[0], confirm: rest[2], leaveSkipped: false };
      if (rest.length === 4 && rest[3] === "--leave-skipped") {
        return { ok: true, command, postId: rest[0], confirm: rest[2], leaveSkipped: true };
      }
      return { ok: false };
    case "review":
      if (rest.length !== 3 || !isPostIdArg(rest[0]) || rest[1] !== "--result" || !REVIEW_RESULTS.includes(rest[2])) {
        return { ok: false };
      }
      return { ok: true, command, postId: rest[0], result: rest[2] };
    case "pending":
      if (rest.length !== 0) return { ok: false };
      return { ok: true, command };
    default:
      return { ok: false };
  }
}

// MARK: - コマンドの表

/**
 * まだ作っていないコマンド（作業 4〜8 で 1 つずつ置き換える）。deps に触れず、何も読み書きしない。
 * command は parseArgs が通した名前（決まった 10 個のどれか）なので、そのまま出してよい。
 * @param {Object} _deps
 * @param {{ command: string }} parsed
 * @returns {Promise<{ lines: string[], exitCode: 1 }>}
 */
async function notBuiltYet(_deps, { command }) {
  return { lines: [`${command}: まだ作っていない（何も読み書きしていない）`], exitCode: 1 };
}

/** コマンドの名前 → 処理。main は試験でこの表を差し替えられる（design.md「利用者が決めたこと」の作業 3.1 の前） */
const COMMANDS = Object.freeze({
  show: cmdShow,
  takedown: cmdTakedown,
  hide: cmdHide,
  stop: cmdStop,
  restore: cmdRestore,
  unstop: cmdUnstop,
  posts: cmdPosts,
  delete: cmdDelete,
  review: cmdReview,
  pending: cmdPending,
});

// MARK: - 接続

/**
 * 本番の deps を組み立てる。main が柵（引数・エミュレーターの環境変数）を通った後にだけ呼ぶ。
 * 接続先は固定の値だけで、引数で変えられない（要件 8.1）。認証は applicationDefault() だけ（要件 8.4）。
 * firebase-admin は functions/ を起点に読む（soratomo-admin.js と同じ実体。NODE_PATH に頼らない）。
 * @param {(name: string) => any} [requireFn] 試験で偽のモジュールを渡すための口。既定は functionsRequire
 * @returns {Object} PostAdminDeps（design.md「post-admin」）
 */
function loadProductionDeps(requireFn = functionsRequire) {
  const { initializeApp, applicationDefault } = requireFn("firebase-admin/app");
  const { getFirestore, FieldValue } = requireFn("firebase-admin/firestore");
  const { getAuth } = requireFn("firebase-admin/auth");
  const { getStorage } = requireFn("firebase-admin/storage");

  const app = initializeApp({ credential: applicationDefault(), projectId: EXPECTED_PROJECT_ID });
  return {
    db: getFirestore(app),
    auth: getAuth(app),
    photos: createPostPhotoGateway({ bucket: getStorage(app).bucket(EXPECTED_BUCKET) }),
    projectId: EXPECTED_PROJECT_ID,
    bucketName: EXPECTED_BUCKET,
    nowMs: Date.now,
    serverTimestamp: () => FieldValue.serverTimestamp(),
    // 欄を消す口（restore が、visibility の欄が無かった古い投稿を元と同じに戻すときだけ使う。作業 6.2）
    deleteField: () => FieldValue.delete(),
  };
}

// MARK: - エラー（作業 3.2・要件 8.7）

/**
 * 自前のエラー。文言は ERROR_MESSAGES の表のキーでしか選べず、自由な文を受け取らない
 * （利用者の値を本文に混ぜる道を、作りの上で無くすため）。知らないキーは TypeError で投げる。
 */
class PostAdminError extends Error {
  /** @param {string} key ERROR_MESSAGES のキー */
  constructor(key) {
    if (typeof key !== "string" || !Object.hasOwn(ERROR_MESSAGES, key)) {
      throw new TypeError("post-admin: PostAdminError の文言の表に無いキー");
    }
    super(ERROR_MESSAGES[key]);
    this.name = "PostAdminError";
    /** 文言の表のキー（errorKind は本文をここから引く） */
    this.key = key;
  }
}

/**
 * 失敗を、出してよい 1 語にする（要件 8.7）。
 *   - PostAdminError なら、表の固定の文言（err.message でなく、キーで表から引く。後から message を書き換えられても出ない）
 *   - ほかは code（無ければ名前）を、決まった形のときだけ。本文・cause・ほかの項目は出さない
 * @param {unknown} err
 * @returns {string}
 */
function errorKind(err) {
  if (err instanceof PostAdminError && typeof err.key === "string" && Object.hasOwn(ERROR_MESSAGES, err.key)) {
    return ERROR_MESSAGES[err.key];
  }
  const code = err && err.code;
  if (Number.isInteger(code) || (typeof code === "string" && ERROR_CODE_PATTERN.test(code))) return String(code);
  const name = err && err.name;
  if (typeof name === "string" && ERROR_NAME_PATTERN.test(name)) return name;
  return "不明なエラー";
}

// MARK: - 写真 1 枚を移す・戻す（作業 3.3・design.md「写真 1 枚の移し方・戻し方」）
//
// 順番は「読む → 決める → 写す → 読み戻す → 元を消す → 読み直す」（戻すときは「元を消す」から後が無い）。
// ⚠️ 元を消してよいのは、写した先を読み戻して「期待どおり」と確かめた後だけ（守る境界・要件 4.5）。
//    写しの答え（"copied"・"exists"）を門にしない。確かめが通らなければ、元を消さずに「まだ」で返す。
// ⚠️ 写す元と消す世代は、最初に stat で読んだ物をそのまま渡す（stat が世代の形を確かめている。
//    ゲートウェイの copy・remove には確かめを足さない。作業 3.3 の前の利用者の決定）。
// ⚠️ 答えは閉じた語だけ（置き場所・鍵・ファイル名を入れない・要件 8.5）。ゲートウェイの失敗（403・500 など）は
//    そのまま投げる。呼ぶ側（作業 5・6 のコマンド）が 1 枚ずつ受けて、種類だけを出し、残りの写真を続ける。

/** 写真の手順の引数が違うときの文言（固定。置き場所の値を入れない＝uid やファイル名を出さないため） */
const PHOTO_ARGS_MESSAGE =
  "post-admin: 写真の手順の引数は、ゲートウェイと { path, heldPath } で、heldPath は path の運営だけの場所にする";

/** 写しの答えのうち、読み戻しの確かめへ進んでよいもの（"exists" は、送り直しで 1 回目が通っていた場合を含む） */
const COPY_REACHED = new Set(["copied", "exists"]);
/** 消す答えのうち、「もう無い」と読んでよいもの（"changed" と知らない語は、消せていない側に倒す） */
const REMOVE_GONE = new Set(["deleted", "absent"]);

/**
 * まだ（pending）の答えを作る。reason は閉じた語だけ:
 *   - changed: 世代が変わっていた（読んだ後に置き直された）か、ゲートウェイの答えが知らない語だった
 *   - mismatch: 写した先（戻すなら元の場所）の中身・属性・鍵が、期待と違った（「写すときの決まり」の 4）
 *   - remains: 元を消した後に読み直したら、元の場所にまだ写真があった
 * @param {"changed"|"mismatch"|"remains"} reason
 * @returns {{ outcome: "pending", reason: "changed"|"mismatch"|"remains" }}
 */
function pendingPhoto(reason) {
  return { outcome: "pending", reason };
}

/**
 * 2 つの記録（ヘッダー・カスタム属性）が、キーの組も値もちょうど同じか。値は === で比べる。
 * どちらかが配列でないオブジェクトでなければ「違う」（元を消さない側に倒す）。
 * @param {unknown} a
 * @param {unknown} b
 * @returns {boolean}
 */
function sameEntries(a, b) {
  const isRecordLike = (value) => value !== null && typeof value === "object" && !Array.isArray(value);
  if (!isRecordLike(a) || !isRecordLike(b)) return false;
  const keys = Object.keys(a);
  if (keys.length !== Object.keys(b).length) return false;
  return keys.every((key) => Object.hasOwn(b, key) && a[key] === b[key]);
}

/**
 * 運営だけの場所の写真が、元から写したときの期待どおりか（「写すときの決まり」の 4・移す向き）。
 *   - 中身が同じで、先に生の鍵が無い（decidePhotoStep の移す向きの "finish"。「同じ」の決まりを写し書きしないため）
 *   - ヘッダー 5 つが元と同じ
 *   - カスタム属性が heldCustom(元の custom) とちょうど同じ（別名の鍵が元の鍵と同じ値であることも、ここに入る）
 * @param {Object} original 元（最初に stat で読んだ物）
 * @param {Object|null} held 運営だけの場所を stat で読んだ物（無ければ null）
 * @returns {boolean}
 */
function isHeldAsExpected(original, held) {
  if (held === null) return false;
  if (decidePhotoStep({ direction: "hold", original, held }) !== "finish") return false;
  return sameEntries(held.headers, original.headers) && sameEntries(held.custom, heldCustom(original.custom));
}

/**
 * 元の場所の写真が、運営だけの場所から戻したときの期待どおりか（「写すときの決まり」の 4・戻す向き）。
 *   - 中身が同じ（decidePhotoStep の戻す向きで、両方あるときの "done"）
 *   - ヘッダー 5 つが先と同じ
 *   - カスタム属性が restoredCustom(先の custom) とちょうど同じ（鍵が前の値に戻っていることも、ここに入る）
 * @param {Object} held 運営だけの場所（stat で読んだ物）
 * @param {Object|null} original 元の場所を stat で読んだ物（無ければ null）
 * @returns {boolean}
 */
function isRestoredAsExpected(held, original) {
  if (original === null) return false;
  if (decidePhotoStep({ direction: "restore", original, held }) !== "done") return false;
  return sameEntries(original.headers, held.headers) && sameEntries(original.custom, restoredCustom(held.custom));
}

/**
 * 写真の手順の引数を確かめる。path と heldPath が、同じ写真の「元の場所」と「運営だけの場所」の組であること。
 * 組が違うと、ほかの写真を運営だけの場所へ写したり、ほかの場所の写真を消したりするので、何も読む前に投げる。
 * @param {unknown} photos PostPhotoGateway
 * @param {unknown} options
 * @throws {TypeError} 文言は固定（PHOTO_ARGS_MESSAGE）
 */
function assertPhotoArgs(photos, options) {
  if (photos === null || typeof photos !== "object") throw new TypeError(PHOTO_ARGS_MESSAGE);
  if (options === null || typeof options !== "object") throw new TypeError(PHOTO_ARGS_MESSAGE);
  const { path, heldPath } = options;
  if (typeof path !== "string" || originalPathOf(heldPath) !== path) throw new TypeError(PHOTO_ARGS_MESSAGE);
}

/**
 * 写真 1 枚を、運営だけの場所へ移す（hide・takedown の写真の手）。design.md「状態の表」の「移す」の列のとおり:
 *   | 元   | 先                     | すること |
 *   | あり | なし                   | 写す → 読み戻す → 元を消す → 読み直す |
 *   | あり | あり・同じ・鍵なし     | 先を確かめる → 元を消す → 読み直す（前の回が、写した後で止まった分） |
 *   | あり | あり・同じ・先に鍵あり | 先を消して写し直す（その後は 1 行目と同じ） |
 *   | あり | あり・違う             | 触らない（conflict） |
 *   | なし | あり                   | 済み（moved） |
 *   | なし | なし                   | missing（控えに missing と書くのは呼ぶ側） |
 *
 * @param {Object} photos PostPhotoGateway（stat・copy・remove を使う）
 * @param {{ path: string, heldPath: string }} options path: 元の場所。heldPath: その運営だけの場所
 * @returns {Promise<{ outcome: "moved"|"missing"|"conflict" } | { outcome: "pending", reason: "changed"|"mismatch"|"remains" }>}
 * @throws {TypeError} 引数の組が違う（何も読まない）。ゲートウェイの失敗は、そのまま投げる（元は消していない）
 */
async function holdPhoto(photos, options) {
  assertPhotoArgs(photos, options);
  const { path, heldPath } = options;

  // 1. 読む（元と先の両方。続きからの判定は、控えの state でなく Storage に実在するかで決める）
  const original = await photos.stat(path);
  const held = await photos.stat(heldPath);

  // 2. 決める
  const step = decidePhotoStep({ direction: "hold", original, held });
  if (step === "done") return { outcome: "moved" };
  if (step === "missing") return { outcome: "missing" };
  if (step === "conflict") return { outcome: "conflict" };

  if (step === "copy") {
    if (held !== null) {
      // 先に生の鍵が付いている（中身は同じ）。前の値でない鍵で読めてしまうので、先を消してから写し直す。
      // 消すのは、いま読んだ先の世代だけ（読んだ後に置き直されていたら消さずに「まだ」）
      if (!REMOVE_GONE.has(await photos.remove(heldPath, held.generation))) return pendingPhoto("changed");
    }
    // 3. 写す（元の世代を固定・行き先はまだ無いときだけ・鍵は別名に持ちかえる）
    const copied = await photos.copy(original, heldPath, heldCustom(original.custom));
    if (!COPY_REACHED.has(copied)) return pendingPhoto("changed");
    // 4. 読み戻して確かめる（これが元を消す門）
    if (!isHeldAsExpected(original, await photos.stat(heldPath))) return pendingPhoto("mismatch");
  } else if (!isHeldAsExpected(original, held)) {
    // "finish"（前の回が写した後で止まった）。いま読んだ先で、同じ 4 の確かめをしてから元を消す
    return pendingPhoto("mismatch");
  }

  // 5. 元を、最初に読んだ世代を条件にして消す（読んだ後に置き直されていたら消さずに「まだ」）
  if (!REMOVE_GONE.has(await photos.remove(path, original.generation))) return pendingPhoto("changed");
  // 6. 読み直す（元の場所に写真が残っていないこと）
  if ((await photos.stat(path)) !== null) return pendingPhoto("remains");
  return { outcome: "moved" };
}

/**
 * 写真 1 枚を、元の場所へ戻す（restore の写真の手）。design.md「状態の表」の「戻す」の列のとおり:
 *   | 元   | 先         | すること |
 *   | あり | なし       | 何もしない（移す前に止まった分。restored） |
 *   | あり | あり・同じ | 元の属性と鍵が、先から戻したときと同じかを確かめる（作業 3.3 の前の利用者の決定）。違えば「まだ」 |
 *   | あり | あり・違う | 触らない（conflict） |
 *   | なし | あり       | 写す → 読み戻す（鍵は前の値へ戻す） |
 *   | なし | なし       | 控えが missing なら absent（飛ばす）。それ以外は missing（公開範囲を変えずに止めるのは呼ぶ側） |
 * 先（運営だけの場所）は消さない。消すのは、公開範囲を戻した後の後始末（作業 6.2）。
 *
 * @param {Object} photos PostPhotoGateway（stat・copy を使う。remove は呼ばない）
 * @param {{ path: string, heldPath: string, recordedState: unknown }} options recordedState: 控えのその写真の state
 * @returns {Promise<{ outcome: "restored"|"absent"|"missing"|"conflict" } | { outcome: "pending", reason: "changed"|"mismatch" }>}
 * @throws {TypeError} 引数の組が違う（何も読まない）。ゲートウェイの失敗は、そのまま投げる
 */
async function restorePhoto(photos, options) {
  assertPhotoArgs(photos, options);
  const { path, heldPath, recordedState } = options;

  // 1. 読む
  const original = await photos.stat(path);
  const held = await photos.stat(heldPath);

  // 2. 決める
  const step = decidePhotoStep({ direction: "restore", original, held, recordedState });
  if (step === "missing") return { outcome: "missing" };
  if (step === "conflict") return { outcome: "conflict" };
  if (step === "done") {
    // 両方無い（控えが missing）: もともと無かった写真。戻すものが無い
    if (original === null) return { outcome: "absent" };
    // 先が無い: 移す前に止まった分。元のまま使える
    if (held === null) return { outcome: "restored" };
    // 両方あって中身が同じ: 元の鍵と属性も見る。確かめずに「済み」とすると、後始末で鍵の唯一の控え（先）を消しうる
    return isRestoredAsExpected(held, original) ? { outcome: "restored" } : pendingPhoto("mismatch");
  }

  // 3. 写す（先の世代を固定・元の場所はまだ無いときだけ・鍵は前の名前へ戻す）
  const copied = await photos.copy(held, path, restoredCustom(held.custom));
  if (!COPY_REACHED.has(copied)) return pendingPhoto("changed");
  // 4. 読み戻して確かめる（同じ URL で読めるのは、鍵が前の値に戻っているときだけ）
  return isRestoredAsExpected(held, await photos.stat(path)) ? { outcome: "restored" } : pendingPhoto("mismatch");
}

// MARK: - アカウントの状態と、投稿数の数え直し（作業 3.4・design.md「post-admin」の readAccountState・recountPosts）
//
// ⚠️ 「無い」と読むのは、無いことを表す答えだけ（守る境界・要件 5.6）。
//    アカウント: getUser の失敗の code が "auth/user-not-found" のときだけ。
//    投稿者の記録: update() の失敗の code が数の 5 のときだけ（要確認 8 で、無い文書への update() が 5 で返ると実測）。
//    それ以外の失敗は、そのまま投げる。「まだ」「読めなかった」と出すのは、呼ぶ側（作業 4〜8 のコマンド）。
// ⚠️ 答えは閉じた語だけ（getUser の答え・uid・件数を外へ出さない・要件 8.5）。

/** uid の引数が違うときの文言（固定。値を入れない＝作り物でない uid や、uid に紛れた文字を出さないため） */
const UID_ARG_MESSAGE = "post-admin: アカウントと投稿数の手順の uid は、isUid の形の文字列にする";
/** getUser の答えの disabled が真偽値でないときの文言（固定） */
const ACCOUNT_SHAPE_MESSAGE = "post-admin: アカウントの disabled が真偽値でないので、状態を分けられない";
/** 数えた投稿の件数が 0 以上の整数でないときの文言（固定） */
const COUNT_SHAPE_MESSAGE = "post-admin: 数えた投稿の件数が 0 以上の整数でない";

/** Auth の「アカウントが無い」の code（firebase-admin 14.5.0 の FirebaseAuthError は、頭に "auth/" を付けて持つ） */
const AUTH_USER_NOT_FOUND = "auth/user-not-found";
/** Firestore の「文書が無い」の code（gRPC の NOT_FOUND。要確認 8 の実測は数の 5。文字の "5" や "not-found" は別物として扱う） */
const FIRESTORE_NOT_FOUND = 5;

/**
 * uid を、読む前に確かめる。「/」入りの uid は doc() で別の場所を指すので、何も読まずに投げる。
 * @param {unknown} uid
 * @throws {TypeError} 文言は固定（UID_ARG_MESSAGE）
 */
function assertUid(uid) {
  if (!isUid(uid)) throw new TypeError(UID_ARG_MESSAGE);
}

/**
 * アカウントの状態を、使える（usable）・止めている（stopped）・無い（missing）の 3 つに分ける（要件 1.3）。
 *   - missing は、getUser の失敗の code が "auth/user-not-found" のときだけ。ほかの失敗（通信・権限・上限）は投げ直す
 *     （読めなかったのに「無い」と出すと、止める必要が無いと誤って読める・守る境界）
 *   - disabled が true／false のどちらでもない答えは、分けずに投げる（使える・止めている、のどちらとも決めない。
 *     写真の stat が、形の違う属性で投げるのと同じ向き）
 * @param {{ getUser(uid: string): Promise<{ disabled: boolean }> }} auth
 * @param {string} uid
 * @returns {Promise<"usable"|"stopped"|"missing">}
 * @throws {TypeError} uid の形が違う（getUser を呼ばない）・disabled が真偽値でない。getUser のほかの失敗は、そのまま投げる
 */
async function readAccountState(auth, uid) {
  assertUid(uid);
  let user;
  try {
    user = await auth.getUser(uid);
  } catch (err) {
    if (err && err.code === AUTH_USER_NOT_FOUND) return "missing";
    throw err;
  }
  const disabled = user !== null && typeof user === "object" ? user.disabled : undefined;
  if (disabled === true) return "stopped";
  if (disabled === false) return "usable";
  throw new TypeError(ACCOUNT_SHAPE_MESSAGE);
}

/** setAccountDisabled の disabled が真偽値でないときの文言（固定） */
const DISABLED_ARG_MESSAGE = "post-admin: アカウントの有効・無効の手順の disabled は、真偽値にする";

/**
 * アカウントの有効・無効を、渡した向きにそろえる（stop・unstop・takedown の芯。作業 5.1・design.md「stop・unstop の細部」）。
 *   1. readAccountState で読む（uid の形もここで確かめる。読めなければ、書かずに投げる）
 *   2. アカウントが無ければ、書かずに "missing"
 *   3. もうその状態なら、書かずに "unchanged"（同じ 1 行をもう一度流しても、二重に書かない・要件 2.8）
 *   4. 違うときだけ updateUser(uid, { disabled }) を 1 回。書き換えるのは disabled だけ
 * updateUser の答え（アカウントの記録）は使わない・外へ出さない（要件 8.5）。書き込みの失敗は、そのまま投げる。
 * @param {{ getUser(uid: string): Promise<{ disabled: boolean }>,
 *           updateUser(uid: string, p: { disabled: boolean }): Promise<unknown> }} auth
 * @param {string} uid
 * @param {boolean} disabled true＝止める・false＝戻す
 * @returns {Promise<"changed"|"unchanged"|"missing">}
 * @throws {TypeError} disabled が真偽値でない・uid の形が違う（どちらも何も読まない）。読み書きのほかの失敗は、そのまま投げる
 */
async function setAccountDisabled(auth, uid, disabled) {
  if (typeof disabled !== "boolean") throw new TypeError(DISABLED_ARG_MESSAGE);
  const state = await readAccountState(auth, uid);
  if (state === "missing") return "missing";
  if ((state === "stopped") === disabled) return "unchanged";
  await auth.updateUser(uid, { disabled });
  return "changed";
}

/**
 * 問い合わせの件数を、サーバーで数える（count()。文書の中身は読まない）。
 * 件数が 0 以上の安全な整数でなければ投げる（形の違う数を、投稿数として書かないため）。
 * 数える側の失敗は、code が何でも（5 でも）そのまま投げる。「記録が無い」と読むのは update() の失敗だけ。
 * @param {Object} query Firestore の問い合わせ
 * @returns {Promise<number>}
 */
async function countOf(query) {
  const snapshot = await query.count().get();
  const count = snapshot.data().count;
  if (!Number.isSafeInteger(count) || count < 0) throw new TypeError(COUNT_SHAPE_MESSAGE);
  return count;
}

/**
 * 1 つの記録の postsCount だけを update() で書く。文書が無い（code が数の 5）なら、作らずに "no_record"。
 * set・merge は使わない（無い記録を新しく作らないため・要件 11.4）。
 * @param {Object} ref 文書の参照
 * @param {number} count
 * @returns {Promise<"updated"|"no_record">}
 */
async function updatePostsCount(ref, count) {
  try {
    await ref.update({ postsCount: count });
    return "updated";
  } catch (err) {
    if (err && err.code === FIRESTORE_NOT_FOUND) return "no_record";
    throw err;
  }
}

/**
 * 投稿者の投稿数を、アプリの投稿の削除と同じ条件で数え直す（要件 11.4・E7）。
 * アプリの FirestoreService.recountPostsCount と同じ形:
 *   - users/{uid}.postsCount         ＝ posts where userId == uid の件数（非公開・フォロワー限定を含む全部）
 *   - publicProfiles/{uid}.postsCount ＝ 上に visibility == "public" を足した件数（公開だけ）
 * 順番: 2 つとも数え終えてから書く（数える途中で失敗したら、何も書かない）。書くのは users → publicProfiles（アプリと同じ）。
 * 記録が無い側は、作らずに "no_record"（失敗にしない）。users が no_record でも publicProfiles は書く。
 * users の書き込みが 5 以外で失敗したら、publicProfiles は試さずに投げる（どちらも、同じ 1 行をもう一度流せば書き直る）。
 * @param {Object} db Firestore
 * @param {string} uid 投稿者の uid
 * @returns {Promise<{ users: "updated"|"no_record", publicProfiles: "updated"|"no_record" }>}
 * @throws {TypeError} uid の形が違う（何も読まない）・件数の形が違う（何も書かない）。読み書きのほかの失敗は、そのまま投げる
 */
async function recountPosts(db, uid) {
  assertUid(uid);
  // 1. 数える（書く前に、2 つとも数え終える）
  const ownPosts = db.collection("posts").where("userId", "==", uid);
  const allCount = await countOf(ownPosts);
  const publicCount = await countOf(ownPosts.where("visibility", "==", "public"));
  // 2. 書く（postsCount だけ。記録が無ければ作らない）
  const users = await updatePostsCount(db.collection("users").doc(uid), allCount);
  const publicProfiles = await updatePostsCount(db.collection("publicProfiles").doc(uid), publicCount);
  return { users, publicProfiles };
}

// MARK: - show（作業 4.1・design.md「post-admin」の「show の細部」・要件 1.1〜1.8, 5.5）
//
// ⚠️ 読むだけ。Firestore の書く口・Auth の updateUser・写真のゲートウェイ（deps.photos）に 1 回も触れない。
//    写真の置き場所は、Storage を読まずに、投稿の文書と控えから組み立てる（道具は写真を開かない・要件 1.5）。
// ⚠️ 投稿・控え・通報の読み込みの失敗は、そのまま投げる（main が種類だけを出して 1）。
//    アカウントの読み込みの失敗だけは、ここで受けて、読めた分と一緒に出す（Error Handling の行）。
// ⚠️ 出す値は、形を確かめた ID・決まった語・数・日時だけ。reportedUserId は件数にだけ使う。

/** 次に流す 1 行の頭（リポジトリの直下で流す形） */
const COMMAND_PREFIX = "node scripts/post-admin.js";
const MINUTE_MS = 60 * 1000;
const HOUR_MS = 60 * MINUTE_MS;

/** 結果の表示名 */
const RESULT_LABELS = Object.freeze({ no_violation: "違反なし", violation: "違反", hold: "保全中" });
/** アカウントの状態の表示名 */
const ACCOUNT_LABELS = Object.freeze({ usable: "使える", stopped: "止めている", missing: "無い（アカウントがもう無い）" });
/** 控えの写真の state の表示（moved は運営だけの場所を出す） */
const RECORD_PHOTO_NOTES = Object.freeze({
  planned: "まだ移していない記録（元の場所）",
  moved: "移した（運営だけの場所）",
  missing: "移すときに元も先も無かった記録",
});

/**
 * 今の結果（latestResult の答え）の表示。show の「今の結果」と review の「書く前の今の結果」で同じ書き方にする（作業 7.1）。
 * @param {{ result: string|null, reviewedAtMs: number|null, broken: boolean }} latest
 * @returns {string}
 */
function latestResultText(latest) {
  if (latest.broken) return "保全中として扱う（結果が食い違う・形が合わない記録がある）";
  if (latest.result === null) return "まだ無い";
  return `${latest.result}（${RESULT_LABELS[latest.result]}・${formatJst(latest.reviewedAtMs)}）`;
}

/**
 * 時間の長さを「H 時間 M 分」にする（分より下は切り捨て）。0 以上の安全な整数でなければ「（形が合わない）」。
 * @param {unknown} ms
 * @returns {string}
 */
function formatDuration(ms) {
  if (!Number.isSafeInteger(ms) || ms < 0) return MALFORMED;
  return `${Math.floor(ms / HOUR_MS)} 時間 ${Math.floor((ms % HOUR_MS) / MINUTE_MS)} 分`;
}

/**
 * 読める期限（deadlineOf の 0 でも null でもない答え）の表示。show の「期限」の行と pending の通報の行で同じ書き方にする
 * （作業 7.2 で show からまとめた。show の出力は変わらない）。
 * @param {number} deadline 期限のミリ秒
 * @param {number} now 今の時刻のミリ秒
 * @returns {string}
 */
function deadlineRestText(deadline, now) {
  const rest = deadline - now;
  return rest >= 0 ? `${formatJst(deadline)}・残り ${formatDuration(rest)}` : `${formatJst(deadline)}・${formatDuration(-rest)}過ぎた`;
}

/**
 * 置き場所を出す形にする。最後の段（ファイル名）が出してよい形でなければ、その段だけを伏せる。
 * ほかの段は、形を確かめた物だけが来る（種類・公開範囲は決まった語、uid は isPrintableId、投稿 ID は parseArgs）。
 * @param {string} path
 * @returns {string}
 */
function shownPath(path) {
  const cut = path.lastIndexOf("/");
  return isShowableFileName(path.slice(cut + 1)) ? path : `${path.slice(0, cut + 1)}（ファイル名の形が合わない）`;
}

/**
 * 通報 1 件の受け付けた時刻（Core の receivedTimeOf＝文書の作成時刻。deadlineOf と同じ判定）。
 * @param {{ data: Object, createTime: unknown, updateTime: unknown }} report ReportSnap
 * @returns {{ ms: number|null, text: string }}
 */
function receivedOf(report) {
  const time = receivedTimeOf(report);
  if (time === null) return { ms: null, text: MALFORMED };
  return { ms: millisOf(time), text: formatJst(millisOf(time)) };
}

/**
 * 持ち主（投稿の userId → 控えの ownerId の順）と、形の問題を調べる。isPrintableId の形でなければ持ち主にしない。
 * checkVisibility が false なら、公開範囲の形は問題に入れない（posts は持ち主だけを見る。作業 4.2）。
 * @param {Object|null} post
 * @param {Object|null} record
 * @param {{ checkVisibility?: boolean }} [options]
 * @returns {{ ownerId: string|null, problems: string[] }}
 */
function inspectOwner(post, record, { checkVisibility = true } = {}) {
  const problems = [];
  const postOwnerOk = post !== null && isPrintableId(post.userId);
  const recordOwnerOk = record !== null && isPrintableId(record.ownerId);
  if (post !== null && !postOwnerOk) problems.push("投稿の持ち主（userId）の形が合わない");
  // 欄が無い（古い投稿）は、アプリと同じく公開と読むので問題にしない（2026-12-19 利用者の決定）。知らない値・null は問題
  if (checkVisibility && post !== null && post.visibility !== undefined && !isVisibility(post.visibility)) {
    problems.push("投稿の公開範囲（visibility）の形が合わない");
  }
  if (record !== null && !recordOwnerOk) problems.push("控えの持ち主（ownerId）の形が合わない");
  if (postOwnerOk && recordOwnerOk && post.userId !== record.ownerId) {
    problems.push("投稿の持ち主と、控えの持ち主が違う（値は出さない）");
  }
  let ownerId = null;
  if (post !== null) ownerId = postOwnerOk ? post.userId : null;
  else if (record !== null) ownerId = recordOwnerOk ? record.ownerId : null;
  return { ownerId, problems };
}

/**
 * 投稿の公開範囲の表示（show と posts で同じ書き方にする）。欄が無い古い投稿は、アプリと同じく公開と読む。
 * @param {Object} post
 * @returns {string}
 */
function visibilityText(post) {
  return post.visibility === undefined ? `${ABSENT}（アプリは public と読む）` : shown(post.visibility, isVisibility);
}

/**
 * 控えの元の公開範囲の表示。absent（欄が無い古い投稿を隠した印・作業 5.2）は「（無かった）」と出す。
 * ほかは公開範囲の 3 種類だけを出し、合わなければ「（形が合わない）」（欄が無ければ「（無い）」）。
 * @param {unknown} value 控えの originalVisibility
 * @returns {string}
 */
function originalVisibilityText(value) {
  return value === ORIGINAL_VISIBILITY_ABSENT ? "（無かった）（アプリは public と読む）" : shown(value, isVisibility);
}

/**
 * 投稿の写真の枚数の表示（images の要素の数＝アプリで見える枚数。show と posts で同じ数え方にする）。
 * @param {Object} post
 * @returns {string}
 */
function photoCountText(post) {
  if (post.images === undefined) return ABSENT;
  return Array.isArray(post.images) ? `${post.images.length} 枚` : MALFORMED;
}

/**
 * Firebase コンソールの Storage のフォルダの URL を作る（作業 10.5・要確認 4 のうち URL の形だけ済み・2026-12-25 に本番で確かめた）。
 * ルートの後ろに、各段を「~2F{段}」で続ける。「?」の後ろと末尾の「/」は付けない。
 * @param {string} projectId 形を確かめ済みのプロジェクト ID
 * @param {string} bucket 形を確かめ済みのバケット名
 * @param {string[]} folderSegments どれも形を確かめ済みの段（uid・公開範囲・投稿 ID・種類・moderation）
 * @returns {string}
 */
function storageFolderConsoleUrl(projectId, bucket, folderSegments) {
  const folder = folderSegments.map((segment) => `~2F${segment}`).join("");
  return `https://console.firebase.google.com/project/${projectId}/storage/${bucket}/files/${folder}`;
}

/**
 * 写真の置き場所の行と、そのフォルダのコンソールの URL の行（Storage は読まない）。
 * URL は、置き場所を出した写真のフォルダ（ファイル名を除いた段）から作り、同じフォルダは最初の 1 回だけ出す。
 * 形が合わない写真からは作らない。ファイル名だけを伏せた写真は、フォルダは形を確かめた段だけなので出す。
 * restoredAtMalformed（控えの restoredAt があるのに時刻として読めない・F1）で投稿があるときは、元の場所の写真に加えて
 * 運営だけの場所のフォルダ（moderation/{uid}/{postId}）も 1 行と URL で出す（戻した後かが控えから分からないため）。
 * @returns {string[]}
 */
function photoLocationLines({ post, record, hidden, restoredAtMalformed, ownerId, postId, projectId, bucketName }) {
  /** 出した置き場所のフォルダ（重なりを除き、最初に出た順） */
  const folders = new Set();
  /** 置き場所を出す形にし、そのフォルダを覚える */
  const location = (path) => {
    folders.add(path.slice(0, path.lastIndexOf("/")));
    return shownPath(path);
  };
  const lines = ["写真の置き場所（Storage。道具は写真を開かない）:"];
  if (ownerId === null) return [...lines, "  （持ち主が分からないか形が合わないので、出せない）"];
  if (record !== null && (hidden || post === null)) {
    const photos = record.photos;
    if (!Array.isArray(photos)) return [...lines, `  控えの写真の欄: ${photos === undefined ? ABSENT : MALFORMED}`];
    if (photos.length === 0) lines.push("  （控えに写真が無い）");
    for (const entry of photos) {
      const path = entry !== null && typeof entry === "object" ? entry.path : undefined;
      const heldPath = heldPathOf(path, { ownerId, postId });
      if (heldPath === null) {
        lines.push(`  - ${MALFORMED}`);
      } else if (entry.state === "moved") {
        lines.push(`  - ${location(heldPath)}（${RECORD_PHOTO_NOTES.moved}）`);
      } else if (typeof entry.state === "string" && Object.hasOwn(RECORD_PHOTO_NOTES, entry.state)) {
        lines.push(`  - ${location(path)}（${RECORD_PHOTO_NOTES[entry.state]}）`);
      } else {
        lines.push(`  - ${location(path)}（状態の形が合わない）`);
      }
    }
  } else if (post !== null) {
    const { photos } = collectPhotos(post, { ownerId, postId, bucketName });
    if (photos.length === 0) lines.push("  （置き場所の分かる写真が無い）");
    for (const photo of photos) lines.push(`  - ${location(photo.path)}`);
    // 控えの restoredAt が読めない（F1・2026-12-26 利用者の決定）: 戻した後かが控えから分からないので、
    // 運営だけの場所のフォルダも出す（手順書 6 章で両方の場所を見るため）。写真ごとには出さない
    // （控えの state は restore が書き直さないので、「移した」は今どこにあるかを言わない）。
    // ownerId は inspectOwner が、postId は引数の読み取りが形を確かめ済み
    if (restoredAtMalformed) {
      const heldFolder = `moderation/${ownerId}/${postId}`;
      folders.add(heldFolder);
      lines.push(`  - ${heldFolder}/ の下（運営だけの場所。戻した後かが控えから分からないので、こちらも見る）`);
    }
  }
  if (post !== null) {
    const { skipped } = collectPhotos(post, { ownerId, postId, bucketName });
    if (skipped.length > 0) {
      lines.push(`形が合わない写真: ${skipped.length} 件（位置: ${skipped.join("・")}。道具では動かさない。コンソールで見る）`);
    }
  }
  if (folders.size > 0) {
    lines.push("写真のフォルダ（コンソール）:");
    for (const folder of folders) lines.push(`  - ${storageFolderConsoleUrl(projectId, bucketName, folder.split("/"))}`);
  }
  return lines;
}

/**
 * 次に流す 1 行（design.md「show の細部」の表）。
 * @returns {string[]}
 */
function nextCommandLines({ postId, post, record, reportCount, latest, problems }) {
  const cmd = (rest) => `${COMMAND_PREFIX} ${rest}`;
  if (problems.length > 0) return ["  手順書の 6 章（コンソールで行うとき）で、文書を確かめる"];
  const lines = [];
  if (record !== null && record.restoredAt === undefined && post !== null && post.visibility !== "private") {
    lines.push(`  隠し直す: ${cmd(`hide ${postId}`)}`);
  }
  if (post === null) {
    if (record !== null) lines.push(`  消す（控えと運営だけの場所が残っている）: ${cmd(`delete ${postId}`)}`);
    else {
      // 結果ごとに 1 行ずつ（「a|b|c」の形で出すと、貼ったときにシェルのパイプになり、選んでいない結果で流れるため）
      for (const result of REVIEW_RESULTS) {
        lines.push(`  結果を書く（${RESULT_LABELS[result]}）: ${cmd(`review ${postId} --result ${result}`)}`);
      }
    }
  } else if (record === null) {
    lines.push(`  違反なら（隠す＋止める）: ${cmd(`takedown ${postId}`)}`);
    lines.push(
      reportCount > 0
        ? `  違反でなければ（結果を書く）: ${cmd(`review ${postId} --result no_violation`)}`
        : "  違反でなければ: 流すものは無い（通報が無いので、結果を書く所が無い）"
    );
  } else if (record.restoredAt !== undefined) {
    lines.push(`  後始末の続き: ${cmd(`restore ${postId}`)}`);
  } else {
    lines.push(`  ほかの投稿を見る: ${cmd(`posts ${postId}`)}`);
    lines.push(`  違反なら（消す）: ${cmd(`delete ${postId}`)}`);
    lines.push(`  違反でなければ（戻す）: ${cmd(`restore ${postId}`)}`);
  }
  if (latest.result !== "hold") return lines;
  return [
    ...lines.filter((line) => !line.includes(` restore ${postId}`) && !line.includes(` delete ${postId}`)),
    "  保全中なので、戻す・消すは流さない（手順書の 3 章）",
  ];
}

/**
 * show: 通報と投稿の今の状態を見る（読むだけ）。
 * @param {Object} deps PostAdminDeps（db・auth・projectId・bucketName・nowMs を使う。photos は使わない）
 * @param {{ postId: string }} parsed
 * @returns {Promise<{ lines: string[], exitCode: 0|1 }>}
 */
async function cmdShow(deps, { postId }) {
  const { db, auth, projectId, bucketName, nowMs } = deps;
  // 1. 読む（失敗は投げる。get と where の等式だけ。並び順・上限なし＝複合インデックスが要らない）
  const postSnap = await db.collection("posts").doc(postId).get();
  const recordSnap = await db.collection("moderationRecords").doc(postId).get();
  const reportsSnap = await db.collection("reports").where("postId", "==", postId).get();
  const post = postSnap.exists ? postSnap.data() : null;
  const record = recordSnap.exists ? recordSnap.data() : null;
  // 通報は ReportSnap（中身・作成時刻・更新時刻）で Core に渡す（結果の数え方に要る。作業 4.1a）
  const reports = reportsSnap.docs.map((doc) => ({ data: doc.data(), createTime: doc.createTime, updateTime: doc.updateTime }));

  const lines = [`投稿 ID: ${postId}`];
  if (post === null && record === null && reports.length === 0) {
    lines.push("投稿・通報・控えのどれも無い（投稿 ID を確かめる）");
    return { lines, exitCode: 1 };
  }
  const { ownerId, problems } = inspectOwner(post, record);
  // 控えの restoredAt があるのに時刻として読めない（F1）。「戻した後」とは読まない。
  // 形の問題に足すのは投稿の文書があるときだけ（無ければ delete の 1 回目もこの形を見ないので、次は今どおり delete）
  const restoredAtMalformed = record !== null && record.restoredAt !== undefined && readTime(record.restoredAt) === null;
  if (post !== null && restoredAtMalformed) problems.push(RESTORED_AT_PROBLEM);
  const hidden = record !== null && record.restoredAt === undefined;
  let exitCode = problems.length > 0 ? 1 : 0;

  // 2. 通報（受け付けた順。読めない時刻は先頭）・期限・今の結果
  if (reports.length === 0) {
    lines.push("通報: 0 件（この投稿への通報は無い）");
  } else {
    const rows = reports.map((report) => ({ report, received: receivedOf(report) }));
    rows.sort((a, b) => {
      if (a.received.ms === b.received.ms) return 0;
      if (a.received.ms === null) return -1;
      if (b.received.ms === null) return 1;
      return a.received.ms - b.received.ms;
    });
    lines.push(`通報: ${reports.length} 件`);
    for (const { report, received } of rows) {
      lines.push(`  - ${reasonLabel(report.data.reason)}・受け付けた時刻: ${received.text}`);
    }
    if (ownerId !== null) {
      const differ = reports.filter((report) => report.data.reportedUserId !== ownerId).length;
      if (differ > 0) lines.push(`  ⚠️ 通報に書かれた投稿者が、持ち主と違う通報: ${differ} 件（値は出さない）`);
    }
    const deadline = deadlineOf(reports);
    if (deadline === null) lines.push("期限: 結果の無い通報は無い");
    else if (deadline === 0) lines.push("期限: 受け付けた時刻が読めない通報があるので、もう過ぎたものとして扱う");
    else lines.push(`期限: ${deadlineRestText(deadline, nowMs())}`);
  }
  const latest = latestResult({ reports, record });
  lines.push(`今の結果: ${latestResultText(latest)}`);

  // 3. 投稿・隠しているか
  if (post === null) {
    lines.push("投稿の文書: 無い（消されたか、投稿 ID が違う）");
  } else {
    lines.push(
      "投稿の文書: あり",
      `  作成日時: ${formatTime(post.createdAt)}`,
      `  公開範囲: ${visibilityText(post)}`,
      `  写真: ${photoCountText(post)}`
    );
  }
  if (record === null) lines.push("隠しているか: 隠していない");
  else if (hidden) {
    lines.push(
      `隠しているか: 隠している（隠した日時: ${formatTime(record.hiddenAt)}・元の公開範囲: ` +
        `${originalVisibilityText(record.originalVisibility)}）`
    );
    if (post !== null && post.visibility !== "private") lines.push("  ⚠️ 控えがあるのに、公開範囲が private でない");
  } else if (restoredAtMalformed) {
    lines.push(`隠しているか: 分からない（${RESTORED_AT_PROBLEM}）`);
  } else {
    lines.push(`隠しているか: 戻した（後始末が残っている・戻した日時: ${formatTime(record.restoredAt)}）`);
  }

  // 4. アカウント（読めなければ、ここで受けて 1）
  if (ownerId === null) {
    lines.push("アカウント: 持ち主が分からないか形が合わないので、読まない");
  } else {
    lines.push(`持ち主（uid）: ${ownerId}`);
    try {
      lines.push(`アカウント: ${ACCOUNT_LABELS[await readAccountState(auth, ownerId)]}`);
    } catch (err) {
      lines.push(`アカウント: 読めなかった（${errorKind(err)}）`);
      exitCode = 1;
    }
  }
  for (const problem of problems) lines.push(`⚠️ ${problem}`);

  // 5. コンソールの場所（文書は URL・写真は置き場所の文字と、そのフォルダの URL。作業 10.5・要確認 4 は URL の形だけ済み）
  lines.push("コンソールの場所:");
  if (post !== null) lines.push(`  投稿の文書: ${firestoreConsoleUrl(projectId, ["posts", postId])}`);
  if (record !== null) lines.push(`  控え: ${firestoreConsoleUrl(projectId, ["moderationRecords", postId])}`);
  lines.push(...photoLocationLines({ post, record, hidden, restoredAtMalformed, ownerId, postId, projectId, bucketName }));

  // 6. 次に流す 1 行
  lines.push("次に流す 1 行:", ...nextCommandLines({ postId, post, record, reportCount: reports.length, latest, problems }));
  return { lines, exitCode };
}

// MARK: - posts（作業 4.2・design.md「post-admin」の「posts の細部」・要件 5.1〜5.3, 5.6）
//
// 同じ人の投稿の一覧（読むだけ）。出すのは、相手の 1 行・投稿ごとの 4 項目・合計の件数だけ。
// ⚠️ 読み込みの失敗は投げる（main が種類だけを出して 1）。0 件・「無い」と読み替えない（要件 5.6）。
// 相手の決め方（readPostAndRecord・resolveOwner・unresolvedLines・targetLine）は、unstop も同じものを使う
// （2026-12-20 利用者の決定 ①。stop は投稿の文書だけで決めるので、resolveOwner は使わない）。

/** 断るときの、6 章の案内の後半（posts・stop・unstop で同じ文） */
const CONSOLE_CHAPTER_GUIDE = "手順書の 6 章（コンソールで行うとき）で、文書を確かめる";

/**
 * 投稿と控えを、この順に読む（失敗は投げる。投稿の読み込みに失敗したら、控えへは進まない）。
 * @param {Object} db
 * @param {string} postId
 * @returns {Promise<{ post: Object|null, record: Object|null }>}
 */
async function readPostAndRecord(db, postId) {
  const postSnap = await db.collection("posts").doc(postId).get();
  const recordSnap = await db.collection("moderationRecords").doc(postId).get();
  return {
    post: postSnap.exists ? postSnap.data() : null,
    record: recordSnap.exists ? recordSnap.data() : null,
  };
}

/**
 * posts・unstop の相手を決める。投稿の userId（投稿があるとき）→ 控えの ownerId（投稿が無いとき）→ --uid。
 * --uid のときは文書を読まない。見るのは持ち主の 2 項目だけ（公開範囲の形では断らない）。
 *   - 投稿も控えも無い → ownerId は null・problems は空（相手が分からない）
 *   - 持ち主の形が合わない・投稿と控えの持ち主が違う → problems に入れる（ownerId は使わない）
 * @param {Object} db
 * @param {{ postId: string|null, uid: string|null }} parsed
 * @returns {Promise<{ ownerId: string|null, source: string|null, problems: string[] }>}
 */
async function resolveOwner(db, { postId, uid }) {
  if (postId === null) return { ownerId: uid, source: "渡した uid", problems: [] };
  const { post, record } = await readPostAndRecord(db, postId);
  if (post === null && record === null) return { ownerId: null, source: null, problems: [] };
  const { ownerId, problems } = inspectOwner(post, record, { checkVisibility: false });
  return { ownerId, source: post !== null ? "投稿の文書の持ち主" : "控えの持ち主（投稿の文書は無い）", problems };
}

/**
 * 相手が決まらなかったときの行（決まったときは null）。
 * @param {{ ownerId: string|null, problems: string[] }} target resolveOwner の答え
 * @param {{ command: "posts"|"unstop", refusal: string }} options refusal は「一覧は出さない」のような、断る中身の語
 * @returns {string[]|null}
 */
function unresolvedLines({ ownerId, problems }, { command, refusal }) {
  if (problems.length > 0) return [...problems.map((problem) => `⚠️ ${problem}`), `${refusal}。${CONSOLE_CHAPTER_GUIDE}`];
  if (ownerId !== null) return null;
  return [
    "投稿の文書も控えも無いので、相手が分からない（投稿 ID を確かめる）",
    `  uid が分かっていれば: ${COMMAND_PREFIX} ${command} --uid <uid>`,
  ];
}

/**
 * 頭の 1 行（相手の uid と決め方）。uid は isPrintableId の形でなければ値を出さない（isUid はほかの形も通すため）。
 * @param {{ ownerId: string, source: string }} target
 * @returns {string}
 */
function targetLine({ ownerId, source }) {
  return `相手（uid）: ${shown(ownerId, isPrintableId)}（${source}）`;
}

/**
 * posts: 同じ人の投稿の一覧を見る（読むだけ）。
 * 相手は、投稿の userId（投稿があるとき）→ 控えの ownerId（投稿が無いとき）→ --uid。
 * 持ち主の形が合わない・投稿と控えの持ち主が違うときは、一覧を出さずに 1（show と同じ。2026-12-20 利用者の決定）。
 * @param {Object} deps PostAdminDeps（db だけを使う）
 * @param {{ postId: string|null, uid: string|null }} parsed
 * @returns {Promise<{ lines: string[], exitCode: 0|1 }>}
 */
async function cmdPosts(deps, { postId, uid }) {
  const { db } = deps;
  // 1. 相手を決める（失敗は投げる。投稿の読み込みに失敗しても、控えへは進まない）
  const lines = postId === null ? [] : [`投稿 ID: ${postId}`];
  const target = await resolveOwner(db, { postId, uid });
  const refused = unresolvedLines(target, { command: "posts", refusal: "一覧は出さない" });
  if (refused !== null) return { lines: [...lines, ...refused], exitCode: 1 };
  const { ownerId } = target;

  // 2. 一覧を読む（等式だけ。並び順・上限なし＝複合インデックスが要らない・作成日時の無い文書も落ちない）
  const snap = await db.collection("posts").where("userId", "==", ownerId).get();
  const rows = snap.docs.map((doc) => {
    const data = doc.data();
    return { id: doc.id, data, time: readTime(data.createdAt) };
  });
  // 作成日時の無い・読めない投稿が先頭、ほかは新しい順。同じなら投稿 ID の順（毎回同じ並びにするため）
  rows.sort((a, b) => {
    if ((a.time === null) !== (b.time === null)) return a.time === null ? -1 : 1;
    const byTime = a.time === null ? 0 : compareTimes(b.time, a.time);
    if (byTime !== 0) return byTime;
    if (a.id === b.id) return 0;
    return a.id < b.id ? -1 : 1;
  });

  // 3. 出す（投稿ごとに 4 項目だけ）
  lines.push(targetLine(target));
  for (const { id, data } of rows) {
    lines.push(
      `  - ${shown(id, isPostIdArg)}・作成日時: ${formatTime(data.createdAt)}・` +
        `公開範囲: ${visibilityText(data)}・写真: ${photoCountText(data)}`
    );
  }
  lines.push(`合計: ${rows.length} 件`);
  return { lines, exitCode: 0 };
}

// MARK: - stop・unstop（作業 5.1・design.md「post-admin」の「stop・unstop の細部」・要件 2.2, 2.4〜2.6, 2.8, 3.8, 5.4）
//
// 書くのは Auth の updateUser の disabled だけ（setAccountDisabled）。Firestore の書く口と写真の口は使わない。
// ⚠️ stop の相手は投稿の文書の持ち主だけ。文書が無ければ、控えや通報から相手を決めずに断る（要件 2.4, 2.5）。
// ⚠️ updateUser が通った後は投げない（main は投げられると行を捨てるので、止めたことと次の 1 行が出なくなる・要件 2.7）。

/** stop の答えの表示 */
const STOP_LABELS = Object.freeze({
  changed: "止めた",
  unchanged: "もう止めてあった（書いていない）",
  missing: "もう無いので、止める必要が無い（書いていない）",
});
/** unstop の答えの表示 */
const UNSTOP_LABELS = Object.freeze({
  changed: "戻した（使える）",
  unchanged: "もう使える（書いていない）",
  missing: "無いので、戻すアカウントが無い（書いていない）",
});

/**
 * 止めた後に次に流す 1 行（要件 5.4）。今から 1 時間後の時刻と posts --uid の 1 行、戻すときの unstop --uid の 1 行。
 * アカウントが無いときは、unstop の 1 行は出さない（2026-12-20 利用者の決定）。
 * uid が引数として渡せる形（isUidArg）で、出してよい形（isPrintableId）のときだけ 1 行を出す。
 * そうでなければ、1 行の代わりに 6 章を案内する（貼っても parseArgs が断る形を出さないため）。
 * @param {string} uid
 * @param {"changed"|"unchanged"|"missing"} outcome setAccountDisabled の答え
 * @param {number} laterMs 今から 1 時間後の時刻（ミリ秒）
 * @returns {string[]}
 */
function afterStopLines(uid, outcome, laterMs) {
  const later = `${formatJst(laterMs)}（今から 1 時間後）`;
  if (!isUidArg(uid) || !isPrintableId(uid)) {
    return [`  ${later}に、ほかの投稿をもう一度見る（uid が引数の形に合わないので、1 行は出せない。手順書の 6 章（コンソールで行うとき）で見る）`];
  }
  const lines = [`  ${later}に、ほかの投稿をもう一度見る: ${COMMAND_PREFIX} posts --uid ${uid}`];
  if (outcome !== "missing") lines.push(`  アカウントを戻すとき: ${COMMAND_PREFIX} unstop --uid ${uid}`);
  return lines;
}

/**
 * stop: 投稿の文書の持ち主のアカウントを止める（投稿は変えない）。
 * 順番: 投稿と控えを読む → 投稿が無ければ断る → 持ち主を確かめる → 止める → 通報に書かれた投稿者との食い違いを確かめる。
 * 持ち主だけを見る（公開範囲の形では断らない。2026-12-20 利用者の決定）。
 * @param {Object} deps PostAdminDeps（db・auth・nowMs を使う。photos は使わない）
 * @param {{ postId: string }} parsed
 * @returns {Promise<{ lines: string[], exitCode: 0|1 }>}
 */
async function cmdStop(deps, { postId }) {
  const { db, auth, nowMs } = deps;
  const lines = [`投稿 ID: ${postId}`];
  // 1. 読む（失敗は投げる。まだ何も書いていない）
  const { post, record } = await readPostAndRecord(db, postId);
  // 2. 投稿が無ければ、何も止めずに断る。控えだけが残っていれば delete の 1 行を添える
  if (post === null) {
    lines.push(
      "投稿の文書が無いので、何も止めない（止める相手は、投稿の文書の持ち主だけから決める）",
      record !== null
        ? `  消す（控えと運営だけの場所が残っている）: ${COMMAND_PREFIX} delete ${postId}`
        : "  投稿 ID を確かめる"
    );
    return { lines, exitCode: 1 };
  }
  // 3. 持ち主を確かめる（持ち主の 2 項目だけ。控えの持ち主と違えば断る）
  const { ownerId, problems } = inspectOwner(post, record, { checkVisibility: false });
  if (problems.length > 0) {
    return { lines: [...lines, ...problems.map((problem) => `⚠️ ${problem}`), `止めない。${CONSOLE_CHAPTER_GUIDE}`], exitCode: 1 };
  }
  lines.push(`相手（uid）: ${ownerId}（投稿の文書の持ち主）`);
  // 4. 止める（読めない・書けないときは投げる。まだ何も済んでいない）
  const outcome = await setAccountDisabled(auth, ownerId, true);
  lines.push(`アカウント: ${STOP_LABELS[outcome]}`);

  // ここから後は投げない（止めたことを出すため）
  let exitCode = 0;
  // 5. 通報に書かれた投稿者との食い違い（要件 2.6。値は並べず、件数だけ。止める相手は変えない）
  try {
    const reportsSnap = await db.collection("reports").where("postId", "==", postId).get();
    const differ = reportsSnap.docs.filter((doc) => doc.data().reportedUserId !== ownerId).length;
    if (differ > 0) {
      lines.push(`⚠️ 通報に書かれた投稿者が、持ち主と違う通報: ${differ} 件（値は出さない。止めたのは投稿の文書の持ち主）`);
    }
  } catch (err) {
    lines.push(`⚠️ 通報に書かれた投稿者との食い違いを、確かめられなかった（${errorKind(err)}）`);
    exitCode = 1;
  }
  // 6. 次に流す 1 行
  lines.push("次に流す 1 行:", ...afterStopLines(ownerId, outcome, nowMs() + HOUR_MS));
  return { lines, exitCode };
}

/**
 * unstop: アカウントを戻す（投稿は変えない・要件 3.8）。相手の決め方は posts と同じ（resolveOwner）。
 * 止めていた → 戻して 0／もう使える → 書かずに 0／アカウントが無い → 書かずに 1（前提に合わない）。通報は読まない。
 * @param {Object} deps PostAdminDeps（db・auth を使う。photos は使わない）
 * @param {{ postId: string|null, uid: string|null }} parsed
 * @returns {Promise<{ lines: string[], exitCode: 0|1 }>}
 */
async function cmdUnstop(deps, { postId, uid }) {
  const { db, auth } = deps;
  const lines = postId === null ? [] : [`投稿 ID: ${postId}`];
  const target = await resolveOwner(db, { postId, uid });
  const refused = unresolvedLines(target, { command: "unstop", refusal: "戻さない" });
  if (refused !== null) return { lines: [...lines, ...refused], exitCode: 1 };
  lines.push(targetLine(target));
  const outcome = await setAccountDisabled(auth, target.ownerId, false);
  lines.push(`アカウント: ${UNSTOP_LABELS[outcome]}`);
  return { lines, exitCode: outcome === "missing" ? 1 : 0 };
}

// MARK: - 隠すトランザクション（作業 5.2・design.md「post-admin」の「hide の最初の手の細部」・要件 2.8, 3.1〜3.3, 3.5, 8.5）
//
// 控えを書くのと、投稿を非公開にするのを、1 つのトランザクションで行う（どちらも書けるか、どちらも書けないか・要件 3.2）。
// hide・takedown（作業 5.3・5.4）と、delete の手順 2 が使う。hide を COMMANDS につなぐのは 5.3
// （写真を移さない hide を出さないため）。
// ⚠️ 投稿と控えは、トランザクションの中で読む（外で読んだ値で書かない）。形の判定もトランザクションの中で行う。
//    Firestore のトランザクションは、読むのを全部終えてから書く決まり。
// ⚠️ 投稿の文書で書くのは visibility だけ（updatedAt・createdAt に触らない・要件 3.5）。
// ⚠️ 控えに入れるのは、置き場所・決まった語・指紋・時刻・数だけ（URL・鍵・キャプション・表示名・位置を入れない・要件 8.5）。
// ⚠️ トランザクションは競合すると中身の関数を最初から流し直すので、関数の中でトランザクションの外に書かない。

/**
 * 控えの写真の一覧の形（要素ごとに path が文字列・state が 3 つの語のどれか）。
 * 一覧に書き足すので、壊れた一覧の上には書かない（手順書のコンソールの章で確かめる）。
 * @param {unknown} photos 控えの photos
 * @returns {boolean}
 */
function isRecordPhotoList(photos) {
  return (
    Array.isArray(photos) &&
    photos.every(
      (entry) =>
        entry !== null &&
        typeof entry === "object" &&
        !Array.isArray(entry) &&
        typeof entry.path === "string" &&
        RECORD_PHOTO_STATES.includes(entry.state)
    )
  );
}

/**
 * 隠す最初の手: 控えを書くのと、投稿の公開範囲を private にするのを、1 つのトランザクションで行う。
 *   - 投稿が無い → 書かずに { outcome: "no_post", hasRecord }
 *   - 持ち主か公開範囲の形が合わない・投稿と控えの持ち主が違う・控えの写真の一覧の形が合わない・
 *     控えの restoredAt があるのに時刻として読めない（Core の readTime が null。F1）
 *     → 書かずに { outcome: "malformed", problems }（公開範囲の欄が無いのは問題にしない。serverTimestamp も呼ばない）
 *   - 控えが無い → 控えを作る（record: "created"）。visibility の欄が無い古い投稿は、元の公開範囲を absent にする
 *   - 控えがあり restoredAt が無い → 最初の 3 項目（originalVisibility・hiddenAt・fieldHashes）は書かない。
 *     控えに無い写真を planned で後ろに足し、skippedCount を今の数にする。変わるものが無ければ書かない（record: "kept"）
 *   - 控えがあり restoredAt が時刻として読める → 新しく隠すものとして書き直す。写真は前の一覧を残して足し、
 *     結果の 2 項目は引き継ぐ（record: "rewritten"）
 *   - 投稿は、公開範囲が private でなければ visibility だけを private にする（madePrivate）
 * トランザクションの失敗は投げる（呼ぶ側は、止める・移すへ進まない）。
 * @param {Object} deps PostAdminDeps（db・bucketName・serverTimestamp を使う。auth・photos は使わない）
 * @param {string} postId
 * @returns {Promise<{ outcome: "no_post", hasRecord: boolean }
 *   | { outcome: "malformed", problems: string[] }
 *   | { outcome: "hidden", record: "created"|"kept"|"rewritten", madePrivate: boolean, addedPhotos: number,
 *       ownerId: string, photos: Array<{ path: string, state: string }>, skipped: string[] }>}
 */
async function hideInTransaction(deps, postId) {
  const { db, bucketName, serverTimestamp } = deps;
  const postRef = db.collection("posts").doc(postId);
  const recordRef = db.collection("moderationRecords").doc(postId);
  return db.runTransaction(async (tx) => {
    // 1. 読む（投稿 → 控えの順。ここより後で読まない）
    const postSnap = await tx.get(postRef);
    const recordSnap = await tx.get(recordRef);
    const post = postSnap.exists ? postSnap.data() : null;
    const record = recordSnap.exists ? recordSnap.data() : null;

    // 2. 書かずに答える場合（要件 2.5 の「投稿が無い」と、形の問題）
    if (post === null) return { outcome: "no_post", hasRecord: record !== null };
    const { ownerId, problems } = inspectOwner(post, record);
    if (record !== null && !isRecordPhotoList(record.photos)) {
      problems.push("控えの写真の一覧（photos）の形が合わない");
    }
    // restoredAt があるのに時刻として読めない控えを「戻した後」と読んで書き直すと、元の公開範囲が今の private で
    // 上書きされるので、書かずに断る（F1）。この後に restoredAt を見る所へ来るのは、欄が無いか読める値だけ
    if (record !== null && record.restoredAt !== undefined && readTime(record.restoredAt) === null) {
      problems.push(RESTORED_AT_PROBLEM);
    }
    if (problems.length > 0) return { outcome: "malformed", problems };

    // 3. 今の文書から、写真の一覧と指紋を作る（書く前に全部作る）
    const { photos: current, skipped } = collectPhotos(post, { ownerId, postId, bucketName });
    const previous = record === null ? [] : record.photos;
    const known = new Set(previous.map((entry) => entry.path));
    const added = current.filter((photo) => !known.has(photo.path)).map((photo) => ({ path: photo.path, state: "planned" }));
    // 前の要素: 隠している間（restoredAt なし）は、形も state もそのまま残す（足すのは後ろだけ）。
    // 戻した後に隠し直す（restoredAt あり）ときは、置き場所だけを残して state を planned に戻す
    // （写真はもう元の場所にあるので、前の state のままだと見せる場所がずれる。2026-12-20 利用者の決定）
    const carried =
      record !== null && record.restoredAt !== undefined
        ? previous.map((entry) => ({ path: entry.path, state: "planned" }))
        : previous;
    const photos = [...carried, ...added];
    const skippedCount = skipped.length;
    const madePrivate = post.visibility !== "private";

    // 4. 控えを書く
    let recordOutcome;
    if (record === null || record.restoredAt !== undefined) {
      const fresh = {
        postId,
        ownerId,
        originalVisibility: post.visibility === undefined ? ORIGINAL_VISIBILITY_ABSENT : post.visibility,
        hiddenAt: serverTimestamp(),
        fieldHashes: recordFingerprints(post),
        photos,
        skippedCount,
      };
      if (record === null) {
        tx.create(recordRef, fresh);
        recordOutcome = "created";
      } else {
        // 結果の 2 項目は、あればそのまま引き継ぐ（restoredAt は書かないので無くなる）
        for (const key of ["reviewResult", "reviewedAt"]) {
          if (Object.hasOwn(record, key)) fresh[key] = record[key];
        }
        tx.set(recordRef, fresh);
        recordOutcome = "rewritten";
      }
    } else {
      if (added.length > 0 || record.skippedCount !== skippedCount) tx.update(recordRef, { photos, skippedCount });
      recordOutcome = "kept";
    }

    // 5. 投稿は visibility だけ（もう private なら書かない）
    if (madePrivate) tx.update(postRef, { visibility: "private" });

    return {
      outcome: "hidden",
      record: recordOutcome,
      madePrivate,
      addedPhotos: added.length,
      ownerId,
      photos: photos.map(({ path, state }) => ({ path, state })),
      skipped,
    };
  });
}

// MARK: - hide の仕上げ（作業 5.3・design.md「post-admin」の「hide の仕上げの細部」・要件 2.2, 2.7, 2.8, 4.1, 4.4〜4.6, 5.5, 11.4）
//
// 順番: 隠すトランザクション → 控えの写真を 1 枚ずつ移す → 済んだ写真の state を控えに書く → 元の場所と移した先を読み直す
//   → 投稿数を数え直す。takedown（作業 5.4）は、隠すトランザクションと写真の間に「止める」を挟んで、同じ部品を使う。
// ⚠️ 隠すトランザクションが済んだ後は投げない（main は投げられると行を捨てるので、隠したことと「まだ」が出なくなる・要件 2.7）。
//    写真・控えの state・読み直し・数え直しの失敗は、1 つずつ受けて「まだ」に入れ、残りを続ける。出すのは種類だけ。
// ⚠️ 控えの state を進めてよいのは planned → moved・missing と、missing → moved だけ。moved は書き換えない
//    （作業 5.3 の前に利用者が決めた。移したはずの写真が元にも先にも無いときは、控えはそのままで「まだ」）。
// ⚠️ 出す値は、形を確かめた置き場所・決まった語・数だけ。写真の URL・鍵・キャプションは出さない（要件 8.5）。
//    置き場所は、運営だけの場所の名前を作れた（＝持ち主の写真の形に合った）物だけを出す。

/** 隠すトランザクションの控えの答えの表示 */
const HIDE_RECORD_LABELS = Object.freeze({
  created: "作った",
  kept: "もうあった（最初の控えは書き換えていない）",
  rewritten: "戻した後だったので、新しく隠すものとして書き直した",
});

/** 写真 1 枚の「まだ」の理由の表示（holdPhoto の pending の理由。どれも元は消していないか、消す答えの後に元が残っている） */
const HOLD_PENDING_LABELS = Object.freeze({
  changed: "まだ移せていない（読んだ後に写真が置き直されたか、答えが知らない語だった。元は消していない）",
  mismatch: "まだ移せていない（写した先が期待と違った。元は消していない）",
  remains: "まだ移せていない（元を消した後も、元の場所に写真がある）",
});

/** 投稿数の数え直しの答えの表示（recountPosts の答え） */
const POSTS_COUNT_LABELS = Object.freeze({
  updated: "数え直した",
  no_record: "記録が無いので数えない（作らない）",
});

/**
 * 控えの写真 1 枚の state を、写真の手の答えで進める（作業 5.3 の前に利用者が決めた）。
 * 進めてよいのは planned → moved・missing と、missing → moved だけ。変えないときは null。
 * @param {unknown} current 控えのその写真の state
 * @param {string} outcome holdPhoto の答えの outcome
 * @returns {"moved"|"missing"|null}
 */
function nextPhotoState(current, outcome) {
  if (outcome === "moved") return current === "planned" || current === "missing" ? "moved" : null;
  if (outcome === "missing") return current === "planned" ? "missing" : null;
  return null;
}

/**
 * 控えの写真を、並んだ順に 1 枚ずつ運営だけの場所へ移す（holdPhoto）。1 枚が失敗しても、残りを続ける（要件 2.7）。
 * 運営だけの場所の名前を作れない要素（控えの置き場所の形が、持ち主の写真の形に合わない）は、holdPhoto を呼ばずに
 * malformed とする（heldPath は null。置き場所は出さない）。失敗は種類（errorKind）だけを残す。
 * @param {Object} photos PostPhotoGateway
 * @param {{ ownerId: string, postId: string, entries: Array<{ path: string, state: string }> }} options
 * @returns {Promise<Array<{ index: number, path: string, heldPath: string|null, state: string, outcome: string,
 *   reason?: string, kind?: string }>>}
 */
async function holdRecordPhotos(photos, { ownerId, postId, entries }) {
  const results = [];
  for (const [index, { path, state }] of entries.entries()) {
    let heldPath = null;
    try {
      heldPath = heldPathOf(path, { ownerId, postId });
      if (heldPath === null) {
        results.push({ index, path, heldPath, state, outcome: "malformed" });
        continue;
      }
      results.push({ index, path, heldPath, state, ...(await holdPhoto(photos, { path, heldPath })) });
    } catch (err) {
      results.push({ index, path, heldPath, state, outcome: "error", kind: errorKind(err) });
    }
  }
  return results;
}

/**
 * 済んだ写真（moved・missing）の state を、控えを読み直すトランザクションの中で書く（済んだ分だけ・作業 5.3 の前に利用者が決めた）。
 * 外で読んだ一覧で上書きしない（読んでから書くまでに、ほかの手が変えた要素を消さないため）。書くのは photos だけ。
 *   - 控えが無い・restoredAt がある・持ち主が違う・一覧の形が合わない → 書かずに "changed"（隠した後に控えが変わった）
 *   - 進める要素が無い → 書かずに "unchanged"
 *   - 書いた → "written"（count は進めた要素の数）
 * 済んだ写真が 1 枚も無ければ、トランザクションを始めずに "unchanged"。トランザクションの失敗は投げる（呼ぶ側が受ける）。
 * @param {Object} db
 * @param {{ postId: string, ownerId: string, results: Array<{ path: string, outcome: string }> }} options
 * @returns {Promise<{ outcome: "written"|"unchanged"|"changed", count: number }>}
 */
async function writePhotoStates(db, { postId, ownerId, results }) {
  const outcomes = new Map();
  for (const { path, outcome } of results) {
    if (outcome === "moved" || outcome === "missing") outcomes.set(path, outcome);
  }
  if (outcomes.size === 0) return { outcome: "unchanged", count: 0 };
  const recordRef = db.collection("moderationRecords").doc(postId);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(recordRef);
    const record = snap.exists ? snap.data() : null;
    if (
      record === null ||
      record.restoredAt !== undefined ||
      record.ownerId !== ownerId ||
      !isRecordPhotoList(record.photos)
    ) {
      return { outcome: "changed", count: 0 };
    }
    let count = 0;
    const photos = record.photos.map((entry) => {
      const next = outcomes.has(entry.path) ? nextPhotoState(entry.state, outcomes.get(entry.path)) : null;
      if (next === null) return entry;
      count += 1;
      return { ...entry, state: next };
    });
    if (count === 0) return { outcome: "unchanged", count };
    tx.update(recordRef, { photos });
    return { outcome: "written", count };
  });
}

/**
 * 写真 1 枚の行の頭（置き場所）。運営だけの場所の名前を作れなかった要素は、置き場所を出さずに何枚目かだけを出す。
 * @param {{ index: number, path: string, heldPath: string|null }} result
 * @returns {string}
 */
function photoLabel({ index, path, heldPath }) {
  return heldPath === null ? `控えの写真の ${index + 1} 枚目` : shownPath(path);
}

/**
 * 写真の手の答えのうち、「済んだ」に数えないものの行（済んだものは null）。
 * @param {{ outcome: string, state: string, reason?: string, kind?: string }} result
 * @returns {string|null}
 */
function photoPendingText(result) {
  switch (result.outcome) {
    case "moved":
      return null;
    case "missing":
      // もともと無かった（planned・missing）は済み。控えが moved なら書き換えずに「まだ」（利用者の決定）
      return result.state === "moved"
        ? "控えでは移したのに、元の場所にも運営だけの場所にも無い（控えは書き換えていない。コンソールで確かめる）"
        : null;
    case "conflict":
      return "元の場所と運営だけの場所の両方にあって、中身が違う（触っていない。コンソールで見る）";
    case "pending":
      return HOLD_PENDING_LABELS[result.reason] ?? "まだ移せていない";
    case "malformed":
      return "置き場所の形が合わない（動かしていない。コンソールで見る）";
    default:
      return `移す途中で失敗した（${result.kind ?? "不明なエラー"}）`;
  }
}

/**
 * 元の場所と運営だけの場所を読み直す（要件 4.6）。出す枚数はこの読み直しから作る（写真の手の答えからは作らない）。
 * 運営だけの場所の名前を作れなかった要素は読まない。読めなかった写真は 0 と数えず、unreadable に数える。
 * 写真の手で済んだ写真（moved、もともと無かった missing）は、読み直しの答えが合わなければ「まだ」の行に入れる。
 * 読めなかった写真と、読み直しが合わなかった写真の番号は unsettled に入れる（「済んだこと」の枚数から外すため）。
 * @param {Object} photos PostPhotoGateway
 * @param {Array<Object>} results holdRecordPhotos の答え
 * @returns {Promise<{ held: number, remaining: number, neither: number, unreadable: number,
 *   lines: string[], unsettled: Set<number> }>} lines は「まだ」に入れる行
 */
async function recheckPhotos(photos, results) {
  const summary = { held: 0, remaining: 0, neither: 0, unreadable: 0, lines: [], unsettled: new Set() };
  for (const result of results) {
    if (result.heldPath === null) continue;
    let original;
    let held;
    try {
      original = await photos.stat(result.path);
      held = await photos.stat(result.heldPath);
    } catch (err) {
      summary.unreadable += 1;
      summary.unsettled.add(result.index);
      summary.lines.push(`${photoLabel(result)}: 読み直せなかった（${errorKind(err)}）`);
      continue;
    }
    if (held !== null) summary.held += 1;
    if (original !== null) summary.remaining += 1;
    if (original === null && held === null) summary.neither += 1;
    // 済んだ写真だけ、読み直しの答えと突き合わせる（ほかは、写真の手の答えで「まだ」に入っている）
    if (photoPendingText(result) !== null) continue;
    const expectHeld = result.outcome === "moved";
    if (original !== null || (held !== null) !== expectHeld) {
      summary.unsettled.add(result.index);
      summary.lines.push(
        `${photoLabel(result)}: 読み直したら、移した直後と違った（元の場所: ${original !== null ? "ある" : "無い"}・` +
          `運営だけの場所: ${held !== null ? "ある" : "無い"}）`
      );
    }
  }
  return summary;
}

/**
 * 隠すトランザクションを断ったときの行（隠したときは null）。stop と同じ形の文。
 * stops は takedown のとき（止めないことも書く）。既定（hide）の文は変えない。
 * @param {string} postId
 * @param {Object} hidden hideInTransaction の答え
 * @param {{ stops?: boolean }} [options]
 * @returns {string[]|null}
 */
function hideRefusalLines(postId, hidden, { stops = false } = {}) {
  if (hidden.outcome === "no_post") {
    return [
      stops
        ? "投稿の文書が無いので、何も隠さず、何も止めない（隠すのも止めるのも、投稿の文書の持ち主だけから決める）"
        : "投稿の文書が無いので、何も隠さない（隠すのは、投稿の文書がある投稿だけ）",
      hidden.hasRecord
        ? `  消す（控えと運営だけの場所が残っている）: ${COMMAND_PREFIX} delete ${postId}`
        : "  投稿 ID を確かめる",
    ];
  }
  if (hidden.outcome === "malformed") {
    return [
      ...hidden.problems.map((problem) => `⚠️ ${problem}`),
      `${stops ? "隠さない・止めない" : "隠さない"}。${CONSOLE_CHAPTER_GUIDE}`,
    ];
  }
  return null;
}

/**
 * 隠すトランザクションの「済んだこと」の行。
 * @param {Object} hidden hideInTransaction の答え（outcome が hidden）
 * @returns {string[]}
 */
function hiddenDoneLines(hidden) {
  const added = hidden.record === "kept" && hidden.addedPhotos > 0 ? `・控えに無い写真を ${hidden.addedPhotos} 枚足した` : "";
  return [
    `公開範囲: ${hidden.madePrivate ? "private にした" : "もう private だった（書いていない）"}`,
    `控え: ${HIDE_RECORD_LABELS[hidden.record]}${added}`,
  ];
}

/**
 * 隠した後の残りの手（写真を移す → state を書く → 読み直す → 数え直す）。hide と takedown（作業 5.4）が使う。
 * どの手の失敗も投げずに「まだ」に入れて、残りを続ける。
 * retryable は、同じ 1 行を流し直せば進みうる「まだ」があるか。中身が違う・置き場所の形が合わない・形が合わない写真・
 * moved なのに元にも先にも無い、は流し直しても進まない（コンソールで見る）ので数えない。
 * 「済んだこと」の写真の枚数は、読み直しの後に作る（読み直しが合わない・読めなかった写真は、済みに数えない）。
 * @param {Object} deps PostAdminDeps（db・photos を使う）
 * @param {{ postId: string, hidden: Object }} options hidden は hideInTransaction の答え（outcome が hidden）
 * @returns {Promise<{ done: string[], pending: string[], retryable: boolean, recheckLine: string }>}
 */
async function finishHiding(deps, { postId, hidden }) {
  const { db, photos } = deps;
  const { ownerId } = hidden;
  const pending = [];
  let retryable = false;

  // 1. 写真を 1 枚ずつ移す（1 枚が失敗しても、残りを続ける）
  const results = await holdRecordPhotos(photos, { ownerId, postId, entries: hidden.photos });
  for (const result of results) {
    const text = photoPendingText(result);
    if (text === null) continue;
    pending.push(`${photoLabel(result)}: ${text}`);
    // 世代が変わった・期待と違った・消した後も残る・失敗は、流し直せば進みうる
    if (result.outcome === "pending" || result.outcome === "error") retryable = true;
  }
  if (hidden.skipped.length > 0) {
    pending.push(
      `形が合わない写真: ${hidden.skipped.length} 件（位置: ${hidden.skipped.join("・")}。道具では動かさない・消さない。コンソールで見る）`
    );
  }

  // 2. 済んだ写真の state を控えに書く（済んだ分だけ）
  let stateLine = null;
  try {
    const written = await writePhotoStates(db, { postId, ownerId, results });
    if (written.outcome === "written") stateLine = `控えの写真ごとの状態: ${written.count} 枚分を書いた`;
    else if (written.outcome === "unchanged") stateLine = "控えの写真ごとの状態: 書くものは無かった";
    else {
      pending.push(`控えの写真ごとの状態: 書かなかった（隠した後に控えが変わっていた。${COMMAND_PREFIX} show ${postId} で確かめる）`);
      retryable = true;
    }
  } catch (err) {
    pending.push(`控えの写真ごとの状態: 書けなかった（${errorKind(err)}）`);
    retryable = true;
  }

  // 3. 元の場所と移した先を読み直す（出す枚数は、この読み直しから作る）
  const recheck = await recheckPhotos(photos, results);
  pending.push(...recheck.lines);
  if (recheck.lines.length > 0) retryable = true;
  const unreadable = recheck.unreadable > 0 ? `・読み直せなかった ${recheck.unreadable} 枚` : "";
  const recheckLine =
    `読み直した結果（元の場所と運営だけの場所を、もう一度読んだ）: 運営だけの場所にある ${recheck.held} 枚・` +
    `元の場所に残っている ${recheck.remaining} 枚・どちらにも無い ${recheck.neither} 枚${unreadable}`;
  // 「済んだこと」の写真の枚数（写真の手で済み、読み直しでも合った写真だけ）
  let movedCount = 0;
  let absentCount = 0;
  for (const result of results) {
    if (photoPendingText(result) !== null || recheck.unsettled.has(result.index)) continue;
    if (result.outcome === "moved") movedCount += 1;
    else absentCount += 1;
  }
  const photoLine =
    results.length === 0
      ? "写真: 控えに写真が無い（移すものは無い）"
      : `写真: 控えの ${results.length} 枚のうち、移した（もう移してあった分を含む） ${movedCount} 枚・もともと無かった ${absentCount} 枚`;

  // 4. 投稿数を数え直す（公開範囲を変えたので、公開だけの数が変わる）
  let countLine = null;
  try {
    const counted = await recountPosts(db, ownerId);
    countLine = `投稿数: users は${POSTS_COUNT_LABELS[counted.users]}・publicProfiles は${POSTS_COUNT_LABELS[counted.publicProfiles]}`;
  } catch (err) {
    pending.push(`投稿数: 数え直せなかった（${errorKind(err)}）`);
    retryable = true;
  }
  const done = [photoLine, stateLine, countLine].filter((line) => line !== null);
  return { done, pending, retryable, recheckLine };
}

/**
 * hide: 投稿を隠す（控えを書いて非公開にし、写真を運営だけの場所へ移し、投稿数を数え直す。アカウントは変えない）。
 * 隠すトランザクションの失敗は投げる（main が種類だけを出して 1。止める・移すへ進まない）。その後は投げない。
 * 済んだことと、まだのことを分けて出す（要件 2.7）。「まだ」が 1 つでもあれば 1。
 * @param {Object} deps PostAdminDeps（db・photos・bucketName・serverTimestamp を使う。auth・nowMs は使わない）
 * @param {{ postId: string }} parsed
 * @returns {Promise<{ lines: string[], exitCode: 0|1 }>}
 */
async function cmdHide(deps, { postId }) {
  const lines = [`投稿 ID: ${postId}`];
  // 1. 控えを書くのと、非公開にするのを 1 つのトランザクションで（失敗は投げる。まだ何も済んでいない）
  const hidden = await hideInTransaction(deps, postId);
  const refused = hideRefusalLines(postId, hidden);
  if (refused !== null) return { lines: [...lines, ...refused], exitCode: 1 };
  lines.push(`持ち主（uid）: ${hidden.ownerId}（投稿の文書の持ち主）`);

  // 2〜5. ここから後は投げない（隠したことを出すため）
  const rest = await finishHiding(deps, { postId, hidden });
  const done = [...hiddenDoneLines(hidden), ...rest.done];
  lines.push("済んだこと:", ...done.map((line) => `  - ${line}`));
  lines.push(rest.pending.length === 0 ? "まだのこと: 無い" : "まだのこと:", ...rest.pending.map((line) => `  - ${line}`));
  lines.push(rest.recheckLine);
  lines.push("次に流す 1 行:");
  // 流し直せば進みうる「まだ」があるときだけ、続きからの 1 行を出す。コンソールで見るものだけなら、そう出す
  if (rest.retryable) lines.push(`  続きから（同じ 1 行をもう一度）: ${COMMAND_PREFIX} hide ${postId}`);
  else if (rest.pending.length > 0) lines.push("  上の「まだ」はコンソールで見る（同じ 1 行を流し直しても進まない）");
  lines.push(`  ほかの投稿を見る: ${COMMAND_PREFIX} posts ${postId}`, `  今の状態を見る: ${COMMAND_PREFIX} show ${postId}`);
  return { lines, exitCode: rest.pending.length === 0 ? 0 : 1 };
}

// MARK: - takedown（作業 5.4・design.md「post-admin」の「takedown の細部」・要件 2.1, 2.3〜2.8, 5.4, 11.8）
//
// 順番: 隠すトランザクション → 止める → 写真を移す・state を書く・読み直す・数え直す（finishHiding）
//   → 通報に書かれた投稿者との食い違いを確かめる（最後・2026-12-20 利用者の決定）。
// ⚠️ 隠すのに失敗した・断ったときは、止めない・移さない（要件 2.3）。隠すトランザクションの失敗は投げる（main が種類だけを出して 1）。
// ⚠️ 隠した後は 1 つも投げない（cmdStop と違う所）。止める・通報を読むの失敗も受けて「まだ」に入れ、残りを続ける（要件 2.7）。
// ⚠️ 止める相手は、隠すトランザクションの中で読んだ投稿の文書の持ち主（hidden.ownerId）だけ。
//    通報に書かれた投稿者は、相手に使わない（件数を知らせるだけ・要件 2.4, 2.6）。

/**
 * takedown: 投稿を隠して、持ち主のアカウントを止める（隠す → 止める → 写真を移す → 投稿数を数え直す）。
 *   - 隠すのを断った（投稿が無い・形が合わない）→ 止めない・移さない。文は hide と同じ形に「止めない」を足す
 *   - アカウントがもう無い → 止める必要が無いと出して、残りを続ける（ほかに「まだ」が無ければ 0）
 *   - 止めるのに失敗した → 「まだ」に入れて写真へ進む。1 時間後の行は出さない（止めていないため。2026-12-20 利用者の決定）
 *   - 通報に書かれた投稿者との食い違いは、最後に件数だけを出す（値は出さない）。読めなければ「まだ」
 * 1 時間後の時刻は、止める手の直後の時刻から数える（要件 5.4。写真を移す時間を足さない）。
 * @param {Object} deps PostAdminDeps（db・auth・photos・bucketName・nowMs・serverTimestamp を使う）
 * @param {{ postId: string }} parsed
 * @returns {Promise<{ lines: string[], exitCode: 0|1 }>}
 */
async function cmdTakedown(deps, { postId }) {
  const { db, auth, nowMs } = deps;
  const lines = [`投稿 ID: ${postId}`];
  // 1. 控えを書くのと、非公開にするのを 1 つのトランザクションで（失敗は投げる。まだ何も済んでいない）
  const hidden = await hideInTransaction(deps, postId);
  const refused = hideRefusalLines(postId, hidden, { stops: true });
  if (refused !== null) return { lines: [...lines, ...refused], exitCode: 1 };
  const { ownerId } = hidden;
  lines.push(`持ち主（uid）: ${ownerId}（投稿の文書の持ち主）`);

  // ここから後は投げない（隠したことを出すため）
  const done = [...hiddenDoneLines(hidden)];
  const pending = [];
  let retryable = false;

  // 2. 止める（読めない・書けないときは「まだ」に入れて、写真へ進む）
  let stopOutcome = null;
  try {
    stopOutcome = await setAccountDisabled(auth, ownerId, true);
  } catch (err) {
    pending.push(`アカウント: 止められなかった（${errorKind(err)}）`);
    retryable = true;
  }
  // 1 時間後は、止める手の直後から数える（止められなかったときは数えない）
  const laterMs = stopOutcome === null ? null : nowMs() + HOUR_MS;
  if (stopOutcome !== null) done.push(`アカウント: ${STOP_LABELS[stopOutcome]}`);

  // 3〜5. 写真を移す → state を書く → 読み直す → 数え直す（hide と同じ部品）
  const rest = await finishHiding(deps, { postId, hidden });
  done.push(...rest.done);
  pending.push(...rest.pending);
  if (rest.retryable) retryable = true;

  // 6. 通報に書かれた投稿者との食い違い（値は並べず、件数だけ。止める相手は変えない・要件 2.6）
  let mismatchLine = null;
  try {
    const reportsSnap = await db.collection("reports").where("postId", "==", postId).get();
    const differ = reportsSnap.docs.filter((doc) => doc.data().reportedUserId !== ownerId).length;
    if (differ > 0) {
      // 止める手の答え（止められなかった・アカウントが無い）によらない文にする（止めた体の行を出さないため）
      mismatchLine = `⚠️ 通報に書かれた投稿者が、持ち主と違う通報: ${differ} 件（値は出さない。相手にしたのは投稿の文書の持ち主だけ）`;
    }
  } catch (err) {
    pending.push(`通報に書かれた投稿者との食い違いを、確かめられなかった（${errorKind(err)}）`);
    retryable = true;
  }

  // 7. 出す（済んだこと・まだのこと・読み直し・食い違い・次に流す 1 行）
  lines.push("済んだこと:", ...done.map((line) => `  - ${line}`));
  lines.push(pending.length === 0 ? "まだのこと: 無い" : "まだのこと:", ...pending.map((line) => `  - ${line}`));
  lines.push(rest.recheckLine);
  if (mismatchLine !== null) lines.push(mismatchLine);
  lines.push("次に流す 1 行:");
  if (retryable) lines.push(`  続きから（同じ 1 行をもう一度）: ${COMMAND_PREFIX} takedown ${postId}`);
  else if (pending.length > 0) lines.push("  上の「まだ」はコンソールで見る（同じ 1 行を流し直しても進まない）");
  // 止めた・もう止めてあった・無い、のときだけ 1 時間後の行（止められなかったときは、hide と同じ posts の 1 行）
  if (stopOutcome !== null) lines.push(...afterStopLines(ownerId, stopOutcome, laterMs));
  else lines.push(`  ほかの投稿を見る: ${COMMAND_PREFIX} posts ${postId}`);
  lines.push(`  今の状態を見る: ${COMMAND_PREFIX} show ${postId}`);
  return { lines, exitCode: pending.length === 0 ? 0 : 1 };
}

// MARK: - restore の断る側（作業 6.1・design.md「restore」の流れ・要件 3.6, 3.7, 7.5, 11.8）
//
// 戻してよいかを、読むだけで確かめる（書く口・写真の口・Auth に触れない）。restore を COMMANDS につなぐのは 6.2
// （断るだけで戻せない restore を出さないため。2026-12-25 利用者の決定・5.2 → 5.3 と同じ形）。
// 順番は design.md の流れの図のとおり: 控えなし → 保全中 → 形 → restoredAt → 投稿なし・private でない・中身が違う → 進む。
// ⚠️ 保全中の決め方は show と同じ（latestResult の result が hold。壊れた値・食い違いも断る側）。
//    通報は作成時刻・更新時刻つきで渡す（中身だけだと、通報の結果が 1 件も数えられず、保全中を素通しする）。
// ⚠️ 答えと出す行に入れるのは、閉じた語・知っている項目の名前・数だけ（値・知らない項目の名前を入れない・要件 8.5）。

/**
 * 控えの指紋（fieldHashes）の形か。配列でないオブジェクトで、値がどれも文字列（recordFingerprints の答えの形）。
 * @param {unknown} value
 * @returns {boolean}
 */
function isFieldHashes(value) {
  return (
    value !== null &&
    typeof value === "object" &&
    !Array.isArray(value) &&
    Object.values(value).every((hash) => typeof hash === "string")
  );
}

/**
 * 控えの元の公開範囲（originalVisibility）の形か。公開範囲の 3 つの語か、欄が無かった印の absent（作業 6.2）。
 * restore はこの値を投稿に書き戻すので、ほかの値なら写真を元の場所へ出す前に断る（2026-12-25 利用者の決定）。
 * @param {unknown} value
 * @returns {boolean}
 */
function isOriginalVisibility(value) {
  return isVisibility(value) || value === ORIGINAL_VISIBILITY_ABSENT;
}

/**
 * 投稿の今の中身が、控えのときと同じか（restore の S4。6.2 の S7 も、トランザクションの中でもう一度これで比べる）。
 * 「同じ」は、公開範囲が private で、今の中身の recordFingerprints が控えの fieldHashes と全部同じこと
 * （いいね・コメントの数は指紋に入らないので比べない）。公開範囲は指紋に入らないので、別に見る。
 * @param {Object} post 投稿の中身
 * @param {Record<string, string>} fieldHashes 控えの指紋（形は呼ぶ側が isFieldHashes で確かめる）
 * @returns {{ same: boolean, names: string[], othersDiffer: boolean }}
 *   names は違う項目のうち知っている名前（文字の順）。othersDiffer は、知らない項目（まとめた 1 つ）に違いがあるか
 */
function compareWithRecord(post, fieldHashes) {
  const { names, otherCount } = diffFields(fieldHashes, recordFingerprints(post));
  const all = post.visibility === "private" ? names : [...names, "visibility"].sort();
  return { same: all.length === 0 && otherCount === 0, names: all, othersDiffer: otherCount > 0 };
}

/**
 * restore の前に、戻してよいかを確かめる（読むだけ・作業 6.1）。読み込みの失敗は投げる（0 件・「無い」と読み替えない）。
 *   - 控えが無い → no_record（通報は読まない）
 *   - 今の結果が保全中（控えだけに付いた場合・壊れた値・食い違いを含む）→ held
 *   - 持ち主の形・投稿と控えの持ち主が違う・控えの写真の一覧や指紋や元の公開範囲の形が合わない → malformed
 *     （元の公開範囲の形は作業 6.2 で足した。写真を元の場所へ出す前に断るため）
 *   - restoredAt があるのに時刻として読めない（Core の readTime が null）→ malformed（F1。「戻した後」と読んで
 *     後始末へ進み、運営だけの場所の写真と控えを消さないため）
 *   - restoredAt があって時刻として読める → cleanup（中身は比べずに後始末へ・6.2）
 *   - 投稿が無い → post_missing。公開範囲が private でない・指紋が違う → changed（上書きしない）
 *   - どれでもない → proceed（6.2 が写真を戻す）
 * cleanup・proceed には、控えの写真の一覧（置き場所と state だけ）を添える（restore が戻す・消すのに使う）。
 * @param {Object} deps PostAdminDeps（db だけを使う）
 * @param {string} postId
 * @returns {Promise<{ outcome: "no_record" }
 *   | { outcome: "held", broken: boolean }
 *   | { outcome: "malformed", problems: string[] }
 *   | { outcome: "cleanup", ownerId: string, photos: Array<{ path: string, state: string }> }
 *   | { outcome: "post_missing", ownerId: string }
 *   | { outcome: "changed", names: string[], othersDiffer: boolean }
 *   | { outcome: "proceed", ownerId: string, photos: Array<{ path: string, state: string }> }>}
 */
async function checkRestorable(deps, postId) {
  return (await inspectRestorable(deps, postId)).gate;
}

/**
 * checkRestorable の中身。判定の答え（gate）に、読んだ投稿・控えと持ち主を添えて返す（作業 6.3 の --accept が、
 * 判定と同じ回に読んだ物で合言葉を作るため。読み直さない）。読む口と順は checkRestorable と同じ。
 * ⚠️ 投稿と控えは、判定の答えに入れない（答えは出力の材料にもなるので、閉じた語・知っている名前・数だけにする・要件 8.5）。
 * @param {Object} deps PostAdminDeps（db だけを使う）
 * @param {string} postId
 * @returns {Promise<{ gate: Object, post: Object|null, record: Object|null, ownerId: string|null }>}
 *   ownerId は、形を確かめた持ち主（形の問題より前で決まった答えのときは null）
 */
async function inspectRestorable(deps, postId) {
  const { db } = deps;
  // 1. 投稿と控えを読む
  const { post, record } = await readPostAndRecord(db, postId);
  const answer = (gate, ownerId = null) => ({ gate, post, record, ownerId });
  // 2. 控えが無ければ、戻すものが無い（通報は読まない）
  if (record === null) return answer({ outcome: "no_record" });
  // 3. 今の結果（show と同じ決め方）。保全中なら、restoredAt があっても先へ進まない
  const reportsSnap = await db.collection("reports").where("postId", "==", postId).get();
  const reports = reportsSnap.docs.map((doc) => ({ data: doc.data(), createTime: doc.createTime, updateTime: doc.updateTime }));
  const latest = latestResult({ reports, record });
  if (latest.result === "hold") return answer({ outcome: "held", broken: latest.broken });
  // 4. 形（持ち主・控えの写真の一覧・控えの指紋）
  const { ownerId, problems } = inspectOwner(post, record);
  if (!isRecordPhotoList(record.photos)) problems.push("控えの写真の一覧（photos）の形が合わない");
  if (!isFieldHashes(record.fieldHashes)) problems.push("控えの指紋（fieldHashes）の形が合わない");
  if (!isOriginalVisibility(record.originalVisibility)) problems.push("控えの元の公開範囲（originalVisibility）の形が合わない");
  // restoredAt があるのに時刻として読めない控えを「戻した後」と読んで後始末へ進むと、運営だけの場所の写真と控えを消すので断る（F1）
  if (record.restoredAt !== undefined && readTime(record.restoredAt) === null) problems.push(RESTORED_AT_PROBLEM);
  if (problems.length > 0) return answer({ outcome: "malformed", problems });
  // 控えの写真の一覧（置き場所と state だけを写す。restore が戻す・消すのに使う）
  const photos = record.photos.map(({ path, state }) => ({ path, state }));
  // 5. 戻した後（公開範囲はもう戻してある）は、中身を比べずに後始末へ
  if (record.restoredAt !== undefined) return answer({ outcome: "cleanup", ownerId, photos }, ownerId);
  // 6. 投稿が無い・控えのときと違う（上書きしない・要件 3.6）
  if (post === null) return answer({ outcome: "post_missing", ownerId }, ownerId);
  const compared = compareWithRecord(post, record.fieldHashes);
  if (!compared.same) {
    return answer({ outcome: "changed", names: compared.names, othersDiffer: compared.othersDiffer }, ownerId);
  }
  return answer({ outcome: "proceed", ownerId, photos }, ownerId);
}

/**
 * checkRestorable の答えのうち、先へ進まないものの行と終了コード（進むとき＝cleanup・proceed は null）。
 * @param {string} postId
 * @param {Object} gate checkRestorable の答え
 * @returns {{ lines: string[], exitCode: 0|1 }|null}
 */
function restoreRefusalLines(postId, gate) {
  const cmd = (rest) => `${COMMAND_PREFIX} ${rest}`;
  switch (gate.outcome) {
    case "no_record":
      return {
        lines: ["控えが無いので、戻すものは無い（隠していない投稿か、もう戻し終えた投稿）", `  今の状態を見る: ${cmd(`show ${postId}`)}`],
        exitCode: 0,
      };
    case "held":
      return {
        lines: [
          gate.broken
            ? "今の結果を保全中として扱う（結果が食い違う・形が合わない記録がある）ので、戻さない"
            : "今の結果が保全中なので、戻さない",
          "  保全中は、戻す・消すを流さない（手順書の 3 章）",
        ],
        exitCode: 1,
      };
    case "malformed":
      return { lines: [...gate.problems.map((problem) => `⚠️ ${problem}`), `戻さない。${CONSOLE_CHAPTER_GUIDE}`], exitCode: 1 };
    case "post_missing":
      return {
        lines: [
          "投稿の文書が無い（隠した後に消された）ので、戻さない（上書きしない）",
          `  消す（控えと運営だけの場所が残っている）: ${cmd(`delete ${postId}`)}`,
        ],
        exitCode: 1,
      };
    case "changed": {
      const parts = [...gate.names];
      // 知らない項目は、名前に値が入っていることがあるので、名前も数も出さない（まとめた 1 つの指紋なので、数は分からない）
      if (gate.othersDiffer) parts.push("知らない項目（名前は出さない）");
      const lines = ["投稿の中身が、隠したときと違うので、戻さない（上書きしない）", `  違う項目: ${parts.join("・")}`];
      // 公開範囲が private でなければ、まず隠し直す（show の表と同じ）
      if (gate.names.includes("visibility")) lines.push(`  隠し直す: ${cmd(`hide ${postId}`)}`);
      lines.push(`  今の状態を見る: ${cmd(`show ${postId}`)}`);
      return { lines, exitCode: 1 };
    }
    default:
      return null;
  }
}

// MARK: - restore（作業 6.2・design.md「restore」の流れと「戻す側の細部」・要件 2.8, 3.4, 3.5, 3.8, 4.7, 11.4）
//
// 順番: 判定（checkRestorable）→ 控えの写真を 1 枚ずつ元の場所へ戻す（restorePhoto）→ 全部そろったら、公開範囲と
//   restoredAt を 1 つのトランザクションで書く → 後始末（先を消す → 運営だけの場所の一覧 → 数え直す → 控えを消す → 読み直す）。
//   判定が cleanup（restoredAt あり）なら、後始末だけ。
// ⚠️ 写真が元の場所にそろうまで、公開範囲を変えない（要件 3.4）。書く前に、トランザクションの中で投稿と控えを読み直して
//    もう一度比べる（外で比べた答えで書かない）。
// ⚠️ 判定の読み込みの失敗だけは投げる（まだ何もしていない）。写真を戻し始めた後は投げない
//    （main は投げられると行を捨てるので、戻した写真と「まだ」が出なくなる・要件 2.7 と同じ向き）。
// ⚠️ 控えを消すのは、先が全部消えて・運営だけの場所の一覧が 0 件で・数え直しが済んだときだけ
//    （控えが残っていれば、同じ 1 行で続きから動ける。消すと、次の回は「戻すものは無い」で終わってしまう）。
// ⚠️ アカウントには触れない（restore と unstop は別・要件 3.8）。
// ⚠️ 出す値は、形を確かめた置き場所・決まった語・数だけ（要件 8.5）。

/** 写真 1 枚を戻すときの「まだ」の理由の表示（restorePhoto の pending の理由） */
const RESTORE_PENDING_LABELS = Object.freeze({
  changed: "まだ戻せていない（読んだ後に写真が置き直されたか、答えが知らない語だった）",
  mismatch: "まだ戻せていない（元の場所の写真が、運営だけの場所から戻したときの期待と違った）",
});

/**
 * 控えの写真を、並んだ順に 1 枚ずつ元の場所へ戻す（restorePhoto）。1 枚が失敗しても、残りを続ける。
 * 運営だけの場所の名前を作れない要素は、restorePhoto を呼ばずに malformed とする（heldPath は null。置き場所は出さない）。
 * 失敗は種類（errorKind）だけを残す。holdRecordPhotos（hide）と同じ形の答え。
 * @param {Object} photos PostPhotoGateway
 * @param {{ ownerId: string, postId: string, entries: Array<{ path: string, state: string }> }} options
 * @returns {Promise<Array<{ index: number, path: string, heldPath: string|null, state: string, outcome: string,
 *   reason?: string, kind?: string }>>}
 */
async function restoreRecordPhotos(photos, { ownerId, postId, entries }) {
  const results = [];
  for (const [index, { path, state }] of entries.entries()) {
    let heldPath = null;
    try {
      heldPath = heldPathOf(path, { ownerId, postId });
      if (heldPath === null) {
        results.push({ index, path, heldPath, state, outcome: "malformed" });
        continue;
      }
      results.push({ index, path, heldPath, state, ...(await restorePhoto(photos, { path, heldPath, recordedState: state })) });
    } catch (err) {
      results.push({ index, path, heldPath, state, outcome: "error", kind: errorKind(err) });
    }
  }
  return results;
}

/**
 * 写真 1 枚を戻した答えのうち、済みでないものの文と、次の手の種類（済みなら null）。
 *   next: retry＝同じ 1 行を流し直せば進みうる／hide＝hide → restore の 2 行で進む／console＝コンソールで見る
 * 控えが moved なのに両方に無い写真は、hide でも進まないので、手順書の 4 章のコンソールの手へ回す（2026-12-25 利用者の決定）。
 * @param {{ outcome: string, state: string, reason?: string, kind?: string }} result
 * @returns {{ text: string, next: "retry"|"hide"|"console" }|null}
 */
function restorePhotoProblem(result) {
  switch (result.outcome) {
    case "restored":
    case "absent":
      return null;
    case "missing":
      return result.state === "moved"
        ? {
            text: "控えでは移したのに、元の場所にも運営だけの場所にも無い（戻していない。手順書の 4 章（戻す）で、コンソールで確かめて控えを直す手を見る）",
            next: "console",
          }
        : { text: "元の場所にも運営だけの場所にも無い（隠す途中で止まっていた見込み。下の hide → restore の 2 行で進む）", next: "hide" };
    case "conflict":
      return { text: "元の場所と運営だけの場所の両方にあって、中身が違う（触っていない。コンソールで見る）", next: "console" };
    case "pending":
      return { text: RESTORE_PENDING_LABELS[result.reason] ?? "まだ戻せていない", next: "retry" };
    case "malformed":
      return { text: "置き場所の形が合わない（動かしていない。コンソールで見る）", next: "console" };
    default:
      return { text: `戻す途中で失敗した（${result.kind ?? "不明なエラー"}）`, next: "retry" };
  }
}

/**
 * 2 つの並び（文字の配列）が、長さも順も要素もちょうど同じか。要素は === で比べる。どちらかが配列でなければ「違う」。
 * @param {unknown} a
 * @param {unknown} b
 * @returns {boolean}
 */
function sameList(a, b) {
  if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return false;
  return a.every((value, index) => value === b[index]);
}

/**
 * 公開範囲と restoredAt を、1 つのトランザクションで書く（restore の S7）。
 * 中で投稿 → 控えの順に読み直し、判定のときと同じであることを全部確かめてから書く（外で比べた答えで書かない）:
 *   控えがある・restoredAt が無い・投稿がある・持ち主の形と組が判定のときと同じ・指紋と元の公開範囲の形が合う・
 *   compareWithRecord が同じ。どれか合わなければ、書かずに changed（content は中身の違い・state はそれ以外）。
 * 投稿に書くのは visibility だけ（元が absent なら欄を消す・元が private なら投稿には書かない）。控えには restoredAt だけ。
 * 保全中は、ここでは読み直さない（判定で見た。同じ投稿に 2 つのコマンドを同時に流さない前提）。
 * --accept（作業 6.3）のときは、控えの指紋の代わりに、合言葉を確かめたときの今の中身の指紋（accepted.fieldHashes）と比べる。
 * あわせて、控えの写真の一覧（置き場所の並び）と元の公開範囲が、合言葉を確かめたときと同じことも見る（間に hide が
 * 控えを書き直していたら書かない）。
 * トランザクションの失敗は投げる（呼ぶ側が受けて「まだ」に入れる）。
 * @param {Object} deps PostAdminDeps（db・serverTimestamp・deleteField を使う）
 * @param {{ postId: string, ownerId: string,
 *   accepted?: { fieldHashes: Record<string, string>, recordPaths: string[], originalVisibility: string }|null }} options
 *   ownerId は判定の答えの持ち主。accepted は --accept の計画（planAccept の答え）から渡す
 * @returns {Promise<{ outcome: "restored", original: string }
 *   | { outcome: "changed", reason: "state" }
 *   | { outcome: "changed", reason: "content", names: string[], othersDiffer: boolean }>}
 */
async function restoreInTransaction(deps, { postId, ownerId, accepted = null }) {
  const { db, serverTimestamp, deleteField } = deps;
  const postRef = db.collection("posts").doc(postId);
  const recordRef = db.collection("moderationRecords").doc(postId);
  return db.runTransaction(async (tx) => {
    // 1. 読む（投稿 → 控えの順。ここより後で読まない）
    const postSnap = await tx.get(postRef);
    const recordSnap = await tx.get(recordRef);
    const post = postSnap.exists ? postSnap.data() : null;
    const record = recordSnap.exists ? recordSnap.data() : null;

    // 2. 判定のときと同じか（どれか合わなければ書かない）
    if (record === null || record.restoredAt !== undefined || post === null) return { outcome: "changed", reason: "state" };
    const { ownerId: current, problems } = inspectOwner(post, record);
    if (
      problems.length > 0 ||
      current !== ownerId ||
      !isFieldHashes(record.fieldHashes) ||
      !isOriginalVisibility(record.originalVisibility)
    ) {
      return { outcome: "changed", reason: "state" };
    }
    // --accept: 控えの写真の一覧と元の公開範囲が、合言葉を確かめたときと同じか（作業 6.3）
    if (
      accepted !== null &&
      (!isRecordPhotoList(record.photos) ||
        !sameList(
          record.photos.map(({ path }) => path),
          accepted.recordPaths
        ) ||
        record.originalVisibility !== accepted.originalVisibility)
    ) {
      return { outcome: "changed", reason: "state" };
    }
    // --accept なら、合言葉を確かめたときの今の中身と比べる（控えのときの中身とは比べない・判断 A）
    const compared = compareWithRecord(post, accepted === null ? record.fieldHashes : accepted.fieldHashes);
    if (!compared.same) {
      return { outcome: "changed", reason: "content", names: compared.names, othersDiffer: compared.othersDiffer };
    }

    // 3. 書く（投稿は visibility だけ。updatedAt・createdAt に触らない・要件 3.5）
    const original = record.originalVisibility;
    // 欄が無かった古い投稿は、欄を消して隠す前と同じに戻す（public とは書かない・作業 5.2 の前の利用者の決定）
    if (original === ORIGINAL_VISIBILITY_ABSENT) tx.update(postRef, { visibility: deleteField() });
    // 隠す前も private なら、投稿は今のまま（同じ値を書き直さない）
    else if (original !== "private") tx.update(postRef, { visibility: original });
    tx.update(recordRef, { restoredAt: serverTimestamp() });
    return { outcome: "restored", original };
  });
}

/**
 * 公開範囲を戻したことの行。
 * @param {string} original 控えの元の公開範囲（形は確かめ済み）
 * @returns {string}
 */
function visibilityRestoredLine(original) {
  if (original === ORIGINAL_VISIBILITY_ABSENT) return "公開範囲: 欄を消した（隠す前は欄が無かった。アプリは public と読む）";
  if (original === "private") return "公開範囲: 隠す前も private だったので、投稿には書いていない";
  return `公開範囲: ${original} に戻した`;
}

/**
 * 公開範囲のトランザクションが書かなかったときの文（restoreInTransaction の changed）。
 * @param {Object} written restoreInTransaction の答え
 * @returns {string}
 */
function restoreChangedText(written) {
  const head = "公開範囲: 書く直前に比べ直したら、判定のときと違ったので、変えていない（写真は元の場所にそろっている）";
  if (written.reason !== "content") return `${head}。控えか投稿が変わっていた`;
  const parts = [...written.names];
  // 知らない項目は、名前に値が入っていることがあるので、名前を出さない（restoreRefusalLines と同じ）
  if (written.othersDiffer) parts.push("知らない項目（名前は出さない）");
  return `${head}。違う項目: ${parts.join("・")}`;
}

/**
 * 接頭辞の下にある物の件数（名前は数えるだけで外へ出さない）。一覧の読み込みの失敗は、そのまま投げる（0 件と読まない）。
 * @param {Object} photos PostPhotoGateway
 * @param {string} prefix 末尾が「/」の接頭辞
 * @returns {Promise<number>}
 */
async function countObjects(photos, prefix) {
  let count = 0;
  for await (const _name of photos.list(prefix)) count += 1;
  return count;
}

/**
 * 控えを、読み直すトランザクションの中で消す（後始末の最後の手）。
 *   - 控えが無い → 消さずに "absent"
 *   - restoredAt が無い・持ち主が違う → 消さずに "changed"（後始末の間に hide が書き直した、など）
 *   - restoredAt があるのに時刻として読めない（Core の readTime が null）→ 消さずに "changed"（F1）
 *   - それ以外（restoredAt が時刻として読めて、持ち主が同じ）→ 消して "deleted"
 * トランザクションの失敗は投げる（呼ぶ側が受ける）。
 * @param {Object} db
 * @param {{ postId: string, ownerId: string }} options
 * @returns {Promise<"deleted"|"absent"|"changed">}
 */
async function deleteRecordInTransaction(db, { postId, ownerId }) {
  const recordRef = db.collection("moderationRecords").doc(postId);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(recordRef);
    if (!snap.exists) return "absent";
    const record = snap.data();
    if (record.restoredAt === undefined || record.ownerId !== ownerId) return "changed";
    // 判定の後に restoredAt が時刻として読めない値に書き換えられていたら、消さない（F1）
    if (record.restoredAt !== undefined && readTime(record.restoredAt) === null) return "changed";
    tx.delete(recordRef);
    return "deleted";
  });
}

/**
 * 公開範囲を戻した後の後始末（restore の S8・S9）。どの手の失敗も投げずに「まだ」に入れて、残りを続ける。
 *   1. 控えの写真ごとに、運営だけの場所の写真を、読んだ世代を条件にして消す（元の場所は確かめない。restoredAt は
 *      全部の写真が元の場所にそろったと確かめた後にしか書かれず、その後は投稿者のものなので、投稿者が消していても先は消す）
 *   2. 運営だけの場所の一覧を読み、残りの件数を数える（控えに無い物は、道具では消さない・2026-12-25 利用者の決定）
 *   3. 投稿数を数え直す（先を消した結果によらず流す。公開範囲を戻したので、公開だけの数が変わる）
 *   4. 先が全部消えて・一覧が 0 件で・数え直しが済んだときだけ、控えを消す
 *   5. 運営だけの場所の一覧と、控えの有無を読み直す
 * @param {Object} deps PostAdminDeps（db・photos を使う）
 * @param {{ postId: string, ownerId: string, entries: Array<{ path: string }> }} options
 * @returns {Promise<{ done: string[], pending: Array<{ text: string, next: string|null }>, recheckLine: string }>}
 */
async function cleanUpRestored(deps, { postId, ownerId, entries }) {
  const { db, photos } = deps;
  const done = [];
  const pending = [];

  // 1. 運営だけの場所の写真を消す（控えの写真ごと。読んだ世代を条件に）
  let removed = 0;
  let gone = 0;
  for (const [index, { path }] of entries.entries()) {
    let heldPath = null;
    try {
      heldPath = heldPathOf(path, { ownerId, postId });
      if (heldPath === null) {
        pending.push({
          text: `控えの写真の ${index + 1} 枚目: 置き場所の形が合わない（運営だけの場所の名前を作れない。コンソールで見る）`,
          next: "console",
        });
        continue;
      }
      const held = await photos.stat(heldPath);
      if (held === null) {
        gone += 1;
        continue;
      }
      const answer = await photos.remove(heldPath, held.generation);
      if (answer === "deleted") removed += 1;
      else if (answer === "absent") gone += 1;
      else {
        pending.push({
          text: `${shownPath(heldPath)}: まだ消せていない（読んだ後に置き直されたか、答えが知らない語だった）`,
          next: "retry",
        });
      }
    } catch (err) {
      const label = heldPath === null ? `控えの写真の ${index + 1} 枚目` : shownPath(heldPath);
      pending.push({ text: `${label}: 消す途中で失敗した（${errorKind(err)}）`, next: "retry" });
    }
  }
  done.push(
    entries.length === 0
      ? "運営だけの場所: 控えに写真が無い（消すものは無い）"
      : `運営だけの場所: 控えの ${entries.length} 枚のうち、消した ${removed} 枚・もう無かった ${gone} 枚`
  );
  const removeFailed = pending.length > 0;

  // 2. 運営だけの場所の一覧（控えに無い物と、消せなかった物が残っていないか）
  const prefix = `moderation/${ownerId}/${postId}/`;
  let leftover = null;
  try {
    leftover = await countObjects(photos, prefix);
  } catch (err) {
    pending.push({ text: `運営だけの場所の一覧: 読めなかった（${errorKind(err)}）`, next: "retry" });
  }
  if (leftover !== null && leftover > 0 && !removeFailed) {
    pending.push({
      text: `運営だけの場所に、控えに無い物が ${leftover} 件残っている（道具では消さない。控えは残した。コンソールで見る）`,
      next: "console",
    });
  }

  // 3. 投稿数を数え直す
  try {
    const counted = await recountPosts(db, ownerId);
    done.push(`投稿数: users は${POSTS_COUNT_LABELS[counted.users]}・publicProfiles は${POSTS_COUNT_LABELS[counted.publicProfiles]}`);
  } catch (err) {
    pending.push({ text: `投稿数: 数え直せなかった（${errorKind(err)}）`, next: "retry" });
  }

  // 4. 控えを消す（先が全部消えて・一覧が 0 件で・数え直しが済んだときだけ）
  const keepRecord = pending.length > 0 || leftover !== 0;
  if (!keepRecord) {
    try {
      const deleted = await deleteRecordInTransaction(db, { postId, ownerId });
      if (deleted === "deleted") done.push("控え: 消した");
      else if (deleted === "absent") done.push("控え: もう無かった");
      else {
        pending.push({
          text: `控え: 消さなかった（後始末の間に控えが変わっていた。${COMMAND_PREFIX} show ${postId} で確かめる）`,
          next: "retry",
        });
      }
    } catch (err) {
      pending.push({ text: `控え: 消せなかった（${errorKind(err)}）`, next: "retry" });
    }
  }

  // 5. 読み直す（一覧の読み込みの失敗を 0 件と読まない）
  let recheckLine;
  try {
    const remaining = await countObjects(photos, prefix);
    const exists = (await db.collection("moderationRecords").doc(postId).get()).exists;
    const recordText = exists ? (keepRecord ? "ある（「まだ」が済むまで消さない）" : "ある") : "無い";
    recheckLine =
      `読み直した結果（運営だけの場所と控えを、もう一度読んだ）: 運営だけの場所に残っている ${remaining} 件・控え: ${recordText}`;
    // 消し終えたはずなのに残っている（後始末の間に置かれた、など）
    if (pending.length === 0 && (remaining > 0 || exists)) {
      pending.push({ text: "読み直したら、運営だけの場所か控えが残っていた", next: "retry" });
    }
  } catch (err) {
    recheckLine = `読み直した結果: 読み直せなかった（${errorKind(err)}）`;
    pending.push({ text: `読み直し: 読めなかった（${errorKind(err)}）`, next: "retry" });
  }
  return { done, pending, recheckLine };
}

// MARK: - restore --accept（作業 6.3・design.md「restore」の「--accept の細部」・判断 A・要件 3.4, 3.6, 3.7, 4.7）
//
// 中身が変わった投稿を、今の中身のまま戻す。restore が「違う」で止まったときに合言葉を出し、次の回に合言葉が合えば戻す。
//   - 戻すのは、今の文書が使う写真のうち控えにあるものだけ。使われなくなった写真は戻さず、後始末で運営だけの場所から消す
//     （後始末は控えの写真の全部の先を消すので、6.2 の cleanUpRestored のまま）
//   - 今の公開範囲が private でない・今の文書に形が合わない写真の参照がある・今の文書の写真の置き場所の公開範囲が
//     戻す公開範囲と違う、のどれかなら、合言葉を出さずに断る（2026-12-25 利用者の決定）
//   - 合言葉は、対象が変わったら変わる。写真を元の場所へ戻しても変わらない（途中で止まっても、同じ 1 行で続きから動ける）
// ⚠️ 合言葉が合っても、公開範囲のトランザクションの中で、今の中身を合言葉を確かめたときの指紋ともう一度比べてから書く。
// ⚠️ 出すのは、閉じた語・数・合言葉（16 進の 8 桁）だけ。写真の置き場所は出さない（要件 8.5）。

/**
 * 写真の置き場所の公開範囲の段と比べる、戻す公開範囲。欄が無かった古い投稿（absent）は、アプリと同じく public と読む
 * （2026-12-25 利用者の決定）。
 * @param {string} original 控えの元の公開範囲（形は確かめ済み）
 * @returns {string}
 */
function acceptTargetVisibility(original) {
  return original === ORIGINAL_VISIBILITY_ABSENT ? "public" : original;
}

/**
 * 元の場所の名前の、公開範囲の段。今の形（4 段）のときだけ返し、古い形（3 段）は null（比べから外す）。
 * 名前の形は collectPhotos が確かめ済み。
 * @param {string} path
 * @returns {string|null}
 */
function visibilitySegmentOf(path) {
  const segments = path.split("/");
  return segments.length === 4 ? segments[2] : null;
}

/**
 * 中身が変わった投稿を、今の中身のまま戻す計画（読むだけ・作業 6.3）。判定が changed のときだけ呼ぶ。
 *   - 今の公開範囲が private でない → not_private（Storage は読まない。先に hide → restore）
 *   - 今の文書に、形が合わない写真の参照がある → skipped（Storage は読まない。コンソール）
 *   - 今の文書の写真（今の形）の置き場所の公開範囲が、戻す公開範囲と違う → visibility_mismatch（Storage は読まない）
 *   - どれでもない → ready。合言葉と、戻す写真（控えの写真のうち今の文書が使うもの）と、枚数を添える
 * 合言葉の対象: 控えの写真と今の文書の写真（重なりは 1 つ）の、運営だけの場所にあればその世代・無ければ元の場所の世代
 * （どちらにも無ければ入れない）と、今の中身の指紋（recordFingerprints）。運営だけの場所の名前を作れない控えの要素は、
 * 写真の口を呼ばずに外す（後始末でコンソールへ回る）。
 * Storage の読み込みの失敗は投げる（呼ぶ側が受ける。まだ何も書いていない）。
 * @param {Object} deps PostAdminDeps（photos・bucketName を使う）
 * @param {{ postId: string, post: Object, record: Object, ownerId: string }} options 判定と同じ回に読んだ投稿と控え
 * @returns {Promise<{ outcome: "not_private" }
 *   | { outcome: "skipped", count: number }
 *   | { outcome: "visibility_mismatch", count: number, target: string }
 *   | { outcome: "ready", word: string, fieldHashes: Record<string, string>, recordPaths: string[],
 *       originalVisibility: string, restoreEntries: Array<{ path: string, state: string }>,
 *       usedCount: number, unusedCount: number, addedCount: number }>}
 */
async function planAccept(deps, { postId, post, record, ownerId }) {
  const { photos, bucketName } = deps;
  // 1. 今の公開範囲が private でなければ、先に隠し直す（show の表と同じ）
  if (post.visibility !== "private") return { outcome: "not_private" };
  // 2. 今の文書が使う写真。形が合わない参照があれば、公開範囲を比べられないので断る
  const current = collectPhotos(post, { ownerId, postId, bucketName });
  if (current.skipped.length > 0) return { outcome: "skipped", count: current.skipped.length };
  // 3. 置き場所の公開範囲（今の形だけ）が、戻す公開範囲と違えば断る
  const target = acceptTargetVisibility(record.originalVisibility);
  const mismatched = current.photos.filter(({ path }) => {
    const segment = visibilitySegmentOf(path);
    return segment !== null && segment !== target;
  }).length;
  if (mismatched > 0) return { outcome: "visibility_mismatch", count: mismatched, target };

  // 4. 戻す写真（控えの写真のうち、今の文書が使うもの）と枚数
  const usedPaths = new Set(current.photos.map(({ path }) => path));
  const recordPaths = record.photos.map(({ path }) => path);
  const inRecord = new Set(recordPaths);
  const restoreEntries = record.photos.filter(({ path }) => usedPaths.has(path)).map(({ path, state }) => ({ path, state }));

  // 5. 合言葉の対象（運営だけの場所にあればその世代・無ければ元の場所の世代）
  const objects = [];
  for (const path of new Set([...recordPaths, ...usedPaths])) {
    const heldPath = heldPathOf(path, { ownerId, postId });
    if (heldPath === null) continue;
    const held = await photos.stat(heldPath);
    if (held !== null) {
      objects.push({ path: heldPath, generation: held.generation });
      continue;
    }
    const original = await photos.stat(path);
    if (original !== null) objects.push({ path, generation: original.generation });
  }
  const fieldHashes = recordFingerprints(post);
  return {
    outcome: "ready",
    word: confirmWord("accept", { objects, fieldHashes }),
    fieldHashes,
    recordPaths,
    originalVisibility: record.originalVisibility,
    restoreEntries,
    usedCount: current.photos.length,
    unusedCount: record.photos.length - restoreEntries.length,
    addedCount: current.photos.filter(({ path }) => !inRecord.has(path)).length,
  };
}

/**
 * 判定が changed のときの、--accept の行（断る行の後ろに足す）。計画が ready で、渡された合言葉が合うときだけ通す。
 *   - 計画が ready: 枚数・合言葉・--accept の 1 行。合言葉が渡されて合わなければ、その旨を先に出す
 *   - not_private・skipped・visibility_mismatch: 合言葉を出さない理由
 *   - 計画を作れなかった（Storage の読み込みの失敗）: 種類だけ
 * @param {string} postId
 * @param {Object|null} plan planAccept の答え（作れなかったら null）
 * @param {{ accept: string|null, failure: string|null }} options failure は errorKind の答え
 * @returns {{ pass: boolean, lines: string[] }}
 */
function acceptOfferLines(postId, plan, { accept, failure }) {
  const cmd = (rest) => `${COMMAND_PREFIX} ${rest}`;
  const refusedHead = accept === null ? [] : ["--accept でも戻さない（何も書いていない）"];
  if (plan === null) {
    return {
      pass: false,
      lines: [
        ...refusedHead,
        `今の中身のまま戻す（--accept）の合言葉: 作れなかった（写真を読めなかった・${failure}）。同じ 1 行をもう一度`,
      ],
    };
  }
  switch (plan.outcome) {
    case "not_private":
      return {
        pass: false,
        lines: [
          ...refusedHead,
          "今の中身のまま戻す（--accept）の合言葉は出さない（公開範囲が private でない。上の hide を流してから restore を流すと出る）",
        ],
      };
    case "skipped":
      return {
        pass: false,
        lines: [
          ...refusedHead,
          `今の中身のまま戻す（--accept）の合言葉は出さない（今の文書に、形が合わない写真の参照が ${plan.count} 件ある。手順書の 4 章で、コンソールで直す）`,
        ],
      };
    case "visibility_mismatch":
      return {
        pass: false,
        lines: [
          ...refusedHead,
          `今の中身のまま戻す（--accept）の合言葉は出さない（今の文書の写真のうち ${plan.count} 枚の置き場所の公開範囲が、戻す公開範囲（${plan.target}）と違う。手順書の 4 章で、コンソールで直す）`,
        ],
      };
    default:
      break;
  }
  if (accept !== null && accept === plan.word) return { pass: true, lines: [] };
  const lines = [];
  if (accept !== null) {
    lines.push("渡された合言葉が、今の中身と写真に合わないので、戻さない（何も書いていない。中身か写真が変わった。下の新しい合言葉で、見直してから流す）");
  }
  lines.push(
    "今の中身のまま戻すとき（判断 A。今の中身を show とコンソールで見てから流す）:",
    `  写真: 今の文書が使う ${plan.usedCount} 枚（控えから元の場所へ戻す ${plan.restoreEntries.length} 枚・隠した後に足された ${plan.addedCount} 枚）・使われなくなった ${plan.unusedCount} 枚（戻さない。後始末で運営だけの場所から消す）`,
    `  合言葉: ${plan.word}（中身か写真が変わると、合言葉も変わる）`,
    `  今の中身のまま戻す: ${cmd(`restore ${postId} --accept ${plan.word}`)}`
  );
  return { pass: false, lines };
}

/**
 * --accept が付いているのに、判定が中身の違いでない（proceed・cleanup）ときの行。合言葉は使わずに断る。
 * @param {string} postId
 * @param {{ outcome: "proceed"|"cleanup" }} gate
 * @returns {string[]}
 */
function acceptNotNeededLines(postId, gate) {
  const head =
    gate.outcome === "cleanup"
      ? "--accept は要らない（公開範囲はもう戻してあり、残りは後始末だけ）。合言葉は使わず、何も書いていない"
      : "--accept は要らない（投稿の中身が、隠したときと同じ）。合言葉は使わず、何も書いていない";
  return [
    head,
    `  --accept なしで流す: ${COMMAND_PREFIX} restore ${postId}`,
    `  今の状態を見る: ${COMMAND_PREFIX} show ${postId}`,
  ];
}

/**
 * restore: 投稿を戻す（写真を元の場所へ戻し、公開範囲と restoredAt を書き、運営だけの場所と控えを空にする）。
 * アカウントは変えない（要件 3.8）。済んだことと、まだのことを分けて出す。「まだ」が 1 つでもあれば 1。
 *   - 判定が断る（控えなし・保全中・形・投稿なし）→ restoreRefusalLines の行と終了コード
 *   - 判定が中身の違い（changed）→ 今の中身のまま戻す計画（planAccept）を作る。--accept の合言葉が合えば、
 *     今の文書が使う写真だけを戻して先へ進む（作業 6.3・判断 A）。合わなければ、断る行に合言葉の行を足して 1
 *   - --accept なのに判定が proceed・cleanup → 合言葉は使わずに断る（--accept なしの 1 行を出す）
 *   - 判定が cleanup（restoredAt あり）→ 後始末だけ
 *   - 判定が proceed → 写真を戻す → 全部そろったら公開範囲のトランザクション → 後始末
 * 保全中は判定が先に断るので、合言葉が合っても戻さない（要件 3.7）。
 * @param {Object} deps PostAdminDeps（db・photos・bucketName・serverTimestamp・deleteField を使う。auth・nowMs は使わない）
 * @param {{ postId: string, accept: string|null }} parsed
 * @returns {Promise<{ lines: string[], exitCode: 0|1 }>}
 */
async function cmdRestore(deps, { postId, accept }) {
  const lines = [`投稿 ID: ${postId}`];
  // 1. 判定（読み込みの失敗は投げる。まだ何もしていない）
  const { gate, post, record, ownerId: gateOwner } = await inspectRestorable(deps, postId);
  const refused = restoreRefusalLines(postId, gate);
  // 1a. 中身が違う: 今の中身のまま戻す計画を作り、合言葉が合うときだけ先へ進む（作業 6.3）
  let plan = null;
  if (gate.outcome === "changed") {
    let failure = null;
    try {
      plan = await planAccept(deps, { postId, post, record, ownerId: gateOwner });
    } catch (err) {
      failure = errorKind(err);
    }
    const offer = acceptOfferLines(postId, plan, { accept, failure });
    if (!offer.pass) return { lines: [...lines, ...refused.lines, ...offer.lines], exitCode: 1 };
  } else if (refused !== null) {
    return { lines: [...lines, ...refused.lines], exitCode: refused.exitCode };
  } else if (accept !== null) {
    return { lines: [...lines, ...acceptNotNeededLines(postId, gate)], exitCode: 1 };
  }
  const ownerId = gateOwner;
  // 戻す写真（--accept なら今の文書が使うものだけ）と、後始末で先を消す写真（控えの全部）
  const allEntries = record.photos.map(({ path, state }) => ({ path, state }));
  const entries = plan === null ? allEntries : plan.restoreEntries;
  lines.push(`持ち主（uid）: ${ownerId}`);
  if (plan !== null) lines.push("今の中身のまま戻す（--accept の合言葉が合った・判断 A）");

  // ここから後は投げない（戻した写真と「まだ」を出すため）
  const done = [];
  const pending = [];
  let reachedCleanup = gate.outcome === "cleanup";
  if (reachedCleanup) {
    done.push("公開範囲: もう戻してあった（戻した後の後始末の続き）");
  } else {
    // 2. 写真を 1 枚ずつ元の場所へ戻す（1 枚が失敗しても、残りを続ける）
    const results = await restoreRecordPhotos(deps.photos, { ownerId, postId, entries });
    let restoredCount = 0;
    let absentCount = 0;
    for (const result of results) {
      const problem = restorePhotoProblem(result);
      if (problem === null) {
        if (result.outcome === "restored") restoredCount += 1;
        else absentCount += 1;
        continue;
      }
      pending.push({ text: `${photoLabel(result)}: ${problem.text}`, next: problem.next });
    }
    if (plan === null) {
      done.push(
        results.length === 0
          ? "写真: 控えに写真が無い（戻すものは無い）"
          : `写真: 控えの ${results.length} 枚のうち、元の場所にそろった ${restoredCount} 枚・もともと無かった ${absentCount} 枚`
      );
    } else {
      // --accept: 戻すのは今の文書が使う写真だけ。使われなくなった写真は後始末で消す・足された写真は動かさない
      done.push(
        results.length === 0
          ? "写真: 今の文書が使う写真は、控えに無い（戻すものは無い）"
          : `写真: 今の文書が使う控えの ${results.length} 枚のうち、元の場所にそろった ${restoredCount} 枚・もともと無かった ${absentCount} 枚`,
        `写真: 使われなくなった ${plan.unusedCount} 枚は戻していない（後始末で運営だけの場所から消す）・隠した後に足された ${plan.addedCount} 枚は動かしていない`
      );
    }

    // 3. 全部そろったときだけ、公開範囲と restoredAt を 1 つのトランザクションで書く（要件 3.4）
    if (pending.length > 0) {
      pending.push({ text: "公開範囲: 写真がそろっていないので、変えていない（private のまま）", next: null });
    } else {
      try {
        const accepted =
          plan === null
            ? null
            : { fieldHashes: plan.fieldHashes, recordPaths: plan.recordPaths, originalVisibility: plan.originalVisibility };
        const written = await restoreInTransaction(deps, { postId, ownerId, accepted });
        if (written.outcome === "restored") {
          done.push(visibilityRestoredLine(written.original), "控え: 戻した日時（restoredAt）を書いた");
          reachedCleanup = true;
        } else {
          // 同じ 1 行を流し直せば、判定からやり直す（変わった中身なら、判定が断る）
          pending.push({ text: restoreChangedText(written), next: "retry" });
        }
      } catch (err) {
        pending.push({ text: `公開範囲: 戻せなかった（${errorKind(err)}。写真は元の場所にそろっている）`, next: "retry" });
      }
    }
  }

  // 4. 後始末（公開範囲を戻した後だけ）。先を消すのは控えの写真の全部（--accept で戻さなかった写真も消す）
  let recheckLine = null;
  if (reachedCleanup) {
    const rest = await cleanUpRestored(deps, { postId, ownerId, entries: allEntries });
    done.push(...rest.done);
    pending.push(...rest.pending);
    recheckLine = rest.recheckLine;
  }

  // 5. 出す（済んだこと・まだのこと・読み直し・次に流す 1 行）
  lines.push("済んだこと:", ...done.map((line) => `  - ${line}`));
  lines.push(pending.length === 0 ? "まだのこと: 無い" : "まだのこと:", ...pending.map(({ text }) => `  - ${text}`));
  if (recheckLine !== null) lines.push(recheckLine);
  lines.push("次に流す 1 行:");
  const nexts = new Set(pending.map(({ next }) => next));
  if (nexts.has("hide")) {
    lines.push(
      `  まず隠し直して、もともと無かった写真を控えに書く: ${COMMAND_PREFIX} hide ${postId}`,
      `  その後に戻す: ${COMMAND_PREFIX} restore ${postId}`
    );
  } else if (nexts.has("retry")) {
    // --accept で公開範囲を戻す前に止まったら、同じ合言葉の 1 行（写真を戻しても合言葉は変わらない）。
    // 戻した後（後始末の続き）は、--accept なしの 1 行
    const again = plan !== null && !reachedCleanup ? `restore ${postId} --accept ${plan.word}` : `restore ${postId}`;
    lines.push(`  続きから（同じ 1 行をもう一度）: ${COMMAND_PREFIX} ${again}`);
  }
  if (nexts.has("console")) {
    lines.push(
      nexts.has("hide") || nexts.has("retry")
        ? "  コンソールで見る「まだ」もある（上の 1 行だけでは済まない）"
        : "  上の「まだ」はコンソールで見る（同じ 1 行を流し直しても進まない）"
    );
  }
  // アカウントは別の 1 行（要件 3.8）。uid が引数として渡せて、出してよい形のときだけ出す
  if (isUidArg(ownerId) && isPrintableId(ownerId)) {
    lines.push(`  アカウントを戻すとき（restore はアカウントを変えない）: ${COMMAND_PREFIX} unstop --uid ${ownerId}`);
  }
  lines.push(`  今の状態を見る: ${COMMAND_PREFIX} show ${postId}`);
  return { lines, exitCode: pending.length === 0 ? 0 : 1 };
}

// MARK: - delete の 1 回目（作業 8.1・design.md「delete」の「1 回目の細部」・要件 6.1, 6.2, 6.7, 7.5, 11.8）
//
// 消すものの一覧と合言葉を出すだけ（読むだけ）。何も消さず、何も書かない。控えも作らない（守る境界・要件 6.2）。
// 順番: 投稿と控えを読む → どちらも無ければ断る → 通報を読む → 保全中なら Storage を読まずに断る → 形の問題なら
//   Storage を読まずに断る → Storage を読んで一覧と合言葉を作る（planDelete。8.2 の手順 1 が、そのまま作り直しに使う）。
// ⚠️ 合言葉には、公開範囲と控えの有無を入れない（8.2 の手順 2 が、合言葉を確かめた後に公開範囲を private にして控えを作るため）。
// ⚠️ 読み込みの失敗は投げる（main が種類だけを出して 1。0 件と読まない）。
// ⚠️ 出すのは、決まった語・数・合言葉と、形が合わない写真の位置の名前だけ。写真の置き場所は出さない（要件 8.5）。

/** 元の場所の写真の種類（置き場所の 1 段目）の表示。並びは一覧に出す順 */
const DELETE_KIND_LABELS = Object.freeze({ posts: "写真", thumbnails: "サムネイル", originals: "元の写真" });

/**
 * delete の前に、一覧を作ってよいかを確かめる（読むだけ・作業 8.1）。読み込みの失敗は投げる。
 *   - 投稿も控えも無い → nothing（通報も Storage も読まない）
 *   - 今の結果が保全中（控えだけに付いた場合・壊れた値・食い違いを含む）→ held
 *   - 持ち主の形・投稿と控えの持ち主が違う・投稿の公開範囲の形・控えの写真の一覧の形が合わない → malformed
 *     （公開範囲の形も見るのは、8.2 の手順 2 の隠すトランザクション＝文書があれば控えの有無によらず流す、が同じ形で断るため。show と同じ）
 *   - 投稿の文書があり、控えの restoredAt があるのに時刻として読めない（Core の readTime が null）→ malformed
 *     （F1。手順 2 の隠すトランザクションが同じ形で断るので、合言葉を出してから 2 回目で断る出方にしない。
 *     文書が無ければ手順 2 を通らないので見ない）
 *   - どれでもない → ready
 * 答えには、読んだ投稿・控えと、形を確かめた持ち主を添える（planDelete が、同じ回に読んだ物で一覧を作るため。読み直さない）。
 * ⚠️ 投稿と控えは、判定の答え（gate）に入れない（答えは出力の材料にもなるので、閉じた語・知っている名前・数だけにする）。
 * @param {Object} deps PostAdminDeps（db だけを使う）
 * @param {string} postId
 * @returns {Promise<{ gate: { outcome: "nothing" } | { outcome: "held", broken: boolean }
 *   | { outcome: "malformed", problems: string[] } | { outcome: "ready" },
 *   post: Object|null, record: Object|null, ownerId: string|null }>}
 */
async function inspectDeletable(deps, postId) {
  const { db } = deps;
  // 1. 投稿と控えを読む。どちらも無ければ、消すものが見つからない（通報は読まない）
  const { post, record } = await readPostAndRecord(db, postId);
  const answer = (gate, ownerId = null) => ({ gate, post, record, ownerId });
  if (post === null && record === null) return answer({ outcome: "nothing" });
  // 2. 今の結果（show・restore と同じ決め方。通報は作成時刻・更新時刻つきで渡す）。保全中なら Storage を読まない
  const reportsSnap = await db.collection("reports").where("postId", "==", postId).get();
  const reports = reportsSnap.docs.map((doc) => ({ data: doc.data(), createTime: doc.createTime, updateTime: doc.updateTime }));
  const latest = latestResult({ reports, record });
  if (latest.result === "hold") return answer({ outcome: "held", broken: latest.broken });
  // 3. 形（持ち主・公開範囲・控えの写真の一覧）
  const { ownerId, problems } = inspectOwner(post, record);
  if (record !== null && !isRecordPhotoList(record.photos)) problems.push("控えの写真の一覧（photos）の形が合わない");
  // 投稿の文書があるときだけ、restoredAt が時刻として読めない控えも断る（F1。手順 2 の隠すトランザクションが同じ形で断るため。
  // 文書が無ければ手順 2 を通らないので見ない）
  if (post !== null && record !== null && record.restoredAt !== undefined && readTime(record.restoredAt) === null) {
    problems.push(RESTORED_AT_PROBLEM);
  }
  if (problems.length > 0) return answer({ outcome: "malformed", problems });
  return answer({ outcome: "ready" }, ownerId);
}

/**
 * 消すものの一覧と合言葉を作る（読むだけ・作業 8.1。8.2 の手順 1 が、そのまま作り直しに使う）。
 *   - 元の場所: 投稿の文書の写真（collectPhotos）と、控えの写真の置き場所の和（重なりは 1 つ・文書の順 → 控えの順）。
 *     1 枚ずつ stat し、あれば置き場所と世代を対象に入れ、種類ごとに数える。控えの要素のうち、運営だけの場所の名前を
 *     作れない物（その持ち主の写真の形でない）は stat せず、形が合わない写真に「控えの写真の N 枚目」として数える
 *   - 運営だけの場所: moderation/{uid}/{postId}/ の一覧の全部を、1 件ずつ stat して世代を取る（一覧と stat の間に
 *     無くなった物は入れない）。控えの写真から作った名前に無い物を、別に数える（それも消す・2026-12-25 利用者の決定）
 *   - どちらの場所にも無い写真は、消すものが無いので対象に入れず、枚数だけを数える
 *   - 合言葉: 対象の全部（置き場所と世代）と、文書があれば recordFingerprints（無ければ null）。公開範囲と控えの有無は入れない
 * Storage の読み込みの失敗は、そのまま投げる（0 件と読まない）。
 * @param {Object} deps PostAdminDeps（photos・bucketName を使う）
 * @param {{ postId: string, post: Object|null, record: Object|null, ownerId: string }} options inspectDeletable と同じ回に読んだ物
 * @returns {Promise<{ originals: Array<{ path: string, generation: string }>, held: Array<{ path: string, generation: string }>,
 *   kinds: { posts: number, thumbnails: number, originals: number }, heldOutsideRecord: number, neither: number,
 *   skipped: string[], fieldHashes: Record<string, string>|null, word: string }>}
 */
async function planDelete(deps, { postId, post, record, ownerId }) {
  const { photos, bucketName } = deps;
  const skipped = [];
  // 1. 元の場所の候補（文書の写真 → 控えの写真の順。重なりは 1 つ）
  const paths = [];
  const seen = new Set();
  const addPath = (path) => {
    if (seen.has(path)) return;
    seen.add(path);
    paths.push(path);
  };
  if (post !== null) {
    const collected = collectPhotos(post, { ownerId, postId, bucketName });
    for (const photo of collected.photos) addPath(photo.path);
    skipped.push(...collected.skipped);
  }
  /** 控えの写真から作った、運営だけの場所の名前（控えの写真に無い物を数えるため） */
  const recordHeld = new Set();
  if (record !== null) {
    for (const [index, { path }] of record.photos.entries()) {
      const heldPath = heldPathOf(path, { ownerId, postId });
      if (heldPath === null) {
        // 置き場所は出さない（その持ち主の写真の形でない＝ほかの人の写真かもしれないので、元の場所も読まない）
        skipped.push(`控えの写真の ${index + 1} 枚目`);
        continue;
      }
      recordHeld.add(heldPath);
      addPath(path);
    }
  }

  // 2. 元の場所（あれば置き場所と世代を対象に入れ、種類ごとに数える）
  const originals = [];
  const kinds = { posts: 0, thumbnails: 0, originals: 0 };
  const absentPaths = [];
  for (const path of paths) {
    const found = await photos.stat(path);
    if (found === null) {
      absentPaths.push(path);
      continue;
    }
    originals.push({ path, generation: found.generation });
    // 1 段目は collectPhotos・heldPathOf が確かめた種類（posts・thumbnails・originals のどれか）
    kinds[path.split("/")[0]] += 1;
  }

  // 3. 運営だけの場所（その投稿の分の一覧の全部）
  const held = [];
  let heldOutsideRecord = 0;
  for await (const name of photos.list(`moderation/${ownerId}/${postId}/`)) {
    const found = await photos.stat(name);
    if (found === null) continue;
    held.push({ path: name, generation: found.generation });
    if (!recordHeld.has(name)) heldOutsideRecord += 1;
  }

  // 4. どちらの場所にも無い写真（元の場所に無く、運営だけの場所の一覧にも無い）
  const heldNames = new Set(held.map(({ path }) => path));
  const neither = absentPaths.filter((path) => !heldNames.has(heldPathOf(path, { ownerId, postId }))).length;

  // 5. 合言葉（公開範囲と控えの有無は入れない）
  const fieldHashes = post === null ? null : recordFingerprints(post);
  const word = confirmWord("delete", { objects: [...originals, ...held], fieldHashes });
  return { originals, held, kinds, heldOutsideRecord, neither, skipped, fieldHashes, word };
}

/**
 * inspectDeletable の答えのうち、一覧を作らないものの行（作るとき＝ready は null）。どれも終了コードは 1。
 * @param {string} postId
 * @param {Object} gate inspectDeletable の gate
 * @returns {string[]|null}
 */
function deleteRefusalLines(postId, gate) {
  switch (gate.outcome) {
    case "nothing":
      return [
        "投稿の文書も控えも無いので、消すものが見つからない（投稿 ID を確かめる）",
        `  今の状態を見る: ${COMMAND_PREFIX} show ${postId}`,
      ];
    case "held":
      return [
        gate.broken
          ? "今の結果を保全中として扱う（結果が食い違う・形が合わない記録がある）ので、消さない（一覧も合言葉も出さない）"
          : "今の結果が保全中なので、消さない（一覧も合言葉も出さない）",
        "  保全中は、戻す・消すを流さない（手順書の 3 章）",
      ];
    case "malformed":
      return [...gate.problems.map((problem) => `⚠️ ${problem}`), `消さない（一覧も合言葉も出さない）。${CONSOLE_CHAPTER_GUIDE}`];
    default:
      return null;
  }
}

/**
 * 一覧と合言葉の行（作業 8.1）。置き場所は出さない（件数と、形が合わない写真の位置の名前だけ）。
 * @param {string} postId
 * @param {{ post: Object|null, record: Object|null, ownerId: string, plan: Object }} options plan は planDelete の答え
 * @returns {string[]}
 */
function deleteListLines(postId, { post, record, ownerId, plan }) {
  const cmd = (rest) => `${COMMAND_PREFIX} ${rest}`;
  const lines = [`持ち主（uid）: ${ownerId}`];
  if (record === null) {
    lines.push("控え: 無い（消すときは先に、hide と同じ手で控えを作って非公開にする。写真は移さない）");
  } else {
    // restoredAt が読めない控え（F1）は「戻した後」と出さない。ここに届くのは投稿の文書が無いときだけ
    // （文書があれば inspectDeletable が形の問題で先に断る）。消す手は今どおり（控えの restoredAt は見ない）
    if (record.restoredAt === undefined) lines.push("控え: ある（隠している）");
    else if (readTime(record.restoredAt) === null) lines.push(`控え: ある（${RESTORED_AT_PROBLEM}。戻した後かは分からない）`);
    else lines.push("控え: ある（戻した後・後始末が残っている）");
    // 控えがあっても、2 回目の手順 2 は非公開にする（2026-12-25 利用者の決定・作業 8.2）。今ある行は変えずに 1 行足す
    if (post !== null && post.visibility !== "private") {
      lines.push(
        record.restoredAt === undefined
          ? "公開範囲: private でない（消すときは先に、hide と同じ手で非公開にする。写真は移さない）"
          : "公開範囲: private でない（消すときは先に、hide と同じ手で控えを隠したものとして書き直し、非公開にする。写真は移さない）"
      );
    }
  }
  lines.push("消すものの一覧（まだ何も消していない・何も書いていない）:");
  for (const [kind, label] of Object.entries(DELETE_KIND_LABELS)) {
    lines.push(`  - ${label}: ${plan.kinds[kind]} 枚（元の場所）`);
  }
  lines.push(
    `  - 運営だけの場所へ移した写真: ${plan.held.length} 枚（うち控えの写真に無い物 ${plan.heldOutsideRecord} 件）`,
    post === null ? "  - 投稿の文書: 0 件（もう無い）" : "  - 投稿の文書: 1 件",
    `  - 形が合わない写真: ${plan.skipped.length} 件（道具では消さない）`
  );
  if (plan.neither > 0) {
    lines.push(`文書か控えにあるが、元の場所にも運営だけの場所にも無い写真: ${plan.neither} 枚（消すものは無い）`);
  }
  // 文書が無く控えだけのときは、控えの skippedCount（隠したときに形が合わなかった写真の数）を 1 行だけ出す
  // （作業 8.3・2026-12-25 利用者の決定）。位置は文書と一緒に無くなったので出せない。消す判断には使わない（0 件でも 1 件以上でも
  // --confirm だけで消せる）。文書があるときは、文書から数えた形が合わない写真（plan.skipped）を出すので読まない
  if (post === null && record !== null) {
    const count = shown(record.skippedCount, (value) => Number.isSafeInteger(value) && value >= 0);
    if (count !== "0") {
      const countText = count === ABSENT || count === MALFORMED ? count : `${count} 件`;
      lines.push(`隠したときに形が合わなかった写真（控えの数）: ${countText}（投稿の文書が無いので、位置は分からない。道具では消さない）`);
    }
  }
  if (plan.skipped.length > 0) {
    lines.push(
      `⚠️ 形が合わない写真: ${plan.skipped.length} 件（位置: ${plan.skipped.join("・")}）。--confirm だけでは何も消さない`,
      "  手順書の 5 章: 文書を消す前にコンソールで見る。その投稿者の写真なら手で消してから、残すと決めたうえで --leave-skipped を足す"
    );
  }
  lines.push(`合言葉: ${plan.word}（写真の世代か文書の中身が変わると、合言葉も変わる）`, "次に流す 1 行:");
  if (plan.skipped.length > 0) {
    lines.push(
      `  形が合わない写真を残すと決めたうえで消す（文書は戻せない）: ${cmd(`delete ${postId} --confirm ${plan.word} --leave-skipped`)}`
    );
  } else {
    lines.push(`  消す（文書は戻せない。一覧を見直してから流す）: ${cmd(`delete ${postId} --confirm ${plan.word}`)}`);
  }
  lines.push(`  今の状態を見る: ${cmd(`show ${postId}`)}`);
  return lines;
}

/**
 * delete: 消すもの（写真・サムネイル・元の写真・運営だけの場所の写真・投稿の文書・形が合わない写真）の件数と合言葉を出す
 * （作業 8.1。読むだけ。何も消さず、何も書かない。控えも作らない・要件 6.1, 6.2）。
 *   - --confirm → 2 回目（confirmDelete・作業 8.2。--leave-skipped つきも同じ所へ渡す・作業 8.3）
 *   - 投稿も控えも無い・保全中・形の問題 → 一覧も合言葉も出さずに 1（Storage を読まない）
 *   - どれでもない → 一覧と合言葉を出して 0（形が合わない写真があっても 0。⚠️ と --leave-skipped の 1 行で知らせる）
 * --leave-skipped は --confirm が無いと付けられない（parseArgs が 2 で断る）。
 * @param {Object} deps PostAdminDeps（1 回目は db・photos・bucketName を使う。書く口・写す口・消す口・auth・nowMs は使わない）
 * @param {{ postId: string, confirm: string|null, leaveSkipped?: boolean }} parsed
 * @returns {Promise<{ lines: string[], exitCode: 0|1 }>}
 */
async function cmdDelete(deps, { postId, confirm, leaveSkipped = false }) {
  if (confirm !== null) return confirmDelete(deps, { postId, confirm, leaveSkipped });
  const lines = [`投稿 ID: ${postId}`];
  // 1. 判定（読み込みの失敗は投げる）
  const { gate, post, record, ownerId } = await inspectDeletable(deps, postId);
  const refused = deleteRefusalLines(postId, gate);
  if (refused !== null) return { lines: [...lines, ...refused], exitCode: 1 };
  // 2. 一覧と合言葉（Storage の読み込みの失敗は投げる）
  const plan = await planDelete(deps, { postId, post, record, ownerId });
  return { lines: [...lines, ...deleteListLines(postId, { post, record, ownerId, plan })], exitCode: 0 };
}

// MARK: - delete の 2 回目（作業 8.2・design.md「delete」の手順 1〜8 と「2 回目の細部」・要件 3.8, 4.7, 5.3, 6.2〜6.6, 6.8, 11.4, 11.8）
//
// 順番: 判定と一覧を作り直す（手順 1）→ 隠すトランザクション（2・一覧のときに文書があるときだけ）→ 元の場所の写真を消す（3）
//   → 運営だけの場所の写真を消す（4）→ 読み直す（5）→ 文書を比べて消す（6・一覧のときに文書があるときだけ）
//   → 投稿数を数え直す（7）→ 控えを消して、全部を読み直す（8）。
// ⚠️ 合言葉が合うまで何も書かない（控えも作らない・守る境界）。合言葉が違う・形が合わない写真がある、は手順 2 より前で断る。
// ⚠️ 隠すトランザクションの失敗は投げる（まだ何も書けていない）。通った後は投げない（main は投げられると行を捨てるので、
//    済んだことと「まだ」を出せなくなる）。どの手の失敗も「まだ」に入れ、「まだ」があれば次の手へ進まない。
// ⚠️ 写真が 1 枚でも残れば、文書を消さない（要件 6.4）。読み直しは planDelete をもう一度流して数える
//    （消した物だけを読み直すと、一覧の後に置かれた写真を見落とすため）。
// ⚠️ 出すのは、決まった語・数・失敗の種類だけ。置き場所は出さない（一覧から取った名前は形を確かめていないため。1 回目とそろえる）。
// ⚠️ --leave-skipped（作業 8.3）: 手順 1 の「形が合わない写真」の断りの所だけで分ける（保全中・形の問題・合言葉が違う、は
//    札つきでも先に断る）。残す写真は「まだ」に入れない（入れると手順 6〜8 へ進まず、文書と控えが残る）。読みも消しもしない。
//    形が合わない写真が 0 件なのに札が付いていれば「要らない」で断る（2026-12-25 利用者の決定・restore --accept と同じ形）。

/**
 * 一覧の写真を、一覧のときの世代を条件にして 1 枚ずつ消す（手順 3・4）。1 枚が失敗しても残りを続け、投げない。
 * @param {Object} photos PostPhotoGateway
 * @param {Array<{ path: string, generation: string }>} objects planDelete の originals か held
 * @returns {Promise<{ total: number, deleted: number, gone: number, changed: number, failed: number, kinds: string[] }>}
 *   gone は「もう無かった」、changed は世代が変わっていた（か答えが知らない語）、kinds は失敗の種類（重なりは 1 つ）
 */
async function removeListed(photos, objects) {
  const tally = { total: objects.length, deleted: 0, gone: 0, changed: 0, failed: 0, kinds: [] };
  for (const { path, generation } of objects) {
    try {
      const answer = await photos.remove(path, generation);
      if (answer === "deleted") tally.deleted += 1;
      else if (answer === "absent") tally.gone += 1;
      // "changed" と知らない語は、消せていない側に倒す
      else tally.changed += 1;
    } catch (err) {
      tally.failed += 1;
      const kind = errorKind(err);
      if (!tally.kinds.includes(kind)) tally.kinds.push(kind);
    }
  }
  return tally;
}

/**
 * 消した結果の「済んだこと」の 1 行と、「まだ」の行（手順 3・4）。
 * @param {string} label 場所の名前
 * @param {Object} tally removeListed の答え
 * @returns {{ done: string, pending: string[] }}
 */
function removedLines(label, tally) {
  const done =
    tally.total === 0
      ? `${label}: 一覧に無い（消すものは無い）`
      : `${label}: 一覧の ${tally.total} 枚のうち、消した ${tally.deleted} 枚・もう無かった ${tally.gone} 枚`;
  const pending = [];
  if (tally.changed > 0) {
    pending.push(`${label}: まだ消せていない ${tally.changed} 枚（一覧の後に置き直されたか、答えが知らない語だった）`);
  }
  if (tally.failed > 0) pending.push(`${label}: 消す途中で失敗した ${tally.failed} 枚（${tally.kinds.join("・")}）`);
  return { done, pending };
}

/**
 * 手順 1 と同じ投稿・控えで planDelete をもう一度流し、元の場所と運営だけの場所に残っている件数を数える（手順 5・8）。
 * 読めなければ件数を null にして、種類を返す（0 件と読まない）。投げない。
 * @param {Object} deps PostAdminDeps
 * @param {{ postId: string, post: Object|null, record: Object|null, ownerId: string }} target 手順 1 で読んだ物
 * @returns {Promise<{ originals: number, held: number, failure: null } | { originals: null, held: null, failure: string }>}
 */
async function remainingTargets(deps, target) {
  try {
    const again = await planDelete(deps, target);
    return { originals: again.originals.length, held: again.held.length, failure: null };
  } catch (err) {
    return { originals: null, held: null, failure: errorKind(err) };
  }
}

/**
 * 投稿の文書を、一覧のときの中身と比べてから消す（手順 6）。公開範囲は比べない（手順 2 で private にするため。
 * 公開範囲も比べる compareWithRecord は使わない）。トランザクションの失敗は投げる（呼ぶ側が受ける）。
 *   - 文書が無い → 消さずに { outcome: "absent" }（一覧の後に無くなった）
 *   - 指紋（recordFingerprints）が一覧のときと違う・持ち主が違う → 消さずに { outcome: "changed", names, othersDiffer, ownerDiffers }
 *   - 同じ → 消して { outcome: "deleted" }
 * @param {Object} db
 * @param {{ postId: string, ownerId: string, fieldHashes: Record<string, string> }} options fieldHashes は一覧のときの指紋
 * @returns {Promise<{ outcome: "absent" } | { outcome: "deleted" }
 *   | { outcome: "changed", names: string[], othersDiffer: boolean, ownerDiffers: boolean }>}
 */
async function deletePostInTransaction(db, { postId, ownerId, fieldHashes }) {
  const postRef = db.collection("posts").doc(postId);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(postRef);
    if (!snap.exists) return { outcome: "absent" };
    const post = snap.data();
    const { names, otherCount } = diffFields(fieldHashes, recordFingerprints(post));
    const ownerDiffers = post.userId !== ownerId;
    if (names.length > 0 || otherCount > 0 || ownerDiffers) {
      return { outcome: "changed", names, othersDiffer: otherCount > 0, ownerDiffers };
    }
    tx.delete(postRef);
    return { outcome: "deleted" };
  });
}

/**
 * 手順 6 で文書を消さなかったときの「まだ」の行（deletePostInTransaction の changed）。
 * @param {{ names: string[], othersDiffer: boolean, ownerDiffers: boolean }} written
 * @returns {string}
 */
function deleteChangedText(written) {
  const head = "投稿の文書: 消す直前に比べ直したら、一覧のときと違ったので、消していない（一覧と新しい合言葉からやり直す）";
  const parts = [...written.names];
  // 知らない項目は、名前に値が入っていることがあるので、名前を出さない（restoreChangedText と同じ）
  if (written.othersDiffer) parts.push("知らない項目（名前は出さない）");
  if (written.ownerDiffers && !parts.includes("userId")) parts.push("持ち主");
  return parts.length === 0 ? head : `${head}。違う項目: ${parts.join("・")}`;
}

/**
 * 控えを、読み直すトランザクションの中で消す（手順 8・delete 用）。restore の deleteRecordInTransaction と違い、
 * restoredAt は見ない（delete の手順 2 は控えを隠したものにするので、restoredAt は無い）。
 *   - 控えが無い → "absent"
 *   - 持ち主が違う → 消さずに "changed"
 *   - それ以外 → 消して "deleted"
 * トランザクションの失敗は投げる（呼ぶ側が受ける）。
 * @param {Object} db
 * @param {{ postId: string, ownerId: string }} options
 * @returns {Promise<"deleted"|"absent"|"changed">}
 */
async function deleteRecordForDelete(db, { postId, ownerId }) {
  const recordRef = db.collection("moderationRecords").doc(postId);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(recordRef);
    if (!snap.exists) return "absent";
    if (snap.data().ownerId !== ownerId) return "changed";
    tx.delete(recordRef);
    return "deleted";
  });
}

/**
 * 写真の読み直しの行の中身（手順 5・8）。
 * @param {Object} left remainingTargets の答え
 * @returns {string}
 */
function remainingText(left) {
  if (left.failure !== null) return `写真は読み直せなかった（${left.failure}）`;
  return `元の場所に残っている ${left.originals} 枚・運営だけの場所に残っている ${left.held} 枚`;
}

/**
 * delete の 2 回目（--confirm）。順番は上の MARK のとおり。
 *   - 判定で断る・合言葉が違う・形が合わない写真があって --leave-skipped が無い → 何も書かずに 1
 *     （合言葉が違う・形が合わないときは、一覧と新しい合言葉）
 *   - --leave-skipped が付いているのに、形が合わない写真が 0 件 → 何も書かずに「要らない」と一覧を出して 1（作業 8.3）
 *   - 隠すトランザクションが断った（文書が無くなった・形）・持ち主が一覧のときと違う → 写真を消さずに 1
 *   - 済んだこと・まだのこと・（--leave-skipped なら）残したもの・読み直しを出す。
 *     「まだ」が無く、最後の読み直しが全部 0 で、残した写真が 0 件のときだけ 0（残せば 1・要件 6.6）
 * @param {Object} deps PostAdminDeps（db・photos・bucketName・serverTimestamp を使う。auth・nowMs は使わない）
 * @param {{ postId: string, confirm: string, leaveSkipped?: boolean }} parsed
 * @returns {Promise<{ lines: string[], exitCode: 0|1 }>}
 */
async function confirmDelete(deps, { postId, confirm, leaveSkipped = false }) {
  const { db } = deps;
  const lines = [`投稿 ID: ${postId}`];
  const cmd = (rest) => `${COMMAND_PREFIX} ${rest}`;

  // 1. 判定と一覧を作り直す（1 回目と同じ。読み込みの失敗は投げる。まだ何もしていない）
  const { gate, post, record, ownerId } = await inspectDeletable(deps, postId);
  const refused = deleteRefusalLines(postId, gate);
  if (refused !== null) return { lines: [...lines, ...refused], exitCode: 1 };
  const plan = await planDelete(deps, { postId, post, record, ownerId });
  const listLines = () => deleteListLines(postId, { post, record, ownerId, plan });
  if (plan.word !== confirm) {
    return {
      lines: [...lines, "渡された合言葉が、今の一覧に合わないので、消さない（何も消していない・何も書いていない）", ...listLines()],
      exitCode: 1,
    };
  }
  if (plan.skipped.length > 0 && !leaveSkipped) {
    return {
      lines: [...lines, "形が合わない写真があるので、--confirm だけでは消さない（何も消していない・何も書いていない）", ...listLines()],
      exitCode: 1,
    };
  }
  // 札が要らない回は止める（1 回目の一覧の後に形が合わない写真が無くなった変化にも気づける・2026-12-25 利用者の決定）
  if (plan.skipped.length === 0 && leaveSkipped) {
    return {
      lines: [...lines, "--leave-skipped は要らない（形が合わない写真が無い）。何も消していない・何も書いていない", ...listLines()],
      exitCode: 1,
    };
  }
  /** 残すと決めた写真の位置（--leave-skipped のときだけ。「まだ」には入れない・読みも消しもしない） */
  const left = leaveSkipped ? plan.skipped : [];

  // 2. 隠すトランザクション（一覧のときに文書があるときだけ。失敗は投げる＝まだ何も書けていない）
  const done = [];
  if (post !== null) {
    const hidden = await hideInTransaction(deps, postId);
    if (hidden.outcome === "no_post") {
      return {
        lines: [
          ...lines,
          "一覧の後に投稿の文書が無くなったので、何も消さない（何も書いていない）",
          `  一覧と新しい合言葉を出す: ${cmd(`delete ${postId}`)}`,
        ],
        exitCode: 1,
      };
    }
    if (hidden.outcome === "malformed") {
      return {
        lines: [...lines, ...hidden.problems.map((problem) => `⚠️ ${problem}`), `消さない（何も書いていない）。${CONSOLE_CHAPTER_GUIDE}`],
        exitCode: 1,
      };
    }
    if (hidden.ownerId !== ownerId) {
      return {
        lines: [
          ...lines,
          "⚠️ 投稿の文書の持ち主が、一覧のときと違う",
          ...hiddenDoneLines(hidden).map((line) => `  ${line}`),
          `写真も文書も消していない。${CONSOLE_CHAPTER_GUIDE}`,
        ],
        exitCode: 1,
      };
    }
    done.push(...hiddenDoneLines(hidden));
  } else {
    done.push("公開範囲・控え: 投稿の文書が一覧のときから無いので、隠すトランザクションは流していない");
  }
  lines.push(`持ち主（uid）: ${ownerId}`);

  // ここから後は投げない（済んだことと「まだ」を出すため）
  const pending = [];

  // 3・4. 元の場所 → 運営だけの場所の写真を、一覧のときの世代を条件に消す
  for (const [label, objects] of [
    ["元の場所の写真", plan.originals],
    ["運営だけの場所の写真", plan.held],
  ]) {
    const removed = removedLines(label, await removeListed(deps.photos, objects));
    done.push(removed.done);
    pending.push(...removed.pending);
  }

  // 5. 読み直す（1 枚でも残っていれば、文書を消さない・要件 6.4）
  const target = { postId, post, record, ownerId };
  const afterPhotos = await remainingTargets(deps, target);
  let recheckLine = `読み直した結果（元の場所と運営だけの場所を、もう一度読んだ）: ${remainingText(afterPhotos)}`;
  if (afterPhotos.failure !== null) {
    pending.push(`写真の読み直し: 読めなかった（${afterPhotos.failure}。文書は消していない）`);
  } else if (afterPhotos.originals + afterPhotos.held > 0) {
    pending.push(
      `読み直したら、写真が残っていた（元の場所 ${afterPhotos.originals} 枚・運営だけの場所 ${afterPhotos.held} 枚。文書は消していない）`
    );
  }

  // 6. 文書を、一覧のときの中身と比べて消す（一覧のときに文書があるときだけ）
  if (pending.length === 0) {
    if (post === null) {
      done.push("投稿の文書: 一覧のときから無い");
    } else {
      try {
        const written = await deletePostInTransaction(db, { postId, ownerId, fieldHashes: plan.fieldHashes });
        if (written.outcome === "deleted") done.push("投稿の文書: 消した");
        else if (written.outcome === "absent") {
          pending.push("投稿の文書: 一覧の後に無くなっていた（消していない。一覧と新しい合言葉からやり直す）");
        } else pending.push(deleteChangedText(written));
      } catch (err) {
        pending.push(`投稿の文書: 消せなかった（${errorKind(err)}）`);
      }
    }
  }

  // 7. 投稿数を数え直す（失敗したら控えを残す）
  if (pending.length === 0) {
    try {
      const counted = await recountPosts(db, ownerId);
      done.push(`投稿数: users は${POSTS_COUNT_LABELS[counted.users]}・publicProfiles は${POSTS_COUNT_LABELS[counted.publicProfiles]}`);
    } catch (err) {
      pending.push(`投稿数: 数え直せなかった（${errorKind(err)}。控えは残した）`);
    }
  }

  // 8. 控えを消して、写真・運営だけの場所・文書・控えを読み直す
  if (pending.length === 0) {
    try {
      const deleted = await deleteRecordForDelete(db, { postId, ownerId });
      if (deleted === "deleted") done.push("控え: 消した");
      else if (deleted === "absent") done.push("控え: もう無かった");
      else pending.push("控え: 消さなかった（消す直前に読んだら、持ち主が違っていた）");
    } catch (err) {
      pending.push(`控え: 消せなかった（${errorKind(err)}）`);
    }
    const final = await remainingTargets(deps, target);
    let docsText;
    let docsLeft;
    try {
      const again = await readPostAndRecord(db, postId);
      docsText = `投稿の文書: ${again.post === null ? "無い" : "ある"}・控え: ${again.record === null ? "無い" : "ある"}`;
      docsLeft = again.post !== null || again.record !== null;
    } catch (err) {
      // 読めなかったのに「無い」と出さない
      docsText = `投稿の文書と控え: 読めなかった（${errorKind(err)}）`;
      docsLeft = true;
    }
    recheckLine = `読み直した結果（元の場所・運営だけの場所・投稿の文書・控えを、もう一度読んだ）: ${remainingText(final)}・${docsText}`;
    const photosLeft = final.failure !== null || final.originals + final.held > 0;
    if (pending.length === 0 && (photosLeft || docsLeft)) {
      pending.push("読み直したら、写真・文書・控えのどれかが残っていた（か、読めなかった）");
    }
  }

  // 出す（済んだこと・まだのこと・読み直し・次に流す 1 行）
  lines.push("済んだこと:", ...done.map((line) => `  - ${line}`));
  lines.push(pending.length === 0 ? "まだのこと: 無い" : "まだのこと:", ...pending.map((line) => `  - ${line}`));
  // 残したもの（--leave-skipped・作業 8.3）。位置は 1 回目と同じ名前（置き場所は出さない）。
  // 文書と控えを消した後は、この行が位置の最後の手がかり
  if (left.length > 0) {
    lines.push(
      `残したもの: 形が合わない写真 ${left.length} 件（位置: ${left.join("・")}）。道具では読んでも消してもいない`,
      "  位置を控えておく（文書と控えを消した後は、道具からはたどれない。手順書の 5 章）"
    );
  }
  lines.push(recheckLine, "次に流す 1 行:");
  if (pending.length > 0) {
    lines.push(`  続きから（一覧と新しい合言葉を出す）: ${cmd(`delete ${postId}`)}`, `  今の状態を見る: ${cmd(`show ${postId}`)}`);
  }
  // 投稿と控えが無くなった後の入口（要件 3.8, 5.3）。uid が引数として渡せて、出してよい形のときだけ
  if (isUidArg(ownerId) && isPrintableId(ownerId)) {
    lines.push(
      `  同じ人のほかの投稿を見る: ${cmd(`posts --uid ${ownerId}`)}`,
      `  アカウントを戻すとき（delete はアカウントを変えない）: ${cmd(`unstop --uid ${ownerId}`)}`
    );
  }
  // 残した写真があれば、ほかが全部済んでも 1（要件 6.6）
  return { lines, exitCode: pending.length === 0 && left.length === 0 ? 0 : 1 };
}

// MARK: - review（作業 7.1・design.md「post-admin」の「review の細部」・要件 5.5, 7.1〜7.6）
//
// その投稿への通報の全件と控えに、同じ結果と同じ日時（サーバーの時刻）を、1 つの batch（まとめて書く書き込み）で書く。
// ⚠️ 書くのは batch の update だけ（set・merge は使わない）。読んだ後に消えた通報や控えを、2 項目だけの文書として
//    作り直さないため。update なら、その batch は丸ごと失敗して何も書けない（半分だけ書けた状態を作らない・要件 7.1）。
// ⚠️ 書くのは reviewResult・reviewedAt の 2 項目だけ（通報を消さない・アプリが書いた 5 項目を変えない・要件 7.6）。
// ⚠️ 投稿の文書は読まない（文書が無くても書ける・要件 7.3）。持ち主と形も見ない（2026-12-25 利用者の決定）。
// ⚠️ 読み込みと commit の失敗は投げる（まだ何も書けていない。main が種類だけを出して 1）。

/** review の結果の引数が 3 種類のどれでもないときの文言（固定。値を入れない） */
const REVIEW_RESULT_MESSAGE = "post-admin: review の結果は、no_violation・violation・hold のどれかにする";

/**
 * review: 結果を書く。
 * @param {Object} deps PostAdminDeps（db・serverTimestamp だけを使う）
 * @param {{ postId: string, result: string }} parsed
 * @returns {Promise<{ lines: string[], exitCode: 0|1 }>}
 */
async function cmdReview(deps, { postId, result }) {
  // 3 種類のほかは、何も読まずに止める（parseArgs が通した後にしか呼ばれないが、書く口の前で要件 7.2 を守る）
  if (!isReviewResult(result)) throw new TypeError(REVIEW_RESULT_MESSAGE);
  const { db, serverTimestamp } = deps;
  const cmd = (rest) => `${COMMAND_PREFIX} ${rest}`;

  // 1. 読む（控え → 通報。失敗は投げる。片方を「無い」と読み替えて、残りだけに書く形にしない・要件 5.6 と同じ向き）
  const recordRef = db.collection("moderationRecords").doc(postId);
  const recordSnap = await recordRef.get();
  const reportsSnap = await db.collection("reports").where("postId", "==", postId).get();
  const record = recordSnap.exists ? recordSnap.data() : null;
  const lines = [`投稿 ID: ${postId}`];

  // 2. 書く所が無ければ断る（batch を作らない・要件 7.5 の裏）
  if (record === null && reportsSnap.docs.length === 0) {
    lines.push(
      "通報も控えも無いので、結果を書く所が無い（何も書いていない。投稿 ID を確かめる）",
      `  今の状態を見る: ${cmd(`show ${postId}`)}`
    );
    return { lines, exitCode: 1 };
  }

  // 3. 書く前の今の結果（show と同じ決め方。通報は ReportSnap＝中身・作成時刻・更新時刻で渡す）
  const reports = reportsSnap.docs.map((doc) => ({ data: doc.data(), createTime: doc.createTime, updateTime: doc.updateTime }));
  const before = latestResult({ reports, record });

  // 4. 1 つの batch で、通報の全件と控えに、同じ結果と同じサーバーの時刻を書く。
  //    もう同じ結果でも書き直す（全件の日時をそろえる・2026-12-25 利用者の決定）
  const reviewedAt = serverTimestamp();
  const batch = db.batch();
  for (const doc of reportsSnap.docs) batch.update(doc.ref, { reviewResult: result, reviewedAt });
  if (record !== null) batch.update(recordRef, { reviewResult: result, reviewedAt });
  await batch.commit();

  // 5. 出す（書いた後は読み直さない。日時はサーバーの時刻なので show で見る・2026-12-25 利用者の決定）
  lines.push(
    `書く前の今の結果: ${latestResultText(before)}`,
    `結果を書いた: ${result}（${RESULT_LABELS[result]}）`,
    `  通報: ${reportsSnap.docs.length} 件に書いた`,
    `  控え: ${record !== null ? "書いた" : "無い（書いていない）"}`,
    "  （通報と控えに、同じ結果と同じ日時を、1 回の書き込みで書いた）"
  );
  // 保全中を外したときは知らせる（要件 7.4 のとおり断らない・2026-12-25 利用者の決定）
  if (before.result === "hold" && result !== "hold") lines.push("⚠️ 保全中を外した（書く前の今の結果が保全中だった）");
  if (result === "hold") lines.push("保全中なので、戻す・消すは流さない（手順書の 3 章）");
  lines.push(`確かめる（書いた日時も出る）: ${cmd(`show ${postId}`)}`);
  return { lines, exitCode: 0 };
}

// MARK: - pending（作業 7.2・design.md「post-admin」の「pending の細部」・要件 7.7, 7.8）
//
// 残りの一覧（読むだけ）。隠している投稿（控えが残っているもの）の全部と、結果の無い通報を期限の早い順に並べる。
// ⚠️ 読むのは、控えの全件（moderationRecords の get）・通報の全件（reports を PENDING_REPORT_FIELDS の 4 項目だけ select）・
//    控えごとの投稿の get だけ。書く口・写真の口・Auth は使わない。並び順・件数の上限は問い合わせに付けない（手元で並べる）。
// ⚠️ 投稿の文書は「あるか」と visibility の 2 つだけを見る（2026-12-25 利用者の決定。ほかの項目は出さない）。
// ⚠️ 通報した人・された人の ID は読まない（select に入れない）。
// ⚠️ 読み込みの失敗は投げる（main が種類だけを出して 1）。0 件・「無い」と読み替えない（要件 5.6）。
// 結果の数え方・期限・受け付けた時刻は、どれも Core の判定を借りる（通報は ReportSnap で渡す）。

/** pending が通報から読む項目（select）。結果の数え方と理由の表示に要る分だけ */
const PENDING_REPORT_FIELDS = Object.freeze(["postId", "reason", "reviewResult", "reviewedAt"]);

/**
 * 時刻 2 つの前後（読めない時刻は先頭。どちらも読めなければ同じ）。show の通報・posts の投稿と同じく、読めないものを先に置く。
 * @param {unknown} a
 * @param {unknown} b
 * @returns {number}
 */
function compareReadableFirst(a, b) {
  const ta = readTime(a);
  const tb = readTime(b);
  if (ta === null || tb === null) return (ta === null ? 0 : 1) - (tb === null ? 0 : 1);
  return compareTimes(ta, tb);
}

/**
 * 文字 2 つの順（UTF-16 の並び。地域の設定で変わる localeCompare は使わない）。同点の決め方にだけ使う。
 * @param {string} a
 * @param {string} b
 * @returns {number}
 */
function compareText(a, b) {
  if (a === b) return 0;
  return a < b ? -1 : 1;
}

/**
 * 隠している投稿 1 件の行（控え 1 件と、その投稿の文書・通報から作る）。
 * @param {{ id: string, record: Object, post: Object|null, reports: Object[] }} entry
 * @returns {string}
 */
function pendingRecordLine({ id, record, post, reports }) {
  const shownId = isPostIdArg(id) ? id : MALFORMED;
  const restored = record.restoredAt !== undefined;
  // restoredAt が読めない控え（F1）は「戻した」と読まない。restored のまま扱うので、投稿の文書の欄は「あり」だけ
  // （hide を案内しない。hide はこの形で断るため）
  let state;
  if (!restored) state = "隠している";
  else if (readTime(record.restoredAt) === null) state = `隠しているか分からない（${RESTORED_AT_PROBLEM}）`;
  else state = `戻した（後始末が残っている・戻した日時: ${formatTime(record.restoredAt)}）`;
  let postText;
  if (post === null) postText = "無い";
  else if (restored) postText = "あり";
  // 戻す前は private のはず（show の「控えがあるのに、公開範囲が private でない」と同じ条件。欄が無い古い投稿も private でない）
  else if (post.visibility === "private") postText = "あり（公開範囲: private のまま）";
  else postText = "あり（⚠️ 公開範囲が private でない。hide を流し直す）";
  const latest = latestResult({ reports, record });
  return (
    `  - ${shownId}・${state}・隠した日時: ${formatTime(record.hiddenAt)}・` +
    `今の結果: ${latestResultText(latest)}・投稿の文書: ${postText}`
  );
}

/**
 * pending: 残りの一覧（読むだけ）。
 * @param {Object} deps PostAdminDeps（db・nowMs だけを使う）
 * @returns {Promise<{ lines: string[], exitCode: 0 }>}
 */
async function cmdPending(deps) {
  const { db, nowMs } = deps;
  const cmd = (rest) => `${COMMAND_PREFIX} ${rest}`;

  // 1. 読む（控え → 通報 → 控えごとの投稿の順。失敗は投げる。どこかで失敗したら、行は 1 つも出さない）
  const recordsSnap = await db.collection("moderationRecords").get();
  const reportsSnap = await db.collection("reports").select(...PENDING_REPORT_FIELDS).get();
  // 通報は ReportSnap（中身・作成時刻・更新時刻）で Core に渡す（結果の数え方に要る。作業 4.1a）
  const reports = reportsSnap.docs.map((doc) => ({ data: doc.data(), createTime: doc.createTime, updateTime: doc.updateTime }));
  /** 投稿 ID → その投稿への通報（今の結果を決めるのに、結果のある通報も要る） */
  const reportsByPost = new Map();
  for (const report of reports) {
    const { postId } = report.data;
    if (typeof postId !== "string") continue;
    if (!reportsByPost.has(postId)) reportsByPost.set(postId, []);
    reportsByPost.get(postId).push(report);
  }
  const records = recordsSnap.docs.map((doc) => ({ id: doc.id, record: doc.data() }));
  // 隠した日時の古い順（忘れているものほど上）。読めない日時は先頭。同じなら投稿 ID の順
  records.sort((a, b) => compareReadableFirst(a.record.hiddenAt, b.record.hiddenAt) || compareText(a.id, b.id));
  const entries = [];
  for (const { id, record } of records) {
    const postSnap = await db.collection("posts").doc(id).get();
    entries.push({ id, record, post: postSnap.exists ? postSnap.data() : null, reports: reportsByPost.get(id) ?? [] });
  }

  // 2. 隠している投稿（控えが残っているもの。戻した後の後始末が残っているものも入れる・要件 7.7）
  const lines = ["残りの一覧（読むだけ）"];
  lines.push(`隠している投稿（控えが残っているもの）: ${entries.length} 件`);
  for (const entry of entries) lines.push(pendingRecordLine(entry));

  // 3. 結果の無い通報（1 件 1 行・期限の早い順・要件 7.8）。結果の有無と期限は、1 件ずつ Core の deadlineOf で決める
  //    （null＝結果あり・0＝受け付けた時刻が読めない＝もう過ぎた扱いで先頭）。
  //    投稿 ID が無い・引数として渡せない形の通報は、件数だけ（結果の無いものだけ数える・2026-12-25 利用者の決定）
  const open = [];
  let malformedOpen = 0;
  for (const report of reports) {
    const deadline = deadlineOf([report]);
    if (deadline === null) continue;
    if (!isPostIdArg(report.data.postId)) malformedOpen += 1;
    else open.push({ report, deadline });
  }
  open.sort((a, b) => a.deadline - b.deadline || compareText(a.report.data.postId, b.report.data.postId));
  const now = nowMs();
  lines.push(`結果の無い通報: ${open.length} 件（期限の早い順）`);
  for (const { report, deadline } of open) {
    const deadlineText =
      deadline === 0 ? "受け付けた時刻が読めないので、もう過ぎたものとして扱う" : deadlineRestText(deadline, now);
    lines.push(`  - ${report.data.postId}・${reasonLabel(report.data.reason)}・期限: ${deadlineText}`);
  }
  lines.push(`投稿 ID が無い・形が合わない通報（結果の無いもの）: ${malformedOpen} 件`);
  if (malformedOpen > 0) lines.push("  コンソールで確かめて、結果の 2 項目を手で書く（手順書の 7 章）");

  // 4. 作った後に書き換えられた通報の件数（要確認 10 を段 3 で数える手段・2026-12-25 利用者の決定）
  const rewritten = reports.filter((report) => writtenAfterCreation(report)).length;
  lines.push(
    `作った後に書き換えられた通報: ${rewritten} 件（全部の通報のうち。review で結果を書いた通報も入る。` +
      "最初の review の前は 0 のはず）"
  );

  // 5. 次の 1 行の形（並べたものがあるときだけ）
  if (entries.length > 0 || open.length > 0) lines.push(`1 件ずつ見る（<postId> に上の投稿 ID を入れる）: ${cmd("show <postId>")}`);
  return { lines, exitCode: 0 };
}

// MARK: - 本体

/**
 * 本体。引数 → エミュレーターの環境変数 → loadDeps → コマンドの順に見る（要件 8.1〜8.3）。
 * env・loadDeps・commands は試験で差し替える。柵を通るまで loadDeps を呼ばない。
 * loadDeps とコマンドの失敗は、ここで受けて種類だけを出し、1 を返す（要件 8.7。試験から出力を見られるように）。
 * @param {string[]} argv
 * @param {{ env?: Record<string, string|undefined>, loadDeps?: () => Object,
 *   commands?: Record<string, (deps: Object, parsed: Object) => Promise<{ lines: string[], exitCode: 0|1 }>> }} [options]
 * @returns {Promise<0|1|2>} 終了コード
 */
async function main(argv, { env = process.env, loadDeps = loadProductionDeps, commands = COMMANDS } = {}) {
  const parsed = parseArgs(argv);
  if (!parsed.ok) {
    console.error(USAGE);
    return 2;
  }
  const emulatorEnv = findEmulatorEnv(env);
  if (emulatorEnv.length > 0) {
    // 値（ホストとポート）は出さず、名前だけ
    console.error(
      `❌ エミュレーターを指す環境変数があるので止めた（本番専用の道具。外してから流す）: ${emulatorEnv.join(" ")}`
    );
    return 1;
  }

  try {
    // 表に無いコマンドは、つなぐ前に止める（loadDeps を呼ばない）
    if (!Object.hasOwn(commands, parsed.command)) throw new PostAdminError("commandMissing");
    const deps = loadDeps();
    console.log(`🔌 接続先 Firebase プロジェクト: ${EXPECTED_PROJECT_ID}`);
    const { lines, exitCode } = await commands[parsed.command](deps, parsed);
    for (const line of lines) console.log(line);
    return exitCode;
  } catch (err) {
    console.error(`❌ 失敗しました: ${errorKind(err)}`);
    return 1;
  }
}

if (require.main === module) {
  // main は失敗を自分で受けるので、ここに来るのは main の外の失敗だけ（最後の網。出すのは同じく種類だけ）
  main(process.argv.slice(2)).then(
    (exitCode) => {
      process.exitCode = exitCode;
    },
    (err) => {
      console.error(`❌ 失敗しました: ${errorKind(err)}`);
      process.exitCode = 1;
    }
  );
}

module.exports = {
  REVIEW_RESULTS,
  VISIBILITIES,
  ABSENT,
  MALFORMED,
  ERROR_MESSAGES,
  COMMANDS,
  notBuiltYet,
  isPostIdArg,
  isUidArg,
  isConfirmWordArg,
  shown,
  isVisibility,
  isReviewResult,
  isShowableFileName,
  reasonLabel,
  formatJst,
  formatTime,
  parseArgs,
  loadProductionDeps,
  PostAdminError,
  errorKind,
  holdPhoto,
  restorePhoto,
  readAccountState,
  setAccountDisabled,
  recountPosts,
  cmdShow,
  cmdPosts,
  cmdStop,
  cmdUnstop,
  ORIGINAL_VISIBILITY_ABSENT,
  hideInTransaction,
  cmdHide,
  cmdTakedown,
  compareWithRecord,
  checkRestorable,
  restoreRefusalLines,
  cmdRestore,
  inspectDeletable,
  planDelete,
  cmdDelete,
  cmdReview,
  cmdPending,
  main,
};
