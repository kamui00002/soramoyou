#!/usr/bin/env node

/**
 * 投稿に付ける曲を、足す・公開する・取り下げる・一覧にするスクリプト ☁️⭐️
 * 設計は docs/design-music.md §2、使い方の手順書は docs/music-ops.md。
 *
 * ■ コマンド（リポジトリ直下で）
 *   node scripts/music-admin.js add <元の音源> --title "あさやけ" --mood calm --start 20 \
 *        [--id sora-011] [--suno-id <曲を作ったサービスでの曲の ID>] [--downloaded-at 2026-12-06] [--order 0] [--dry-run]
 *   node scripts/music-admin.js publish <ID>      公開する（isActive=true）
 *   node scripts/music-admin.js unpublish <ID>    取り下げる（isActive=false）
 *   node scripts/music-admin.js list              ID・曲名・気分・状態・登録日の一覧
 *
 * ■ add がやること（この順番）
 *   1. 引数・元の音源・控えの置き場所を確かめる
 *   2. ID を決める（--id が無ければ次の番号）。公開中の ID なら、ここで断る（音声を上げる前。上げてからだと、
 *      断ったのに公開中の曲の音が変わってしまう）
 *   3. ffmpeg で 30 秒を切り出し、フェード・音量そろえ・m4a への変換をする（一時フォルダ。終わったら消す）
 *   4. 出来たファイルの大きさと長さを確かめる。外れたら登録しない
 *   5. 公開中でないことをもう一度見て、Storage の music/{ID}.m4a に上げる → 6. Firestore の musicTracks/{ID} に下書き（isActive=false）で書く
 *   7. 両方を読み戻して比べる → 8. 手元の控え（CSV）に 1 行足す
 *   --dry-run は 4 まで行い、Storage・Firestore・控えのどれにも書かない（次の番号を決めるために一覧は読む）。
 *
 * ■ 控え（CSV）
 *   置き場所は環境変数 SORAMOYOU_MUSIC_LEDGER。無ければ ~/soramoyou-music/ledger.csv。
 *   ⚠️ Git の作業ツリーの中（祖先のどこかに .git がある場所。シンボリックリンクの先も見る）なら、何もせずに止める
 *      （公開リポジトリに、曲の出どころの控えを入れないため）。
 *
 * ■ メタデータ
 *   元の音源の文字のタグ（曲名・コメントなど）は、ffmpeg の既定の動きで引き継ぐ。落とすオプションは付けない
 *   （docs/plan-music.md §4 ★3）。ジャケットの絵だけは入れない（音声の 1 本だけを取り出す。絵を残すと ffmpeg が絵を動画として
 *   作り直そうとして失敗し、写して残すと大きさの上限に引っかかりうるため。2026-12-07 利用者の決定）。
 *
 * ■ 認証: Application Default Credentials（ADC）。鍵ファイルはリポジトリに置かない（scripts/soratomo-admin.js と同じ）。
 *   接続先は EXPECTED_PROJECT_ID（soramoyou-ios）と EXPECTED_BUCKET に固定している（ADC の既定に頼らない）。
 *   firebase-admin は functions/ の依存を借りる（functions で npm install 済みであること。NODE_PATH は要らない）。
 *   ⚠️ エミュレーターを指す環境変数（名前が _EMULATOR_HOST で終わるもの）が1つでもあれば、何もせずに止める
 *      （Firestore だけエミュレーター・Storage は本番、のような混ざり方を防ぐ）。
 *
 * ■ 作り（scripts/soratomo-admin.js と同じ）
 *   引数の解釈・番号・ffmpeg の引数・控えの行は純関数。処理は cmd*(deps, args) → { lines, exitCode } で、deps に db・バケット・
 *   音声の加工・時計・控えの場所を差し込む。firebase-admin は connectProduction の中でだけ読み込む。
 *
 * ■ テスト
 *   単体: node --test scripts/music-admin.test.js（firebase-admin も ffmpeg も使わない。本番には触れない）
 *   エミュレーター: scripts/music-admin.emulator.test.js の冒頭を参照（加工は差し替える）
 */

"use strict";

const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const util = require("node:util");
const { execFile } = require("node:child_process");
const { createRequire } = require("node:module");

// MARK: - 定数

/** 接続先として唯一許可する Firebase プロジェクト（.firebaserc が空のため、ここで固定する）。 */
const EXPECTED_PROJECT_ID = "soramoyou-ios";
/** 曲の音声を置くバケット（scripts/soratomo-admin.js と同じ。バケット名は秘密ではない）。 */
const EXPECTED_BUCKET = "soramoyou-ios.firebasestorage.app";
/** functions/ を起点にした require。firebase-admin はこれで読む（connectProduction の中でだけ）。 */
const functionsRequire = createRequire(path.join(__dirname, "..", "functions", "package.json"));

/** 曲の一覧のコレクション（firestore.rules の musicTracks）。 */
const TRACKS = "musicTracks";
/** 気分（iOS の Models/Mood.swift の rawValue と同じ 5 つ）。 */
const MOODS = Object.freeze(["calm", "uplifted", "wistful", "dignified", "dreamy"]);
/** 曲の ID の形（firestore.rules の isValidMusicTrackId・iOS・Android と同じ式）。 */
const TRACK_ID = /^[a-z0-9-]{1,64}$/;
/** 曲名の長さの上限（文字の数。UTF-16 の単位ではない）。 */
const MAX_TITLE_LENGTH = 40;

/** 切り出しの長さ（秒）。 */
const CLIP_SEC = 30;
/** 出来たファイルの長さの許す幅（秒）。下を見るのは、--start が後ろすぎると終わりのフェードの前で音が切れるため。 */
const MIN_CLIP_SEC = 29.9;
const MAX_CLIP_SEC = 30.1;
/** 出来たファイルの大きさの上限（バイト）。 */
const MAX_CLIP_BYTES = 600_000;

const AUDIO_CONTENT_TYPE = "audio/mp4";
const AUDIO_CACHE_CONTROL = "public, max-age=31536000";

/** 控えの CSV の見出し（1 行の項目の並びと同じ）。 */
const LEDGER_HEADER = "trackId,title,mood,元ファイル名,sunoId,downloadedAt,登録した日時";

const USAGE = [
  "使い方: node scripts/music-admin.js <コマンド> ...",
  '  add <元の音源> --title "曲名" --mood calm|uplifted|wistful|dignified|dreamy --start <秒>',
  "      [--id sora-011] [--suno-id <ID>] [--downloaded-at YYYY-MM-DD] [--order <整数>] [--dry-run]",
  "  publish <ID>",
  "  unpublish <ID>",
  "  list",
].join("\n");

/** 自前のエラー。文言は固定か、利用者が自分で打った値だけを含むので、そのまま画面に出してよい。 */
class MusicAdminError extends Error {}

// MARK: - 引数の解釈

/** 制御文字・改行・文字化けの名残り（置換文字）を含むか。曲名と控えの値に混ぜない。 */
const UNPRINTABLE = /[\p{Cc}\p{Zl}\p{Zp}\u{FFFD}]/u;

/**
 * 曲の ID として正しい形か。
 * @param {unknown} value
 * @returns {boolean}
 */
function isTrackId(value) {
  return typeof value === "string" && TRACK_ID.test(value);
}

/** 実在する日付の YYYY-MM-DD か（2026-02-30 のような日は通さない）。 */
function isCalendarDate(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().startsWith(value);
}

/** add のオプション（値はすべて文字列で受けて、parseAdd で確かめる）。 */
const ADD_OPTIONS = Object.freeze({
  title: { type: "string" },
  mood: { type: "string" },
  start: { type: "string" },
  id: { type: "string" },
  "suno-id": { type: "string" },
  "downloaded-at": { type: "string" },
  order: { type: "string" },
  "dry-run": { type: "boolean" },
});

/** add の引数を確かめる。だめなら、最初に見つけた理由を返す。 */
function parseAdd(values, positionals) {
  const fail = (reason) => ({ ok: false, reason });
  if (positionals.length !== 1 || positionals[0] === "") return fail("元の音源のファイルを 1 つだけ指定する");

  const title = (values.title ?? "").trim();
  const titleLength = [...title].length;
  if (titleLength < 1 || titleLength > MAX_TITLE_LENGTH) return fail(`--title は 1〜${MAX_TITLE_LENGTH} 字`);
  if (UNPRINTABLE.test(title)) return fail("--title に改行か制御文字が入っている");

  if (!MOODS.includes(values.mood)) return fail(`--mood は ${MOODS.join(" / ")} のどれか`);
  if (!/^\d+(\.\d+)?$/.test(values.start ?? "")) return fail("--start は 0 以上の秒数（例 20 か 20.5）");
  if (values.id !== undefined && !isTrackId(values.id)) return fail("--id は小文字の英数字とハイフンの 1〜64 字（例 sora-011）");

  const sunoId = values["suno-id"] ?? "";
  if (UNPRINTABLE.test(sunoId)) return fail("--suno-id に改行か制御文字が入っている");
  const downloadedAt = values["downloaded-at"] ?? "";
  if (downloadedAt !== "" && !isCalendarDate(downloadedAt)) return fail("--downloaded-at は YYYY-MM-DD の日付");
  // iOS は order を整数（Int）で読む（設計書 §3.1）。小数を書くと、その曲が読み飛ばされる
  const order = values.order ?? "0";
  if (!/^-?\d{1,6}$/.test(order)) return fail("--order は整数（負の数は --order=-1 の形で書く）");

  return {
    ok: true,
    command: "add",
    source: positionals[0],
    title,
    mood: values.mood,
    start: Number(values.start),
    trackId: values.id ?? null,
    sunoId,
    downloadedAt,
    order: Number(order) || 0, // "-0" を 0 にそろえる
    dryRun: values["dry-run"] === true,
  };
}

/**
 * コマンドラインの引数を読む。足りない・余る・形の違う引数は、何も読み書きする前に { ok: false } で止める。
 * @param {string[]} argv process.argv.slice(2)
 * @returns {{ ok: false, reason?: string } | ({ ok: true, command: string } & Object)}
 */
function parseArgs(argv) {
  const [command, ...rest] = argv;
  switch (command) {
    case "add": {
      let parsed;
      try {
        parsed = util.parseArgs({ args: rest, options: ADD_OPTIONS, allowPositionals: true });
      } catch (_err) {
        return { ok: false, reason: "知らないオプションか、値の無いオプションがある" };
      }
      return parseAdd(parsed.values, parsed.positionals);
    }
    case "publish":
    case "unpublish":
      if (rest.length !== 1 || !isTrackId(rest[0])) return { ok: false, reason: "曲の ID を 1 つだけ指定する（例 sora-011）" };
      return { ok: true, command, trackId: rest[0] };
    case "list":
      return rest.length === 0 ? { ok: true, command } : { ok: false };
    default:
      return { ok: false };
  }
}

// MARK: - 番号

/**
 * 次の曲の ID を決める。今ある sora-NNN のいちばん大きい番号の次（3 桁。999 の次は sora-1000）。
 * 途中の飛び番は埋めない: 昔その番号だった曲が、投稿や PostHog の集計に残っているかもしれないため。
 * @param {string[]} existingIds 今の一覧の ID（sora-NNN の形でないものは数えない）
 * @returns {string}
 */
function nextTrackId(existingIds) {
  let max = 0;
  for (const id of existingIds) {
    const match = /^sora-(\d{3,4})$/.exec(id);
    if (match) max = Math.max(max, Number(match[1]));
  }
  return `sora-${String(max + 1).padStart(3, "0")}`;
}

// MARK: - 音声の加工（ffmpeg）

/**
 * ffmpeg の引数を組み立てる。
 * - ⚠️ -ss と -t は **-i より前**に置く（入力の側）。後ろに置くと、フェードの時刻が元の曲の頭から数えられて、途中から無音になる
 * - ⚠️ メタデータを落とすオプション（-map_metadata -1 の類）を足さない（ファイルの頭の「メタデータ」）
 * - -map 0:a:0 は音声の 1 本だけを取り出す（ジャケットの絵つきの MP3 で失敗しないように）
 * - -ar 48000 は、loudnorm が内部で上げたサンプリング周波数を戻す。無いと 96kHz の AAC になる
 * （どれも 2026-12-07 に ffmpeg 8.1 とサイン波で実測）
 * @param {{ input: string, output: string, start: number }} args
 * @returns {string[]}
 */
function ffmpegArgs({ input, output, start }) {
  return [
    "-nostdin", "-v", "error", "-y",
    "-ss", String(start), "-t", String(CLIP_SEC),
    "-i", input,
    "-map", "0:a:0",
    "-af", "afade=t=in:d=0.5,afade=t=out:st=28.5:d=1.5,loudnorm=I=-16:TP=-1.5:LRA=11",
    "-c:a", "aac", "-b:a", "128k", "-ac", "2", "-ar", "48000",
    "-movflags", "+faststart",
    output,
  ];
}

/** 音声の長さ（秒）だけを出す ffprobe の引数。音声が入っていなければ、何も出ない。 */
function ffprobeArgs(file) {
  return ["-v", "error", "-select_streams", "a:0", "-show_entries", "stream=duration", "-of", "default=nw=1:nk=1", file];
}

/**
 * 外の道具（ffmpeg・ffprobe）を 1 回動かして、標準出力を返す。
 * @param {string} tool
 * @param {string[]} args
 * @returns {Promise<string>}
 */
async function runTool(tool, args) {
  try {
    return (await util.promisify(execFile)(tool, args)).stdout;
  } catch (err) {
    if (err.code === "ENOENT") throw new MusicAdminError(`${tool} が見つからない。Mac なら brew install ffmpeg で入れる`);
    throw new MusicAdminError(`${tool} が失敗した（終了コード ${err.code ?? err.signal}）。元の音源が音声のファイルかを確かめる`);
  }
}

/**
 * 元の音源から、30 秒の切り出しを作る。一時フォルダに書き、中身を読んでから消す。
 * @param {{ source: string, start: number }} args source は絶対パス（「-」や「http:」で始まる名前を、ffmpeg に別の意味で読ませない）
 * @param {(tool: string, args: string[]) => Promise<string>} [run] テストで差し替える
 * @returns {Promise<{ data: Buffer, durationSec: number }>} 長さが読めなければ NaN
 */
async function makeClip({ source, start }, run = runTool) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "music-admin-"));
  try {
    const output = path.join(dir, "clip.m4a");
    await run("ffmpeg", ffmpegArgs({ input: source, output, start }));
    const durationSec = Number.parseFloat(await run("ffprobe", ffprobeArgs(output)));
    return { data: fs.readFileSync(output), durationSec };
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

/**
 * 出来たファイルを登録してよいか確かめる。だめなら投げる。
 * ffmpeg は、--start が曲の終わりより後ろでも成功（終了コード 0）で空のファイルを作るので、長さの下の端と NaN もここで止める。
 * @param {{ data: Buffer, durationSec: number }} clip
 */
function assertClip({ data, durationSec }) {
  if (data.length > MAX_CLIP_BYTES) {
    throw new MusicAdminError(`出来たファイルが ${data.length} バイトで、上限の ${MAX_CLIP_BYTES} を超える。登録していない`);
  }
  // NaN との比較はいつも false なので、「範囲の中なら通す」の形で書く
  if (!(durationSec >= MIN_CLIP_SEC)) {
    throw new MusicAdminError(`--start の位置から ${CLIP_SEC} 秒ぶんの音が無い。--start を小さくする。登録していない`);
  }
  if (!(durationSec <= MAX_CLIP_SEC)) {
    throw new MusicAdminError(`出来た音声が ${durationSec} 秒で、上限の ${MAX_CLIP_SEC} 秒を超える。登録していない`);
  }
}

// MARK: - 手元の控え（CSV）

/**
 * 控えの置き場所。
 * @param {Record<string, string|undefined>} env
 * @returns {string}
 */
function ledgerPathOf(env) {
  return path.resolve(env.SORAMOYOU_MUSIC_LEDGER || path.join(os.homedir(), "soramoyou-music", "ledger.csv"));
}

/**
 * Git の作業ツリーの中のパスか（祖先のどこかに .git がある。worktree の .git はファイル）。
 * まだ無いファイルでもよい（いちばん近い、在る祖先から見る）。シンボリックリンクはたどった先で見る。
 * @param {string} file
 * @returns {boolean}
 */
function isInsideGitTree(file) {
  let existing = path.resolve(file);
  while (!fs.existsSync(existing)) existing = path.dirname(existing);
  for (let dir = fs.realpathSync(existing); ; dir = path.dirname(dir)) {
    if (fs.existsSync(path.join(dir, ".git"))) return true;
    if (path.dirname(dir) === dir) return false;
  }
}

/** ミリ秒を、日本時間の ISO 8601（秒まで）にする。例 2026-12-07T09:00:00+09:00 */
function jstIso(ms) {
  return `${new Date(ms + 9 * 60 * 60 * 1000).toISOString().slice(0, 19)}+09:00`;
}

/**
 * 控えの 1 行（LEDGER_HEADER と同じ並び。改行なし）。カンマか引用符を含む値は、CSV の決まりで引用符に包む。
 * @param {{ trackId: string, title: string, mood: string, sourceName: string, sunoId: string, downloadedAt: string, registeredAtMs: number }} entry
 * @returns {string}
 */
function ledgerLine(entry) {
  return [entry.trackId, entry.title, entry.mood, entry.sourceName, entry.sunoId, entry.downloadedAt, jstIso(entry.registeredAtMs)]
    .map((value) => (/[",\r\n]/.test(value) ? `"${value.replaceAll('"', '""')}"` : value))
    .join(",");
}

/** 控えに書けることを先に確かめる（無ければ見出しだけのファイルを作る）。本番に書いた後で、控えだけ失敗するのを減らす。 */
function prepareLedger(file) {
  try {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    if (!fs.existsSync(file)) fs.writeFileSync(file, `${LEDGER_HEADER}\n`);
    fs.accessSync(file, fs.constants.R_OK | fs.constants.W_OK);
  } catch (err) {
    throw new MusicAdminError(`控えに書けない（${err.code}）。登録していない: ${file}`);
  }
}

/** 控えに 1 行足す。手で直して最後の改行が無くなっていても、前の行とつながらないようにする。 */
function appendLedger(file, line) {
  const current = fs.readFileSync(file, "utf8");
  fs.appendFileSync(file, `${current === "" || current.endsWith("\n") ? "" : "\n"}${line}\n`);
}

// MARK: - Storage と Firestore

/** 曲の音声の Storage のパス。 */
function storagePathOf(trackId) {
  return `music/${trackId}.m4a`;
}

/**
 * その ID に書いてよいか確かめる。だめなら投げる。
 * - 公開中の曲には書かない（音の差し替えは、新しい ID で足して古い方を取り下げる）
 * - 番号を自動で振った曲（mustBeNew）は、まだ無い ID にだけ書く
 */
function assertWritable(snap, { mustBeNew }) {
  if (!snap.exists) return;
  if (mustBeNew) throw new MusicAdminError(`${snap.id} は、ほかの登録で使われた。もう一度実行する`);
  if (snap.get("isActive") === true) {
    throw new MusicAdminError(`${snap.id} は公開中なので上書きしない。新しい ID で足して、古い方を unpublish する`);
  }
}

/** 音声を上げる。ダウンロードのトークンは付けない（アプリは SDK でバイト列を読む。設計書 §0）。 */
async function uploadClip(bucket, storagePath, data) {
  await bucket.file(storagePath).save(data, {
    resumable: false,
    metadata: { contentType: AUDIO_CONTENT_TYPE, cacheControl: AUDIO_CACHE_CONTROL },
  });
}

/**
 * musicTracks に書く。addedAt は新しい曲のときだけ入れ、上書きでは前の値を残す（「新着」の印が付き直さないように）。
 * 書いてよい ID かは、トランザクションの中でも見る（確かめてから書くまでの間に変わっても、一覧を壊さない）。
 * @returns {Promise<boolean>} 上書きだったか
 */
async function writeTrack({ db, serverTimestamp }, fields, rule) {
  const ref = db.collection(TRACKS).doc(fields.trackId);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    assertWritable(snap, rule);
    if (snap.exists) tx.update(ref, fields);
    else tx.create(ref, { ...fields, addedAt: serverTimestamp() });
    return snap.exists;
  });
}

/** 音声のファイルの情報。無ければ null。 */
async function clipMetadata(bucket, storagePath) {
  try {
    return (await bucket.file(storagePath).getMetadata())[0];
  } catch (err) {
    if (err && err.code === 404) return null;
    throw err;
  }
}

/** 書いたものを読み戻して、違っていた項目の名前を並べる（空なら一致）。 */
async function findMismatches({ db, bucket }, fields) {
  const snap = await db.collection(TRACKS).doc(fields.trackId).get();
  const mismatches = Object.keys(fields).filter((key) => snap.get(key) !== fields[key]);
  if (typeof snap.get("addedAt")?.toMillis !== "function") mismatches.push("addedAt");

  const meta = await clipMetadata(bucket, fields.storagePath);
  if (Number(meta?.size) !== fields.bytes) mismatches.push("Storage の大きさ");
  if (meta?.contentType !== AUDIO_CONTENT_TYPE) mismatches.push("Storage の contentType");
  if (meta?.cacheControl !== AUDIO_CACHE_CONTROL) mismatches.push("Storage の cacheControl");
  return mismatches;
}

// MARK: - コマンド

/**
 * @typedef {Object} Deps
 * @property {FirebaseFirestore.Firestore} db
 * @property {Object} bucket Storage のバケット（firebase-admin の Bucket）
 * @property {(args: { source: string, start: number }) => Promise<{ data: Buffer, durationSec: number }>} makeClip
 * @property {() => unknown} serverTimestamp FieldValue.serverTimestamp
 * @property {() => number} nowMs
 * @property {string} ledgerPath
 */

/** 元の音源がふつうのファイルなら、絶対パスを返す。 */
function resolveSource(source) {
  const file = path.resolve(source);
  if (!fs.statSync(file, { throwIfNoEntry: false })?.isFile()) throw new MusicAdminError("元の音源のファイルが見つからない");
  return file;
}

/** add: 曲を下書きで登録する（順番はファイルの頭の「add がやること」）。 */
async function cmdAdd(deps, args) {
  const source = resolveSource(args.source);
  if (isInsideGitTree(deps.ledgerPath)) {
    throw new MusicAdminError("控えの置き場所が Git の作業ツリーの中にある。SORAMOYOU_MUSIC_LEDGER でリポジトリの外を指す");
  }

  const tracks = deps.db.collection(TRACKS);
  const trackId = args.trackId ?? nextTrackId((await tracks.get()).docs.map((doc) => doc.id));
  const rule = { mustBeNew: args.trackId === null };
  assertWritable(await tracks.doc(trackId).get(), rule);

  const clip = await deps.makeClip({ source, start: args.start });
  assertClip(clip);
  const fields = {
    trackId,
    title: args.title,
    mood: args.mood,
    durationSec: Math.min(CLIP_SEC, Math.round(clip.durationSec * 100) / 100),
    storagePath: storagePathOf(trackId),
    bytes: clip.data.length,
    order: args.order,
    isActive: false,
  };
  const summary = `${trackId}「${args.title}」 ${args.mood}・${fields.durationSec} 秒・${fields.bytes} バイト`;
  if (args.dryRun) return { lines: [summary, "--dry-run: Storage・Firestore・控えのどれにも書いていない"], exitCode: 0 };

  prepareLedger(deps.ledgerPath);
  // 加工の数秒の間に公開された曲の音を差し替えないよう、上げる直前にもう一度見る
  assertWritable(await tracks.doc(trackId).get(), rule);
  await uploadClip(deps.bucket, fields.storagePath, clip.data);
  const overwritten = await writeTrack(deps, fields, rule);
  const mismatches = await findMismatches(deps, fields);
  if (mismatches.length > 0) {
    throw new MusicAdminError(`読み戻した値が、書いたものと違う: ${mismatches.join("・")}。--id ${trackId} を付けてやり直す`);
  }

  const line = ledgerLine({ ...args, trackId, sourceName: path.basename(source), registeredAtMs: deps.nowMs() });
  try {
    appendLedger(deps.ledgerPath, line);
  } catch (err) {
    throw new MusicAdminError(`${trackId} の登録は済んだが、控えに書けなかった（${err.code}）。次の 1 行を手で足す:\n${line}`);
  }
  return {
    lines: [
      summary,
      overwritten ? "✅ 前の下書きを上書きした（登録日はそのまま）" : "✅ 下書きで登録した（まだ公開していない）",
      `控え: ${deps.ledgerPath}`,
      `聴いて確かめてから公開する: node scripts/music-admin.js publish ${trackId}`,
    ],
    exitCode: 0,
  };
}

/** 公開する前に、音声が Storage に在り、大きさが一覧の bytes と同じかを見る（違うと、アプリは曲を捨てて鳴らさない）。 */
async function assertPlayable(bucket, snap) {
  const meta = await clipMetadata(bucket, storagePathOf(snap.id));
  if (!meta) throw new MusicAdminError(`${snap.id} の音声が Storage に無い。add --id ${snap.id} でやり直す。公開していない`);
  if (Number(meta.size) !== snap.get("bytes")) {
    throw new MusicAdminError(`${snap.id} の音声の大きさが一覧と違う。add --id ${snap.id} でやり直す。公開していない`);
  }
}

/** publish・unpublish: isActive だけを書き換えて、読み戻す。 */
async function cmdSetActive(deps, { command, trackId }) {
  const isActive = command === "publish";
  const ref = deps.db.collection(TRACKS).doc(trackId);
  const snap = await ref.get();
  if (!snap.exists) throw new MusicAdminError(`${trackId} という曲は無い。list で ID を確かめる`);
  if (isActive) await assertPlayable(deps.bucket, snap);

  await ref.update({ isActive });
  if ((await ref.get()).get("isActive") !== isActive) throw new MusicAdminError("読み戻した状態が、書いたものと違う");
  return {
    lines: [`✅ ${trackId}「${snap.get("title")}」を${isActive ? "公開した" : "取り下げた"}`],
    exitCode: 0,
  };
}

/** list: ID の順に並べる。下書きと取り下げは、どちらも isActive=false なので見分けられない。 */
async function cmdList(deps) {
  const { docs } = await deps.db.collection(TRACKS).get();
  const sorted = [...docs].sort((a, b) => a.id.localeCompare(b.id, "en", { numeric: true }));
  const lines = sorted.map((doc) => {
    const addedAt = doc.get("addedAt");
    const added = typeof addedAt?.toMillis === "function" ? jstIso(addedAt.toMillis()).slice(0, 10) : "（登録日なし）";
    const state = doc.get("isActive") === true ? "公開中" : "非公開";
    return [doc.id, doc.get("title") ?? "（曲名なし）", doc.get("mood") ?? "（気分なし）", state, added].join("\t");
  });
  const active = docs.filter((doc) => doc.get("isActive") === true).length;
  return { lines: [...lines, `全 ${docs.length} 曲・公開中 ${active} 曲（非公開＝下書きか、取り下げた曲）`], exitCode: 0 };
}

/** コマンド名 → 処理。 */
const COMMANDS = Object.freeze({ add: cmdAdd, publish: cmdSetActive, unpublish: cmdSetActive, list: cmdList });

/**
 * 解釈済みの引数で、コマンドを1つ実行する。
 * @param {Deps} deps
 * @param {{ ok: true, command: string }} parsed
 * @returns {Promise<{ lines: string[], exitCode: number }>}
 */
function run(deps, parsed) {
  return COMMANDS[parsed.command](deps, parsed);
}

// MARK: - 本体

/**
 * エミュレーターを指す環境変数（名前が _EMULATOR_HOST で終わり、値が空でないもの）の名前を並べる
 * （scripts/soratomo-admin.js の findEmulatorEnv と同じ）。
 * @param {Record<string, string|undefined>} env
 * @returns {string[]} 名前の昇順
 */
function findEmulatorEnv(env) {
  return Object.keys(env)
    .filter((name) => name.endsWith("_EMULATOR_HOST") && env[name])
    .sort();
}

/** 本番につなぐ。firebase-admin はここでだけ読み込む。 */
function connectProduction() {
  const { initializeApp, applicationDefault } = functionsRequire("firebase-admin/app");
  const { getFirestore, FieldValue } = functionsRequire("firebase-admin/firestore");
  const { getStorage } = functionsRequire("firebase-admin/storage");
  const app = initializeApp({ credential: applicationDefault(), projectId: EXPECTED_PROJECT_ID });
  return {
    db: getFirestore(app),
    bucket: getStorage(app).bucket(EXPECTED_BUCKET),
    serverTimestamp: () => FieldValue.serverTimestamp(),
  };
}

/**
 * 本体。
 * @param {string[]} argv
 * @param {{ env?: Record<string, string|undefined>, connect?: () => Object }} [options] テストでだけ差し替える（本番につながない）
 */
async function main(argv, { env = process.env, connect = connectProduction } = {}) {
  const parsed = parseArgs(argv);
  if (!parsed.ok) {
    if (parsed.reason) console.error(`❌ ${parsed.reason}`);
    console.error(USAGE);
    process.exitCode = 2;
    return;
  }
  const emulatorEnv = findEmulatorEnv(env);
  if (emulatorEnv.length > 0) {
    // 値（ホストとポート）は出さず、名前だけ
    console.error(`❌ エミュレーターを指す環境変数があるので止めた（本番専用のスクリプト。外してから実行する）: ${emulatorEnv.join(" ")}`);
    process.exitCode = 1;
    return;
  }

  const deps = { ...connect(), makeClip, nowMs: Date.now, ledgerPath: ledgerPathOf(env) };
  console.log(`🔌 接続先 Firebase プロジェクト: ${EXPECTED_PROJECT_ID}`);
  const { lines, exitCode } = await run(deps, parsed);
  for (const line of lines) console.log(line);
  process.exitCode = exitCode;
}

/**
 * 失敗を、出してよい理由にする。自前のエラー（MusicAdminError）は本文を、それ以外は code（無ければ名前）だけを返す
 * （本文に資格情報のパスなどが入りうるため）。
 * @param {unknown} err
 * @returns {string}
 */
function describeError(err) {
  if (err instanceof MusicAdminError) return err.message;
  return String((err && (err.code || err.name)) || "不明なエラー");
}

if (require.main === module) {
  main(process.argv.slice(2)).catch((err) => {
    console.error(`❌ 失敗しました: ${describeError(err)}`);
    process.exitCode = 1;
  });
}

module.exports = {
  EXPECTED_PROJECT_ID,
  EXPECTED_BUCKET,
  MOODS,
  MAX_CLIP_BYTES,
  LEDGER_HEADER,
  MusicAdminError,
  isTrackId,
  parseArgs,
  nextTrackId,
  ffmpegArgs,
  makeClip,
  assertClip,
  ledgerPathOf,
  isInsideGitTree,
  ledgerLine,
  appendLedger,
  run,
  findEmulatorEnv,
  main,
  describeError,
};
