#!/usr/bin/env node

/**
 * 通報された投稿にすぐ対応する運営の道具 ⭐️☁️
 * spec: .kiro/specs/post-moderation/（design.md の「コマンド」「post-admin」「守る境界」・tasks.md の 3〜8）
 *
 * ■ 今あるもの: 引数の解釈・本番へつなぐ前の柵・接続（作業 3.1）と、出力とエラーの決まり（作業 3.2）。
 *   コマンドの処理（cmd*）は作業 4〜8 で 1 つずつ足す。まだ作っていないコマンドは、deps に触れず、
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
// 投稿 ID の形は、通報の知らせと同じものを使う（作業 2.5 で export を足した）。理由の表示名も同じ表を使う
const { POST_ID_PATTERN, REPORT_REASON_LABELS } = require("../functions/reportDiscord");
const { createPostPhotoGateway } = require("./postModerationStorage");
// 「読める時刻」の判定は Core と同じものを使う（今の結果・期限の判定と食い違わないため。作業 3.2・利用者の決定）
const { readTime, millisOf } = require("./postModerationCore");

// MARK: - 定数

/** 結果の 3 種類（要件 7.2）。soratomo-admin.js の REVIEW_RESULTS は 2 種類なので借りない */
const REVIEW_RESULTS = Object.freeze(["no_violation", "violation", "hold"]);

/** 合言葉の形（postModerationCore.confirmWord が作る 16 進の小文字 8 桁） */
const CONFIRM_WORD_PATTERN = /^[0-9a-f]{8}$/;

/** 公開範囲の 3 種類（投稿の文書の visibility） */
const VISIBILITIES = Object.freeze(["public", "followers", "private"]);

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
  show: notBuiltYet,
  takedown: notBuiltYet,
  hide: notBuiltYet,
  stop: notBuiltYet,
  restore: notBuiltYet,
  unstop: notBuiltYet,
  posts: notBuiltYet,
  delete: notBuiltYet,
  review: notBuiltYet,
  pending: notBuiltYet,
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
  main,
};
