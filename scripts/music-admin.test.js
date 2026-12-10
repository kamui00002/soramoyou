//
// music-admin.js の単体テスト（node:test・firebase-admin も ffmpeg も使わない）☁️⭐️
//
// 実行: node --test scripts/music-admin.test.js
//
// 引数の検証・番号の決め方・ffmpeg の引数・出来たファイルの検査・控えの行・何も書かずに止まる場合を確かめる（本番には触れない）。
// 一通りの流れ（add → list → publish → unpublish）が本物の Firestore と Storage の口で動くかは music-admin.emulator.test.js。
// 音声は、長さだけを合わせた偽のバイト列を使う（本物の曲のファイルは使わない）。
// ファイルはすべて OS の一時ディレクトリに作り、終わったら消す（リポジトリの中には何も作らない）。
// ⚠️ package.json の test に登録してある（functions で npm test）。
//
// ■ 陽性対照（2026-12-08・一時フォルダの写しを壊して実施。壊していない写しは赤 0）。かっこは赤になった本数（単体／エミュレーター）
//   --dry-run の分かれ道を消す（1／1）・公開中の判定を常に通す（3／1）
//   書いてよい ID かの確かめを 1 か所だけ消す: 加工の前（1／0）・音声を上げる直前（2／0）・トランザクションの中（1／0）
//   エミュレーターの柵を消す（1／0）・-map_metadata -1 を足す（1／0）・-ss と -t を -i の後ろに置く（1／0）
//   長さの下の端を見ない（1／0）・大きさの上限を見ない（2／0）・控えの置き場所を見ない（1／0）
//   上書きで addedAt を入れ直す（0／1）・cacheControl を付けない（3／7）・登録した直後から公開する（0／4）
//

"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const music = require("./music-admin");

// MARK: - 下ごしらえ

const NOW = Date.parse("2026-12-07T15:30:00Z"); // 日本時間では 12 月 8 日 0:30
/** ちょうど良い切り出し（30 秒・480,000 バイト）。 */
const GOOD_CLIP = Object.freeze({ data: Buffer.alloc(480_000, 1), durationSec: 30 });

let base;
let source;
test.before(() => {
  base = fs.mkdtempSync(path.join(os.tmpdir(), "music-admin-test-"));
  source = path.join(base, "original.wav");
  fs.writeFileSync(source, "偽の音源");
});
test.after(() => {
  fs.rmSync(base, { recursive: true, force: true });
});

/** 使い捨ての控えのパス（まだ作らない）。 */
let ledgerCount = 0;
function freshLedger() {
  ledgerCount += 1;
  return path.join(base, `ledger-${ledgerCount}`, "ledger.csv");
}

/**
 * 偽の db とバケット。docs は ID → 中身、files は Storage のパス → 情報。書き込みを writes に順番どおり残す。
 * 使う口だけを持つ（それ以外を呼べば落ちる）。
 */
function fakeCloud({ docs = {}, files = {} } = {}) {
  const writes = [];
  const snapOf = (id) => ({ id, exists: id in docs, get: (key) => docs[id]?.[key] });
  const write = (kind, id, value) => {
    writes.push(`${kind} ${id}`);
    docs[id] = { ...docs[id], ...value };
  };
  const refOf = (id) => ({ id, get: async () => snapOf(id), update: async (value) => write("update", id, value) });
  return {
    docs,
    files,
    writes,
    db: {
      collection(name) {
        assert.equal(name, "musicTracks");
        return { doc: refOf, get: async () => ({ docs: Object.keys(docs).map(snapOf) }) };
      },
      runTransaction: (body) =>
        body({
          get: (ref) => ref.get(),
          create: (ref, value) => write("create", ref.id, value),
          update: (ref, value) => write("update", ref.id, value),
        }),
    },
    bucket: {
      file: (name) => ({
        async save(data, { metadata }) {
          writes.push(`save ${name}`);
          files[name] = { size: String(data.length), ...metadata };
        },
        async getMetadata() {
          if (!files[name]) throw Object.assign(new Error("No such object"), { code: 404 });
          return [files[name]];
        },
      }),
    },
  };
}

function depsOf(cloud, overrides = {}) {
  return {
    db: cloud.db,
    bucket: cloud.bucket,
    makeClip: async () => GOOD_CLIP,
    serverTimestamp: () => ({ toMillis: () => NOW }),
    nowMs: () => NOW,
    ledgerPath: freshLedger(),
    ...overrides,
  };
}

/** 引数を本物の parseArgs に通してから実行する。 */
function runArgs(deps, argv) {
  const parsed = music.parseArgs(argv);
  assert.equal(parsed.ok, true, `引数が通らない: ${parsed.reason}`);
  return music.run(deps, parsed);
}

const addArgs = (...extra) => ["add", source, "--title", "あさやけ", "--mood", "calm", "--start", "20", ...extra];
const activeTrack = () => ({ trackId: "sora-001", title: "公開中の曲", mood: "calm", bytes: 480_000, isActive: true });

// MARK: - parseArgs

test("parseArgs: add は、省いた項目に既定の値を入れる", () => {
  assert.deepEqual(music.parseArgs(["add", "a.wav", "--title", " あさやけ ", "--mood", "calm", "--start", "20"]), {
    ok: true,
    command: "add",
    source: "a.wav",
    title: "あさやけ",
    mood: "calm",
    start: 20,
    trackId: null,
    sunoId: "",
    downloadedAt: "",
    order: 0,
    dryRun: false,
  });
});

test("parseArgs: add は、全部の項目を読む", () => {
  const parsed = music.parseArgs([
    ...["add", "--dry-run", "--id", "sora-011", "--suno-id", "dummy-id", "--downloaded-at", "2026-12-06"],
    ...["--order=-5", "--title", "よる", "--mood", "dreamy", "--start", "0.5", "b.mp3"],
  ]);
  assert.deepEqual(parsed, {
    ok: true,
    command: "add",
    source: "b.mp3",
    title: "よる",
    mood: "dreamy",
    start: 0.5,
    trackId: "sora-011",
    sunoId: "dummy-id",
    downloadedAt: "2026-12-06",
    order: -5,
    dryRun: true,
  });
});

/** 正しい add の引数のうち、1 つだけを差し替える（value が null なら外す）。 */
function addWith(name, value) {
  const options = { title: "あさやけ", mood: "calm", start: "20", [name]: value };
  return ["add", "a.wav", ...Object.entries(options).flatMap(([k, v]) => (v === null ? [] : [`--${k}=${v}`]))];
}

test("parseArgs: 気分は 5 つとも通り、それ以外と省略は断る", () => {
  for (const mood of ["calm", "uplifted", "wistful", "dignified", "dreamy"]) assert.equal(music.parseArgs(addWith("mood", mood)).ok, true, mood);
  for (const mood of ["happy", "Calm", "", null]) assert.match(music.parseArgs(addWith("mood", mood)).reason, /--mood/, String(mood));
});

test("parseArgs: 曲名は 1〜40 字（絵文字も 1 字と数える）。空・41 字・改行入り・省略は断る", () => {
  for (const title of ["あ", "あ".repeat(40), "🌅".repeat(40)]) assert.equal(music.parseArgs(addWith("title", title)).ok, true, title);
  for (const title of ["", "　", "あ".repeat(41), "あさ\nやけ", null]) {
    assert.match(music.parseArgs(addWith("title", title)).reason, /--title/, JSON.stringify(title));
  }
});

test("parseArgs: 始まりは 0 以上の秒数。負・文字・空・省略は断る", () => {
  for (const start of ["0", "20", "20.5"]) assert.equal(music.parseArgs(addWith("start", start)).start, Number(start));
  for (const start of ["-1", "abc", "1:20", "", "1e3", "Infinity", null]) {
    assert.match(music.parseArgs(addWith("start", start)).reason, /--start/, String(start));
  }
});

test("parseArgs: ID は rules と同じ形（小文字の英数字とハイフンの 1〜64 字）", () => {
  for (const id of ["a", "sora-011", "a".repeat(64)]) assert.equal(music.parseArgs(addWith("id", id)).trackId, id);
  for (const id of ["", "Sora-011", "sora_011", "a".repeat(65), "../x", "sora-011\n"]) {
    assert.match(music.parseArgs(addWith("id", id)).reason, /--id/, JSON.stringify(id));
  }
});

test("isTrackId の式が、firestore.rules の isValidMusicTrackId の式と同じ", () => {
  const rules = fs.readFileSync(path.join(__dirname, "..", "firestore.rules"), "utf8");
  const pattern = /function isValidMusicTrackId[\s\S]*?matches\('([^']+)'\)/.exec(rules)?.[1];
  const script = fs.readFileSync(path.join(__dirname, "music-admin.js"), "utf8");
  assert.ok(pattern, "firestore.rules に isValidMusicTrackId の式が見つからない");
  assert.ok(script.includes(`const TRACK_ID = /^${pattern}$/;`), `スクリプトの式が rules と違う: ${pattern}`);
});

test("parseArgs: 日付は実在する YYYY-MM-DD、並びは整数だけ", () => {
  for (const date of ["2026-02-30", "2026/12/06", "12-06", "2026-13-01"]) {
    assert.match(music.parseArgs(addWith("downloaded-at", date)).reason, /--downloaded-at/, date);
  }
  for (const order of ["1.5", "a", "", "1234567"]) assert.match(music.parseArgs(addWith("order", order)).reason, /--order/, order);
});

test("parseArgs: 足りない・余る・知らない引数は、どのコマンドでも断る", () => {
  const bad = [
    [],
    ["delete", "sora-001"],
    ["add", "--title=a", "--mood=calm", "--start=0"],
    ["add", "a.wav", "b.wav", "--title=a", "--mood=calm", "--start=0"],
    [...addWith("start", "0"), "--force"],
    ["add", "a.wav", "--mood=calm", "--start=0", "--title"],
    ["publish"],
    ["publish", "Sora_001"],
    ["publish", "sora-001", "sora-002"],
    ["publish", "sora-001", "--dry-run"],
    ["unpublish"],
    ["list", "x"],
  ];
  for (const argv of bad) assert.equal(music.parseArgs(argv).ok, false, `通ってしまった: ${JSON.stringify(argv)}`);
  assert.deepEqual(music.parseArgs(["unpublish", "sora-001"]), { ok: true, command: "unpublish", trackId: "sora-001" });
  assert.deepEqual(music.parseArgs(["list"]), { ok: true, command: "list" });
});

// MARK: - nextTrackId

test("nextTrackId: 1 曲も無ければ sora-001、あればいちばん大きい番号の次", () => {
  assert.equal(music.nextTrackId([]), "sora-001");
  assert.equal(music.nextTrackId(["sora-002", "sora-010", "sora-009"]), "sora-011");
});

test("nextTrackId: 飛び番は埋めない（前にその番号だった曲が、投稿と集計に残っているかもしれない）", () => {
  assert.equal(music.nextTrackId(["sora-001", "sora-003"]), "sora-004");
});

test("nextTrackId: 999 の次は sora-1000、その次は sora-1001", () => {
  assert.equal(music.nextTrackId(["sora-999"]), "sora-1000");
  assert.equal(music.nextTrackId(["sora-999", "sora-1000"]), "sora-1001");
});

test("nextTrackId: sora-NNN の形でない ID は数えない", () => {
  assert.equal(music.nextTrackId(["sora-002", "yoru-050", "sora-20261207", "sora-5x", "x-sora-900"]), "sora-003");
});

// MARK: - ffmpeg の引数

const ARGS = music.ffmpegArgs({ input: "/in.wav", output: "/out.m4a", start: 20.5 });
/** オプションの値（次の引数）。 */
const valueOf = (option) => ARGS[ARGS.indexOf(option) + 1];

test("ffmpegArgs: 切り出しの位置と長さを、入力（-i）より前に置く（後ろだとフェードの時刻がずれて、途中から無音になる）", () => {
  assert.equal(valueOf("-ss"), "20.5");
  assert.equal(valueOf("-t"), "30");
  assert.equal(valueOf("-i"), "/in.wav");
  assert.ok(ARGS.indexOf("-ss") < ARGS.indexOf("-i") && ARGS.indexOf("-t") < ARGS.indexOf("-i"));
});

test("ffmpegArgs: フェード・音量・AAC 128kbps・ステレオ・48kHz・faststart で、出力は最後", () => {
  assert.equal(valueOf("-af"), "afade=t=in:d=0.5,afade=t=out:st=28.5:d=1.5,loudnorm=I=-16:TP=-1.5:LRA=11");
  assert.deepEqual(["-c:a", "-b:a", "-ac", "-ar", "-movflags"].map(valueOf), ["aac", "128k", "2", "48000", "+faststart"]);
  assert.equal(ARGS.at(-1), "/out.m4a");
});

test("ffmpegArgs: メタデータを落とすオプションが無い。-map は音声を選ぶ 1 つだけ", () => {
  const dropping = ARGS.filter((arg) => /metadata|map_chapters|bitexact/.test(arg));
  assert.deepEqual(dropping, []);
  assert.deepEqual(ARGS.filter((arg) => arg.startsWith("-map")), ["-map"]);
  assert.equal(valueOf("-map"), "0:a:0");
});

// MARK: - makeClip（ffmpeg と ffprobe は差し替える）

test("makeClip: ffmpeg が書いたファイルの中身と ffprobe の長さを返し、一時フォルダを消す", async () => {
  const calls = [];
  const clip = await music.makeClip({ source: "/in.wav", start: 5 }, async (tool, args) => {
    calls.push({ tool, file: args.at(-1) });
    if (tool === "ffmpeg") fs.writeFileSync(args.at(-1), "音声");
    return tool === "ffprobe" ? "30.000000\n" : "";
  });
  assert.deepEqual(clip, { data: Buffer.from("音声"), durationSec: 30 });
  assert.deepEqual(calls.map((c) => c.tool), ["ffmpeg", "ffprobe"]);
  assert.equal(calls[0].file, calls[1].file);
  assert.equal(fs.existsSync(path.dirname(calls[0].file)), false, "一時フォルダが残っている");
});

test("makeClip: 加工に失敗しても、一時フォルダを消す", async () => {
  let dir;
  const failing = async (_tool, args) => {
    dir = path.dirname(args.at(-1));
    throw new music.MusicAdminError("ffmpeg が失敗した");
  };
  await assert.rejects(music.makeClip({ source: "/in.wav", start: 5 }, failing), /ffmpeg が失敗した/);
  assert.equal(fs.existsSync(dir), false, "一時フォルダが残っている");
});

// MARK: - assertClip

test("assertClip: 600,000 バイトまで・29.9〜30.1 秒は通し、外れたら断る", () => {
  const clip = (size, durationSec) => ({ data: Buffer.alloc(size), durationSec });
  for (const [size, sec] of [[600_000, 30], [480_000, 29.9], [480_000, 30.1]]) music.assertClip(clip(size, sec));
  assert.throws(() => music.assertClip(clip(600_001, 30)), /600001 バイト/);
  assert.throws(() => music.assertClip(clip(480_000, 30.2)), /30.2 秒/);
  // --start が後ろすぎる（短い・音が無い）。音が無いとき ffprobe は何も出さず、長さは NaN になる
  for (const sec of [29.8, 12, 0, Number.NaN]) assert.throws(() => music.assertClip(clip(329, sec)), /--start/, String(sec));
});

// MARK: - 控え

test("ledgerPathOf: 環境変数があればそこ、無ければホームの soramoyou-music/ledger.csv", () => {
  assert.equal(music.ledgerPathOf({ SORAMOYOU_MUSIC_LEDGER: "/x/y.csv" }), "/x/y.csv");
  assert.equal(music.ledgerPathOf({}), path.join(os.homedir(), "soramoyou-music", "ledger.csv"));
});

test("ledgerLine: 見出しと同じ 7 つの並び。時刻は日本時間。カンマと引用符は CSV の決まりで包む", () => {
  const entry = {
    trackId: "sora-011",
    title: "あさやけ",
    mood: "calm",
    sourceName: "asayake.wav",
    sunoId: "dummy-id",
    downloadedAt: "2026-12-06",
    registeredAtMs: NOW,
  };
  assert.equal(music.ledgerLine(entry), "sora-011,あさやけ,calm,asayake.wav,dummy-id,2026-12-06,2026-12-08T00:30:00+09:00");
  assert.equal(music.LEDGER_HEADER.split(",").length, 7);
  assert.equal(
    music.ledgerLine({ ...entry, title: 'あさ,"やけ"', sunoId: "", downloadedAt: "" }),
    'sora-011,"あさ,""やけ""",calm,asayake.wav,,,2026-12-08T00:30:00+09:00'
  );
});

test("appendLedger: 最後の改行が無いファイルでも、前の行とつながらない", () => {
  const file = path.join(base, "hand-edited.csv");
  fs.writeFileSync(file, "a\nb");
  music.appendLedger(file, "c");
  music.appendLedger(file, "d");
  assert.equal(fs.readFileSync(file, "utf8"), "a\nb\nc\nd\n");
});

test("isInsideGitTree: リポジトリ・worktree・それを指すリンクの中は、まだ無いファイルでも true。外は false", () => {
  const repo = path.join(base, "repo");
  const worktree = path.join(base, "worktree");
  fs.mkdirSync(path.join(repo, ".git"), { recursive: true });
  fs.mkdirSync(worktree);
  fs.writeFileSync(path.join(worktree, ".git"), "gitdir: /somewhere/else\n"); // worktree の .git はファイル
  fs.symlinkSync(repo, path.join(base, "link"), "dir");
  for (const file of [path.join(repo, "new", "ledger.csv"), path.join(worktree, "ledger.csv"), path.join(base, "link", "ledger.csv"), __filename]) {
    assert.equal(music.isInsideGitTree(file), true, file);
  }
  assert.equal(music.isInsideGitTree(path.join(base, "outside", "ledger.csv")), false);
});

// MARK: - add

test("add: 音声を上げてから一覧に書き、控えに見出しと 1 行を足す", async () => {
  const cloud = fakeCloud({ docs: { "sora-001": activeTrack() } });
  const deps = depsOf(cloud);
  const result = await runArgs(deps, addArgs("--suno-id", "dummy-id", "--downloaded-at", "2026-12-06"));
  assert.equal(result.exitCode, 0);
  assert.deepEqual(cloud.writes, ["save music/sora-002.m4a", "create sora-002"]);
  // 付ける情報はこの 2 つだけ（ダウンロードのトークンを付けると、rules を通らない URL ができる）
  const { size, ...metadata } = cloud.files["music/sora-002.m4a"];
  assert.equal(size, "480000");
  assert.deepEqual(metadata, { contentType: "audio/mp4", cacheControl: "public, max-age=31536000" });
  assert.equal(
    fs.readFileSync(deps.ledgerPath, "utf8"),
    `${music.LEDGER_HEADER}\nsora-002,あさやけ,calm,original.wav,dummy-id,2026-12-06,2026-12-08T00:30:00+09:00\n`
  );
});

test("add --dry-run: 加工と検査はするが、Storage・Firestore・控えのどれにも書かない", async () => {
  const cloud = fakeCloud();
  let clips = 0;
  const makeClip = async () => {
    clips += 1;
    return GOOD_CLIP;
  };
  const deps = depsOf(cloud, { makeClip });
  const result = await runArgs(deps, addArgs("--dry-run"));
  assert.equal(result.exitCode, 0);
  assert.equal(clips, 1);
  assert.match(result.lines[0], /sora-001「あさやけ」/);
  assert.deepEqual(cloud.writes, []);
  assert.equal(fs.existsSync(path.dirname(deps.ledgerPath)), false, "控えのフォルダを作った");
});

test("add: 公開中の ID は、加工も音声の差し替えもせずに断る", async () => {
  const cloud = fakeCloud({ docs: { "sora-001": activeTrack() } });
  const makeClip = () => assert.fail("断る前に加工した");
  const deps = depsOf(cloud, { makeClip });
  await assert.rejects(runArgs(deps, addArgs("--id", "sora-001")), /sora-001 は公開中/);
  assert.deepEqual(cloud.writes, []);
  assert.equal(fs.existsSync(deps.ledgerPath), false);
});

test("add: 加工の間に公開された ID は、音声を上げる前に断る", async () => {
  const cloud = fakeCloud({ docs: { "sora-001": { ...activeTrack(), isActive: false } } });
  const makeClip = async () => {
    cloud.docs["sora-001"].isActive = true;
    return GOOD_CLIP;
  };
  await assert.rejects(runArgs(depsOf(cloud, { makeClip }), addArgs("--id", "sora-001")), /sora-001 は公開中/);
  assert.deepEqual(cloud.writes, []);
});

test("add: 音声を上げる間に公開された ID でも、一覧は書き換えない（トランザクションの中の確かめ）", async () => {
  const cloud = fakeCloud({ docs: { "sora-001": { ...activeTrack(), isActive: false } } });
  const { file } = cloud.bucket;
  cloud.bucket.file = (name) => ({
    ...file(name),
    save: async () => {
      cloud.docs["sora-001"].isActive = true;
    },
  });
  await assert.rejects(runArgs(depsOf(cloud), addArgs("--id", "sora-001")), /sora-001 は公開中/);
  assert.deepEqual(cloud.writes, []);
});

test("add: 自動で振った番号が、加工の間に使われたら、上書きせずに止める", async () => {
  const cloud = fakeCloud();
  const makeClip = async () => {
    cloud.docs["sora-001"] = { title: "先に入った曲", isActive: false };
    return GOOD_CLIP;
  };
  await assert.rejects(runArgs(depsOf(cloud, { makeClip }), addArgs()), /ほかの登録で使われた/);
  assert.deepEqual(cloud.writes, []);
});

test("add: 出来たファイルが検査に落ちたら、何も書かない", async () => {
  const cloud = fakeCloud();
  const deps = depsOf(cloud, { makeClip: async () => ({ data: Buffer.alloc(music.MAX_CLIP_BYTES + 1), durationSec: 30 }) });
  await assert.rejects(runArgs(deps, addArgs()), /登録していない/);
  assert.deepEqual(cloud.writes, []);
  assert.equal(fs.existsSync(deps.ledgerPath), false);
});

test("add: 元の音源が無い・控えがリポジトリの中・控えに書けないときは、クラウドに何も書かない", async () => {
  const cloud = fakeCloud();
  const missing = ["add", path.join(base, "nothing.wav"), "--title=a", "--mood=calm", "--start=0"];
  await assert.rejects(runArgs(depsOf(cloud), missing), /元の音源のファイルが見つからない/);
  await assert.rejects(runArgs(depsOf(cloud, { ledgerPath: path.join(__dirname, "ledger.csv") }), addArgs()), /Git の作業ツリーの中/);
  // 親がフォルダでなくファイルなので、控えを作れない
  await assert.rejects(runArgs(depsOf(cloud, { ledgerPath: path.join(source, "ledger.csv") }), addArgs()), /控えに書けない/);
  assert.deepEqual(cloud.writes, []);
});

test("add: 読み戻した値が書いたものと違えば、違う項目の名前を出して失敗し、控えには足さない", async () => {
  const cloud = fakeCloud();
  const { file } = cloud.bucket;
  cloud.bucket.file = (name) => ({ ...file(name), getMetadata: async () => [{ ...cloud.files[name], size: "1" }] });
  const deps = depsOf(cloud);
  await assert.rejects(runArgs(deps, addArgs()), /書いたものと違う: Storage の大きさ。/);
  assert.equal(fs.readFileSync(deps.ledgerPath, "utf8"), `${music.LEDGER_HEADER}\n`);
});

test("add: 登録の後で控えに書けなくなったら、手で足す 1 行を出して失敗する", async () => {
  const cloud = fakeCloud();
  const deps = depsOf(cloud);
  deps.nowMs = () => {
    fs.rmSync(deps.ledgerPath); // 控えに足す直前に、ファイルが消えた
    return NOW;
  };
  await assert.rejects(runArgs(deps, addArgs()), /登録は済んだが、控えに書けなかった（ENOENT）[\s\S]*\nsora-001,あさやけ,calm,/);
});

// MARK: - publish・unpublish

const draft = () => ({ ...activeTrack(), isActive: false });

test("publish: 音声が無い・大きさが一覧と違う曲は、公開しない", async () => {
  const noAudio = fakeCloud({ docs: { "sora-001": draft() } });
  await assert.rejects(runArgs(depsOf(noAudio), ["publish", "sora-001"]), /音声が Storage に無い/);
  const wrongSize = fakeCloud({ docs: { "sora-001": draft() }, files: { "music/sora-001.m4a": { size: "1" } } });
  await assert.rejects(runArgs(depsOf(wrongSize), ["publish", "sora-001"]), /大きさが一覧と違う/);
  assert.deepEqual([...noAudio.writes, ...wrongSize.writes], []);
});

test("publish: 音声を確かめる通信の失敗（404 以外）は「無い」と読まずに投げ直す", async () => {
  const cloud = fakeCloud({ docs: { "sora-001": draft() } });
  cloud.bucket.file = () => ({
    getMetadata: async () => {
      throw Object.assign(new Error("denied"), { code: 403 });
    },
  });
  await assert.rejects(runArgs(depsOf(cloud), ["publish", "sora-001"]), { code: 403 });
});

test("unpublish: 音声が無くても取り下げられる（止める操作を、ほかの故障で止めない）", async () => {
  const cloud = fakeCloud({ docs: { "sora-001": activeTrack() } });
  await runArgs(depsOf(cloud), ["unpublish", "sora-001"]);
  assert.equal(cloud.docs["sora-001"].isActive, false);
  assert.deepEqual(cloud.writes, ["update sora-001"]);
});

test("publish・unpublish: 無い ID は、文書を作らずに断る", async () => {
  const cloud = fakeCloud();
  for (const command of ["publish", "unpublish"]) {
    await assert.rejects(runArgs(depsOf(cloud), [command, "sora-404"]), /sora-404 という曲は無い/);
  }
  assert.deepEqual(cloud.writes, []);
});

// MARK: - main（本番にはつながない）

/** main を、偽の接続で動かして、出力と終了コードを集める。 */
async function runMain(argv, { env = {}, cloud = fakeCloud() } = {}) {
  const out = [];
  let connected = 0;
  const saved = { log: console.log, error: console.error, exitCode: process.exitCode };
  console.log = (line) => out.push(line);
  console.error = (line) => out.push(line);
  try {
    await music.main(argv, {
      env,
      connect: () => {
        connected += 1;
        return { db: cloud.db, bucket: cloud.bucket, serverTimestamp: () => ({ toMillis: () => NOW }) };
      },
    });
    return { out, connected, exitCode: process.exitCode, writes: cloud.writes };
  } finally {
    console.log = saved.log;
    console.error = saved.error;
    process.exitCode = saved.exitCode;
  }
}

test("main: エミュレーターを指す環境変数があれば、どのコマンドも接続する前に止め、値は出さない", async () => {
  for (const name of ["FIRESTORE_EMULATOR_HOST", "FIREBASE_STORAGE_EMULATOR_HOST", "STORAGE_EMULATOR_HOST"]) {
    for (const argv of [addArgs(), addArgs("--dry-run"), ["publish", "sora-001"], ["unpublish", "sora-001"], ["list"]]) {
      const cloud = fakeCloud({ docs: { "sora-001": activeTrack() }, files: { "music/sora-001.m4a": { size: "480000" } } });
      const result = await runMain(argv, { env: { [name]: "127.0.0.1:9" }, cloud });
      assert.deepEqual([result.connected, result.exitCode, result.writes], [0, 1, []], `${name} ${argv[0]}`);
      assert.match(result.out.join("\n"), new RegExp(`エミュレーター.*${name}$`));
      assert.equal(result.out.join("\n").includes("127.0.0.1"), false);
    }
  }
});

test("main: 環境変数が無ければ（空の値も）接続して動く（上のテストの対照）", async () => {
  const cloud = fakeCloud({ docs: { "sora-001": activeTrack() } });
  const result = await runMain(["unpublish", "sora-001"], { env: { FIRESTORE_EMULATOR_HOST: "" }, cloud });
  assert.deepEqual([result.connected, result.exitCode, result.writes], [1, 0, ["update sora-001"]]);
});

test("main: 引数が違えば、理由と使い方を出して、接続せずに終了コード 2", async () => {
  const result = await runMain(["add", "a.wav", "--title=a", "--mood=happy", "--start=0"]);
  assert.deepEqual([result.connected, result.exitCode], [0, 2]);
  assert.match(result.out[0], /--mood/);
  assert.match(result.out[1], /^使い方/);
});

test("describeError: 自前のエラーは本文、それ以外は code か名前だけ（資格情報のパスを出さない）", () => {
  assert.equal(music.describeError(new music.MusicAdminError("理由")), "理由");
  assert.equal(music.describeError(Object.assign(new Error("/Users/x/secret.json"), { code: 7 })), "7");
  assert.equal(music.describeError(new TypeError("/Users/x/secret.json")), "TypeError");
  assert.equal(music.describeError(undefined), "不明なエラー");
});

test("接続先は soramoyou-ios とそのバケットに固定している", () => {
  assert.equal(music.EXPECTED_PROJECT_ID, "soramoyou-ios");
  assert.equal(music.EXPECTED_BUCKET, "soramoyou-ios.firebasestorage.app");
});
