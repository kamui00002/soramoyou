//
// music-admin.js のエミュレーターのテスト（Firestore と Storage のエミュレーター）☁️⭐️
//
// 実行（functions で。npm run test:emulator に登録してある）:
//   npm run test:emulator
//   単独なら（リポジトリ直下で。エミュレーターは Java 21 以上で動く。firebase-admin は functions/ の依存を借りる）:
//   firebase emulators:exec --only firestore,storage --project demo-soramoyou-security \
//     "NODE_PATH=functions/node_modules node --test --test-concurrency=1 scripts/music-admin.emulator.test.js"
//
// 単体テスト（music-admin.test.js）が偽の db とバケットで見た流れを、本物の firebase-admin の口（トランザクション・
// サーバーの時刻・Storage の保存と情報の読み取り）で確かめる。main は本番専用なので呼ばない。
// 音声の加工は差し替える（ffmpeg を使わない）。音声は、長さだけを合わせた偽のバイト列（本物の曲のファイルは使わない）。
// ⚠️ 各テストの前に、エミュレーターの文書を全部と、music/ のファイルを消す。
// ⚠️ 本番へ書く事故の柵: Firestore と Storage の両方がエミュレーターを指し、プロジェクト ID が demo- で始まらなければ、
//    firebase-admin を読む前に終了コード 1 で止める（skip にはしない。「何も確かめていない緑」に化けるため）。
//

"use strict";

// MARK: - 柵（ここより前で firebase-admin を読み込まない）

const FIRESTORE_HOST = process.env.FIRESTORE_EMULATOR_HOST;
const STORAGE_HOST = process.env.FIREBASE_STORAGE_EMULATOR_HOST;
const PROJECT_ID = process.env.GCLOUD_PROJECT;
const LOOPBACK = /^(127\.0\.0\.1|localhost|\[::1\]):\d+$/;
if (!LOOPBACK.test(FIRESTORE_HOST ?? "") || !LOOPBACK.test(STORAGE_HOST ?? "") || !PROJECT_ID?.startsWith("demo-")) {
  console.error(
    "Firestore と Storage のエミュレーターと demo- のプロジェクトを指していないため中止した（本番へ書かないため）。" +
      ` firestore=${FIRESTORE_HOST ?? "(未設定)"} storage=${STORAGE_HOST ?? "(未設定)"} project=${PROJECT_ID ?? "(未設定)"}`
  );
  process.exit(1);
}

const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { initializeApp, deleteApp } = require("firebase-admin/app");
const { getFirestore, FieldValue, Timestamp } = require("firebase-admin/firestore");
const { getStorage } = require("firebase-admin/storage");

const music = require("./music-admin");

const app = initializeApp({ projectId: PROJECT_ID }, "musicAdminEmulatorTest");
const db = getFirestore(app);
const bucket = getStorage(app).bucket(`${PROJECT_ID}.appspot.com`);
const tracks = db.collection("musicTracks");

// MARK: - 下ごしらえ

let base;
let source;
let ledgerPath;
test.before(() => {
  base = fs.mkdtempSync(path.join(os.tmpdir(), "music-admin-emulator-test-"));
  source = path.join(base, "original.wav");
  fs.writeFileSync(source, "偽の音源");
});
test.beforeEach(async () => {
  const url = `http://${FIRESTORE_HOST}/emulator/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
  const res = await fetch(url, { method: "DELETE" });
  assert.equal(res.ok, true, `エミュレーターの文書を消せなかった: HTTP ${res.status}`);
  await bucket.deleteFiles({ prefix: "music/", force: true });
  ledgerPath = path.join(fs.mkdtempSync(path.join(base, "run-")), "ledger.csv");
});
test.after(async () => {
  fs.rmSync(base, { recursive: true, force: true });
  await deleteApp(app);
});

/** 加工を差し替えた依存。size は出来たファイルの大きさ。 */
function depsOf(size = 480_000) {
  return {
    db,
    bucket,
    makeClip: async () => ({ data: Buffer.alloc(size, 1), durationSec: 30.004 }),
    serverTimestamp: () => FieldValue.serverTimestamp(),
    nowMs: Date.now,
    ledgerPath,
  };
}

/** 引数を本物の parseArgs に通してから実行する。 */
function run(argv, deps = depsOf()) {
  const parsed = music.parseArgs(argv);
  assert.equal(parsed.ok, true, `引数が通らない: ${parsed.reason}`);
  return music.run(deps, parsed);
}

const add = (title, extra = [], deps = depsOf()) => run(["add", source, "--title", title, "--mood", "calm", "--start", "20", ...extra], deps);
/** 控えの行（見出しを除く）。 */
const ledgerRows = () => fs.readFileSync(ledgerPath, "utf8").trimEnd().split("\n").slice(1);
const storedFiles = async () => (await bucket.getFiles({ prefix: "music/" }))[0].map((file) => file.name);

// MARK: - 一通りの流れ

test("add → list → publish → list → unpublish → list が一通り動く", async () => {
  await add("あさやけ");
  assert.match((await run(["list"])).lines[0], /^sora-001\tあさやけ\tcalm\t非公開\t\d{4}-\d{2}-\d{2}$/);

  await run(["publish", "sora-001"]);
  assert.equal((await tracks.doc("sora-001").get()).get("isActive"), true);
  const published = await run(["list"]);
  assert.match(published.lines[0], /\t公開中\t/);
  assert.match(published.lines[1], /全 1 曲・公開中 1 曲/);

  await run(["unpublish", "sora-001"]);
  assert.equal((await tracks.doc("sora-001").get()).get("isActive"), false);
  assert.match((await run(["list"])).lines[0], /\t非公開\t/);
});

test("add: 設計書 §1.1 の 9 項目だけを、下書きで書く", async () => {
  await add("あさやけ", ["--order", "3"]);
  const { addedAt, ...rest } = (await tracks.doc("sora-001").get()).data();
  assert.ok(addedAt instanceof Timestamp, "addedAt がサーバーの時刻でない");
  assert.deepEqual(rest, {
    trackId: "sora-001",
    title: "あさやけ",
    mood: "calm",
    durationSec: 30,
    storagePath: "music/sora-001.m4a",
    bytes: 480_000,
    order: 3,
    isActive: false,
  });
});

test("add: 音声を music/{ID}.m4a に、種類とキャッシュの指定つきで置く", async () => {
  await add("あさやけ");
  const file = bucket.file("music/sora-001.m4a");
  const [data] = await file.download();
  assert.ok(data.equals(Buffer.alloc(480_000, 1)), "置いた中身が違う");
  const [meta] = await file.getMetadata();
  assert.equal(meta.contentType, "audio/mp4");
  assert.equal(meta.cacheControl, "public, max-age=31536000");
});

test("add: 2 曲目は次の番号になり、控えは 1 行ずつ増える", async () => {
  await add("あさやけ");
  await add("よる");
  assert.deepEqual((await tracks.get()).docs.map((doc) => doc.id), ["sora-001", "sora-002"]);
  assert.deepEqual(await storedFiles(), ["music/sora-001.m4a", "music/sora-002.m4a"]);
  assert.deepEqual(ledgerRows().map((row) => row.split(",").slice(0, 2)), [["sora-001", "あさやけ"], ["sora-002", "よる"]]);
});

test("add --id: 下書きの ID をやり直すと、登録日を残して上書きし、二重にならない", async () => {
  await add("あさやけ");
  const before = (await tracks.doc("sora-001").get()).get("addedAt");
  await add("あさやけ（直し）", ["--id", "sora-001"], depsOf(470_000));
  const after = await tracks.doc("sora-001").get();
  assert.deepEqual([after.get("title"), after.get("bytes"), after.get("isActive")], ["あさやけ（直し）", 470_000, false]);
  assert.ok(before.isEqual(after.get("addedAt")), "登録日が変わった");
  assert.equal((await tracks.get()).size, 1);
  assert.deepEqual(await storedFiles(), ["music/sora-001.m4a"]);
  assert.equal(Number((await bucket.file("music/sora-001.m4a").getMetadata())[0].size), 470_000);
});

test("add --id: 公開中の ID は断り、音声も一覧も控えも変わらない", async () => {
  await add("あさやけ");
  await run(["publish", "sora-001"]);
  const before = (await tracks.doc("sora-001").get()).data();
  const rows = ledgerRows();
  await assert.rejects(add("差し替え", ["--id", "sora-001"], depsOf(470_000)), /sora-001 は公開中/);
  assert.deepEqual((await tracks.doc("sora-001").get()).data(), before);
  assert.equal(Number((await bucket.file("music/sora-001.m4a").getMetadata())[0].size), 480_000);
  assert.deepEqual(ledgerRows(), rows);
});

test("add --dry-run: Storage・Firestore・控えのどれにも書かない", async () => {
  const result = await add("あさやけ", ["--dry-run"]);
  assert.match(result.lines[0], /^sora-001「あさやけ」/);
  assert.equal((await tracks.get()).size, 0);
  assert.deepEqual(await storedFiles(), []);
  assert.equal(fs.existsSync(ledgerPath), false);
});

// MARK: - 公開の前の確かめ

test("publish: 音声を消した曲は公開しない。無い ID は文書を作らない", async () => {
  await add("あさやけ");
  await bucket.file("music/sora-001.m4a").delete();
  await assert.rejects(run(["publish", "sora-001"]), /音声が Storage に無い/);
  assert.equal((await tracks.doc("sora-001").get()).get("isActive"), false);
  await assert.rejects(run(["publish", "sora-404"]), /sora-404 という曲は無い/);
  assert.equal((await tracks.doc("sora-404").get()).exists, false);
});
