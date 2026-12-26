//
// post-admin.js の単体テスト（node:test・firebase-admin 非依存・本番に触れない）☁️⭐️
// spec: .kiro/specs/post-moderation/（tasks.md の 3.1・3.2・3.3・3.4・4.1・design.md の「post-admin」「Error Handling」「断る試験と、断らない対照」
//       の U12・U13、「Testing Strategy」の U8・U21、「写真 1 枚の移し方・戻し方」の状態の表と U9 の残り・E3、
//       「post-admin」の readAccountState・recountPosts と E7 の単体の分、4.1 の show（U14・U21 の場面・「show の細部」））
//
// U21（出してはいけないものが出ない）の決まり: 作業 4〜8 でコマンドを作ったら、そのコマンドの場面を U21_SCENES に足す。
//   足さないと「足し忘れの止め」の試験が赤になる。場面の偽物は、目印入りの記録（markerPostData など）から作る。
//
// 実行: node --test scripts/post-admin.test.js（リポジトリの直下で）。functions の npm test に登録してある。
//
// ⚠️ このファイルの一番上で、firebase-admin・@google-cloud・google-auth-library・firebase-functions を読もうとしたら
//    その場で投げる止めを置く（ファイルの終わりまで外さない。node --test はファイルごとに別のプロセスで流す）。
//    npm test はサンドボックスの外で流すので、本物の ADC（手元のログイン）が使える。差し込みを 1 つ間違えただけで
//    本番につながらないよう、読む前に止める。post-admin.js の一番上の require が間接に読んでいないことの確かめにもなる。
//

"use strict";

const Module = require("node:module");

/** 読んではいけないモジュールの名前の頭 */
const FORBIDDEN_PREFIXES = ["firebase-admin", "@google-cloud/", "google-auth-library", "firebase-functions"];
/** 止めた名前（試験の最後に 0 件であることを見る） */
const forbiddenLoads = [];
const originalLoad = Module._load;
Module._load = function load(request, ...rest) {
  if (FORBIDDEN_PREFIXES.some((prefix) => String(request).startsWith(prefix))) {
    forbiddenLoads.push(String(request));
    throw new Error(`test: ${request} を読もうとした（柵が効いていない）`);
  }
  return originalLoad.call(this, request, ...rest);
};

const test = require("node:test");
const assert = require("node:assert/strict");
const util = require("node:util");

const admin = require("./post-admin");
const soratomoAdmin = require("./soratomo-admin");
// 作業 3.3 の U9 の残り: 本物のゲートウェイに偽の bucket を渡して、写しの要求まで見る（firebase-admin は読まない）
const { createPostPhotoGateway } = require("./postModerationStorage");

/** 作り物の投稿 ID（アプリの投稿 ID と同じ 36 文字の UUID の形） */
const POST = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
/** 作り物の uid（Firebase が作る 28 文字の英数字の形） */
const UID = "aaaaaaaaaaaaaaaaaaaaaaaaaaaa";
/** 作り物の合言葉 */
const WORD = "0123abcd";

// MARK: - U12 parseArgs: 通る形

/** [argv, 期待する結果] の組。コマンドの表の全部の形 */
const ACCEPTED = [
  [["show", POST], { ok: true, command: "show", postId: POST }],
  [["takedown", POST], { ok: true, command: "takedown", postId: POST }],
  [["hide", POST], { ok: true, command: "hide", postId: POST }],
  [["stop", POST], { ok: true, command: "stop", postId: POST }],
  [["restore", POST], { ok: true, command: "restore", postId: POST, accept: null }],
  [["restore", POST, "--accept", WORD], { ok: true, command: "restore", postId: POST, accept: WORD }],
  [["unstop", POST], { ok: true, command: "unstop", postId: POST, uid: null }],
  [["unstop", "--uid", UID], { ok: true, command: "unstop", postId: null, uid: UID }],
  [["posts", POST], { ok: true, command: "posts", postId: POST, uid: null }],
  [["posts", "--uid", UID], { ok: true, command: "posts", postId: null, uid: UID }],
  [["delete", POST], { ok: true, command: "delete", postId: POST, confirm: null, leaveSkipped: false }],
  [["delete", POST, "--confirm", WORD], { ok: true, command: "delete", postId: POST, confirm: WORD, leaveSkipped: false }],
  [
    ["delete", POST, "--confirm", WORD, "--leave-skipped"],
    { ok: true, command: "delete", postId: POST, confirm: WORD, leaveSkipped: true },
  ],
  [["review", POST, "--result", "no_violation"], { ok: true, command: "review", postId: POST, result: "no_violation" }],
  [["review", POST, "--result", "violation"], { ok: true, command: "review", postId: POST, result: "violation" }],
  [["review", POST, "--result", "hold"], { ok: true, command: "review", postId: POST, result: "hold" }],
  [["pending"], { ok: true, command: "pending" }],
];

for (const [argv, expected] of ACCEPTED) {
  test(`parseArgs: 通る形 ${argv.join(" ")}`, () => {
    assert.deepEqual(admin.parseArgs(argv), expected);
  });
}

test("parseArgs: 投稿 ID は 20 文字の自動 ID と、128 文字までを通す", () => {
  assert.equal(admin.parseArgs(["show", "aaaaaaaaaaaaaaaaaaaa"]).ok, true);
  assert.equal(admin.parseArgs(["show", "a".repeat(128)]).ok, true);
  assert.equal(admin.parseArgs(["show", "a_b-c"]).ok, true);
});

test("parseArgs: 結果は 3 種類だけ（REVIEW_RESULTS）", () => {
  assert.deepEqual([...admin.REVIEW_RESULTS], ["no_violation", "violation", "hold"]);
});

// MARK: - U12 parseArgs: 断る形

/** [説明, argv] の組。どれも { ok: false } */
const REJECTED = [
  ["引数なし", []],
  ["知らないコマンド", ["show-report", POST]],
  ["プロトタイプの名前", ["constructor", POST]],
  ["プロトタイプの名前 2", ["__proto__"]],
  ["大文字のコマンド", ["SHOW", POST]],
  ["投稿 ID が足りない", ["show"]],
  ["余る", ["show", POST, POST]],
  ["先頭が - の投稿 ID", ["show", "-aaaa"]],
  ["オプションを投稿 ID に", ["takedown", "--uid"]],
  ["/ を含む投稿 ID", ["hide", "posts/aaaa"]],
  [". を含む投稿 ID", ["stop", "aa.aa"]],
  ["空の投稿 ID", ["show", ""]],
  ["129 文字の投稿 ID", ["show", "a".repeat(129)]],
  ["restore の合言葉が無い", ["restore", POST, "--accept"]],
  ["restore の合言葉が 7 桁", ["restore", POST, "--accept", "0123abc"]],
  ["restore の合言葉が 9 桁", ["restore", POST, "--accept", "0123abcde"]],
  ["restore の合言葉が大文字", ["restore", POST, "--accept", "0123ABCD"]],
  ["restore の合言葉が 16 進でない", ["restore", POST, "--accept", "0123abcg"]],
  ["restore に --confirm", ["restore", POST, "--confirm", WORD]],
  ["restore の順番の入れ替え", ["restore", "--accept", WORD, POST]],
  ["unstop の --uid だけ", ["unstop", "--uid"]],
  ["unstop の先頭が - の uid", ["unstop", "--uid", "-aaaa"]],
  ["unstop の / を含む uid", ["unstop", "--uid", "aa/aa"]],
  ["unstop の空の uid", ["unstop", "--uid", ""]],
  ["unstop の 129 文字の uid", ["unstop", "--uid", "a".repeat(129)]],
  ["unstop に投稿 ID と --uid の両方", ["unstop", POST, "--uid", UID]],
  ["posts の --uid の後に余る", ["posts", "--uid", UID, POST]],
  ["posts の --uid を投稿 ID の後に", ["posts", POST, "--uid"]],
  ["delete の --confirm だけ", ["delete", POST, "--confirm"]],
  ["delete の --leave-skipped だけ", ["delete", POST, "--leave-skipped"]],
  ["delete の順番の入れ替え", ["delete", POST, "--leave-skipped", "--confirm", WORD]],
  ["delete の --confirm の 2 回書き", ["delete", POST, "--confirm", WORD, "--confirm", WORD]],
  ["delete の --leave-skipped の 2 回書き", ["delete", POST, "--confirm", WORD, "--leave-skipped", "--leave-skipped"]],
  ["delete の合言葉の形が違う", ["delete", POST, "--confirm", "0123ABCD"]],
  ["delete に --accept", ["delete", POST, "--accept", WORD]],
  ["review の結果が無い", ["review", POST, "--result"]],
  ["review の --result が無い", ["review", POST]],
  ["review の 4 つ目の結果", ["review", POST, "--result", "pending"]],
  ["review の大文字の結果", ["review", POST, "--result", "HOLD"]],
  ["review の空白つきの結果", ["review", POST, "--result", "hold "]],
  ["review の空の結果", ["review", POST, "--result", ""]],
  ["review の順番の入れ替え", ["review", "--result", "hold", POST]],
  ["pending に余る", ["pending", POST]],
];

for (const [label, argv] of REJECTED) {
  test(`parseArgs: 断る形（${label}）`, () => {
    assert.deepEqual(admin.parseArgs(argv), { ok: false });
  });
}

test("parseArgs: 配列でない引数は断る（投げない）", () => {
  for (const value of [undefined, null, "show", {}]) assert.deepEqual(admin.parseArgs(value), { ok: false });
});

test("COMMANDS: parseArgs が通すコマンドの名前と、表の名前が同じ", () => {
  const accepted = [...new Set(ACCEPTED.map(([argv]) => argv[0]))].sort();
  assert.deepEqual(Object.keys(admin.COMMANDS).sort(), accepted);
  for (const name of accepted) assert.equal(typeof admin.COMMANDS[name], "function", name);
});

// MARK: - U13 main

/** console の、出力する口のうち log と error 以外（どれも other に集める。main は使わないので 0 件のはず） */
const OTHER_CONSOLE_METHODS = ["warn", "info", "debug", "trace", "dir", "table"];

/**
 * main を、出力を集めながら流す。
 * 集め方は本物の console.log と同じ util.format（args.join だとオブジェクトが [object Object] になり、中の値を見落とすため）。
 * @param {string[]} argv
 * @param {Object} options main に渡す差し替え
 * @param {import("node:test").TestContext} t
 */
async function runMain(t, argv, options) {
  const out = [];
  const err = [];
  const other = [];
  t.mock.method(console, "log", (...args) => out.push(util.format(...args)));
  t.mock.method(console, "error", (...args) => err.push(util.format(...args)));
  for (const name of OTHER_CONSOLE_METHODS) {
    t.mock.method(console, name, (...args) => other.push(util.format(...args)));
  }
  const exitCode = await admin.main(argv, options);
  return { exitCode, out, err, other };
}

/** 呼ばれた回数と引数を残す偽の loadDeps */
function fakeLoadDeps(deps = { marker: "fake-deps" }) {
  const calls = [];
  const fn = (...args) => {
    calls.push(args);
    return deps;
  };
  return { fn, calls, deps };
}

/** 呼ばれた回数と受け取った物を残す偽のコマンドの表（全部のコマンドの名前を持つ） */
function fakeCommands(result = { lines: ["偽のコマンドの出力"], exitCode: 0 }) {
  const calls = [];
  const table = {};
  for (const name of Object.keys(admin.COMMANDS)) {
    table[name] = async (deps, parsed) => {
      calls.push({ name, deps, parsed });
      return result;
    };
  }
  return { table, calls };
}

/** 宛先は閉じたポート（柵が外れても本番へ届かない形） */
const EMULATOR_ENV = Object.freeze({
  FIRESTORE_EMULATOR_HOST: "127.0.0.1:9",
  FIREBASE_STORAGE_EMULATOR_HOST: "127.0.0.1:9",
});

test("main（断る側・引数の形）: 形の違う引数は、使い方を出して 2。loadDeps もコマンドも 0 回", async (t) => {
  for (const argv of [[], ["show"], ["review", POST, "--result", "pending"], ["show", "-aaaa"]]) {
    const load = fakeLoadDeps();
    const commands = fakeCommands();
    const { exitCode, out, err } = await runMain(t, argv, { env: {}, loadDeps: load.fn, commands: commands.table });
    assert.equal(exitCode, 2, argv.join(" "));
    assert.equal(load.calls.length, 0);
    assert.equal(commands.calls.length, 0);
    assert.deepEqual(out, []);
    assert.equal(err.length, 1);
    assert.match(err[0], /^使い方: node scripts\/post-admin\.js/);
  }
});

test("main（断る側・順番）: 形の違う引数とエミュレーターの変数の両方があれば、引数を先に見て 2", async (t) => {
  const load = fakeLoadDeps();
  const commands = fakeCommands();
  const { exitCode, err } = await runMain(t, ["show"], { env: { ...EMULATOR_ENV }, loadDeps: load.fn, commands: commands.table });
  assert.equal(exitCode, 2);
  assert.match(err[0], /^使い方/);
  assert.equal(load.calls.length, 0);
  assert.equal(commands.calls.length, 0);
});

test("main（断る側・エミュレーターの設定）: 変数が 1 つでもあれば、名前だけを出して 1。loadDeps もコマンドも 0 回", async (t) => {
  for (const env of [
    { FIRESTORE_EMULATOR_HOST: "127.0.0.1:9" },
    { FIREBASE_AUTH_EMULATOR_HOST: "127.0.0.1:9" },
    { STORAGE_EMULATOR_HOST: "http://127.0.0.1:9" },
    { ...EMULATOR_ENV },
  ]) {
    const load = fakeLoadDeps();
    const commands = fakeCommands();
    const { exitCode, out, err } = await runMain(t, ["show", POST], { env, loadDeps: load.fn, commands: commands.table });
    assert.equal(exitCode, 1, Object.keys(env).join(" "));
    assert.equal(load.calls.length, 0);
    assert.equal(commands.calls.length, 0);
    assert.deepEqual(out, []);
    assert.equal(err.length, 1);
    for (const name of Object.keys(env)) assert.ok(err[0].includes(name), name);
    // 値（ホストとポート）は出さない
    assert.equal(err[0].includes("127.0.0.1"), false);
  }
});

test("main（対照・エミュレーターの設定）: 変数が無い・値が空なら、loadDeps を引数なしで 1 回呼ぶ", async (t) => {
  for (const env of [{}, { FIRESTORE_EMULATOR_HOST: "" }, { PATH: "/usr/bin" }]) {
    const load = fakeLoadDeps();
    const commands = fakeCommands();
    const { exitCode } = await runMain(t, ["pending"], { env, loadDeps: load.fn, commands: commands.table });
    assert.equal(exitCode, 0);
    assert.deepEqual(load.calls, [[]]);
    assert.equal(commands.calls.length, 1);
  }
});

test("main（対照・引数の形）: 正しい形なら、そのコマンドに loadDeps の deps と読んだ引数が届き、出力と終了コードを返す", async (t) => {
  for (const [argv, expected] of ACCEPTED) {
    const load = fakeLoadDeps({ marker: argv.join(" ") });
    const commands = fakeCommands({ lines: ["一行目", "二行目"], exitCode: 1 });
    const { exitCode, out, err } = await runMain(t, argv, { env: {}, loadDeps: load.fn, commands: commands.table });
    assert.equal(exitCode, 1, argv.join(" "));
    assert.equal(load.calls.length, 1);
    assert.equal(commands.calls.length, 1);
    assert.equal(commands.calls[0].name, expected.command);
    assert.equal(commands.calls[0].deps, load.deps);
    assert.deepEqual(commands.calls[0].parsed, expected);
    assert.deepEqual(out, ["🔌 接続先 Firebase プロジェクト: soramoyou-ios", "一行目", "二行目"]);
    assert.deepEqual(err, []);
  }
});

test("notBuiltYet: まだ作っていないコマンドの仮の処理は、deps に触れずに 1（何も読み書きしない）", async () => {
  // 名指しのコマンドで試すと、4〜8 で作るたびに書き換えが要るので、仮の処理そのものを試す。
  // 仮の処理は作業 8 の後に無くなる（そのときは、この試験も一緒に外す）
  const touched = [];
  const deps = new Proxy({}, { get: (_target, key) => touched.push(String(key)) });
  const result = await admin.notBuiltYet(deps, { command: "pending" });
  assert.deepEqual(result, { lines: ["pending: まだ作っていない（何も読み書きしていない）"], exitCode: 1 });
  assert.deepEqual(touched, []);
});

// MARK: - U13 接続先は固定の値

test("loadProductionDeps: 固定のプロジェクトとバケットに、ADC だけでつなぐ", () => {
  const calls = [];
  const credential = { marker: "adc" };
  const bucket = { marker: "bucket" };
  const app = { marker: "app" };
  const fakeModules = {
    "firebase-admin/app": {
      initializeApp: (...args) => {
        calls.push(["initializeApp", ...args]);
        return app;
      },
      applicationDefault: (...args) => {
        calls.push(["applicationDefault", ...args]);
        return credential;
      },
    },
    "firebase-admin/firestore": {
      getFirestore: (a) => ({ marker: "db", app: a }),
      FieldValue: { serverTimestamp: () => "SERVER_TIMESTAMP" },
    },
    "firebase-admin/auth": { getAuth: (a) => ({ marker: "auth", app: a }) },
    "firebase-admin/storage": {
      getStorage: (a) => ({
        bucket: (...args) => {
          calls.push(["bucket", a, ...args]);
          return bucket;
        },
      }),
    },
  };
  const required = [];
  const deps = admin.loadProductionDeps((name) => {
    required.push(name);
    if (!Object.prototype.hasOwnProperty.call(fakeModules, name)) throw new Error(`知らないモジュール: ${name}`);
    return fakeModules[name];
  });

  assert.deepEqual(required.sort(), [
    "firebase-admin/app",
    "firebase-admin/auth",
    "firebase-admin/firestore",
    "firebase-admin/storage",
  ]);
  // 鍵ファイルの置き場所を渡さない（applicationDefault は引数なし）・オプションはこの 2 つだけ
  assert.deepEqual(calls, [
    ["applicationDefault"],
    ["initializeApp", { credential, projectId: "soramoyou-ios" }],
    ["bucket", app, "soramoyou-ios.firebasestorage.app"],
  ]);
  assert.equal(deps.projectId, "soramoyou-ios");
  assert.equal(deps.bucketName, "soramoyou-ios.firebasestorage.app");
  assert.equal(deps.db.marker, "db");
  assert.equal(deps.db.app, app);
  assert.equal(deps.auth.marker, "auth");
  assert.equal(deps.auth.app, app);
  assert.equal(deps.serverTimestamp(), "SERVER_TIMESTAMP");
  assert.equal(typeof deps.nowMs(), "number");
  for (const name of ["stat", "list", "copy", "remove"]) assert.equal(typeof deps.photos[name], "function", name);
});

test("loadProductionDeps（作業 6.2）: 欄を消す口 deleteField は、呼んだときに FieldValue.delete() を返す（つなぐときには呼ばない）", () => {
  let deleteCalls = 0;
  const fakeModules = {
    "firebase-admin/app": { initializeApp: () => ({}), applicationDefault: () => ({}) },
    "firebase-admin/firestore": {
      getFirestore: () => ({}),
      FieldValue: {
        serverTimestamp: () => "SERVER_TIMESTAMP",
        delete: () => {
          deleteCalls += 1;
          return "DELETE_FIELD";
        },
      },
    },
    "firebase-admin/auth": { getAuth: () => ({}) },
    "firebase-admin/storage": { getStorage: () => ({ bucket: () => ({}) }) },
  };
  const deps = admin.loadProductionDeps((name) => fakeModules[name]);
  assert.equal(deleteCalls, 0);
  assert.equal(deps.deleteField(), "DELETE_FIELD");
  assert.equal(deleteCalls, 1);
});

test("接続先の定数は soratomo-admin.js のものを借りている（値も固定）", () => {
  assert.equal(soratomoAdmin.EXPECTED_PROJECT_ID, "soramoyou-ios");
  assert.equal(soratomoAdmin.EXPECTED_BUCKET, "soramoyou-ios.firebasestorage.app");
  const source = require("node:fs").readFileSync(require("node:path").join(__dirname, "post-admin.js"), "utf8");
  // 素の require で firebase-admin を読まない（functionsRequire を通す）
  assert.doesNotMatch(source, /\brequire\(\s*["']firebase-admin/);
  // 鍵ファイルを受け取る道（cert・serviceAccount）を作らない
  assert.doesNotMatch(source, /\bcert\(|serviceAccount/);
});

// MARK: - 失敗の出し方（要件 8.7 の土台）

test("errorKind: code（無ければ名前）を、決まった形のときだけ出す。本文は出さない", () => {
  const secretPath = "/Users/someone/.config/gcloud/application_default_credentials.json";
  assert.equal(admin.errorKind(Object.assign(new Error(`ENOENT: ${secretPath}`), { code: "ENOENT" })), "ENOENT");
  assert.equal(admin.errorKind(Object.assign(new Error("x"), { code: 5 })), "5");
  assert.equal(admin.errorKind(Object.assign(new Error("x"), { code: "auth/user-not-found" })), "auth/user-not-found");
  assert.equal(admin.errorKind(new RangeError(`読めない: ${secretPath}`)), "RangeError");
  // 形の違う code は出さず、名前に回す
  assert.equal(admin.errorKind(Object.assign(new Error("x"), { code: `bad ${secretPath}` })), "Error");
  for (const value of [null, undefined, "文字列", {}, { name: "名前 に 空白" }]) {
    assert.equal(admin.errorKind(value), "不明なエラー");
  }
});

// MARK: - U8 日本時間の表し方（作業 3.2）

/** [協定世界時のミリ秒, 期待する表示]。入力は Date.UTC か「Z」付きの ISO の文字（手元の時間帯に左右されない）で作る */
const JST_CASES = [
  [0, "1970-01-01 09:00（日本時間）"],
  [Date.UTC(2026, 11, 18, 0, 5, 59, 999), "2026-12-18 09:05（日本時間）"],
  // 日付をまたぐ境目: 協定世界時の 14:59:59.999 は同じ日、15:00 は翌日の 0 時
  [Date.UTC(2026, 11, 18, 14, 59, 59, 999), "2026-12-18 23:59（日本時間）"],
  [Date.UTC(2026, 11, 18, 15, 0, 0, 0), "2026-12-19 00:00（日本時間）"],
  // 年をまたぐ
  [Date.UTC(2026, 11, 31, 14, 59), "2026-12-31 23:59（日本時間）"],
  [Date.UTC(2026, 11, 31, 15, 0), "2027-01-01 00:00（日本時間）"],
  // うるう年の 2/28 の翌日は 2/29、うるう年でなければ 3/1
  [Date.UTC(2028, 1, 28, 15, 0), "2028-02-29 00:00（日本時間）"],
  [Date.UTC(2027, 1, 28, 15, 0), "2027-03-01 00:00（日本時間）"],
  // 西暦の端（Firestore の Timestamp が表せる範囲）
  [Date.parse("0001-01-01T00:00:00Z"), "0001-01-01 09:00（日本時間）"],
  [Date.parse("9999-12-31T14:59:00Z"), "9999-12-31 23:59（日本時間）"],
  // 1970 年より前（負の数）
  [Date.UTC(1969, 11, 31, 15, 0), "1970-01-01 00:00（日本時間）"],
];

for (const [ms, expected] of JST_CASES) {
  test(`U8 formatJst: ${new Date(ms).toISOString()} → ${expected}`, () => {
    assert.equal(admin.formatJst(ms), expected);
  });
}

test("U8 formatJst: 数でない・整数でない・Date で表せない・西暦 1〜9999 年の外は（形が合わない）", () => {
  for (const value of [
    undefined,
    null,
    "0",
    {},
    [],
    true,
    0n,
    Number.NaN,
    Number.POSITIVE_INFINITY,
    Number.NEGATIVE_INFINITY,
    1.5,
    8.64e15 + 1,
    -8.64e15 - 1,
    Number.MAX_SAFE_INTEGER,
    // 日本時間にすると西暦 10000 年・西暦 0 年になる
    Date.parse("9999-12-31T15:00:00Z"),
    Date.parse("0000-12-31T00:00:00Z"),
  ]) {
    assert.equal(admin.formatJst(value), "（形が合わない）", String(value));
  }
});

/**
 * 手元の時間帯（TZ）を一時的に変えて fn を流す。Node は process.env.TZ を書くと、時間帯を読み直す。
 * @param {string} tz
 * @param {() => void} fn
 */
function withTimeZone(tz, fn) {
  const had = Object.hasOwn(process.env, "TZ");
  const before = process.env.TZ;
  process.env.TZ = tz;
  try {
    fn();
  } finally {
    if (had) process.env.TZ = before;
    else delete process.env.TZ;
  }
}

test("U8 formatJst（対照）: この試験の中で TZ を変えると、ローカルの時刻は本当に変わる", () => {
  // これが変わらない環境だと、次の試験は「ローカルの getter を使っても緑」の空振りになる
  const hours = {};
  for (const tz of ["UTC", "America/Los_Angeles", "Asia/Tokyo"]) {
    withTimeZone(tz, () => {
      hours[tz] = new Date(0).getHours();
    });
  }
  assert.deepEqual(hours, { UTC: 0, "America/Los_Angeles": 16, "Asia/Tokyo": 9 });
});

test("U8 formatJst: 手元の時間帯（TZ）が何でも、同じ日本時間を出す", () => {
  for (const tz of ["UTC", "America/Los_Angeles", "Asia/Tokyo", "Pacific/Kiritimati", "Pacific/Pago_Pago"]) {
    withTimeZone(tz, () => {
      for (const [ms, expected] of JST_CASES) assert.equal(admin.formatJst(ms), expected, `${tz} ${ms}`);
    });
  }
});

/**
 * 手作りの、Timestamp に似たクラス（本物の firebase-admin は先頭の止めで読めない）。
 * 本物と同じく、seconds・nanoseconds は prototype の getter、toMillis はメソッド（ふつうのオブジェクトでない）。
 * postModerationCore.test.js の HandmadeTimestamp と同じ作り。
 */
class HandmadeTimestamp {
  #seconds;
  #nanoseconds;

  constructor(seconds, nanoseconds) {
    this.#seconds = seconds;
    this.#nanoseconds = nanoseconds;
  }

  get seconds() {
    return this.#seconds;
  }

  get nanoseconds() {
    return this.#nanoseconds;
  }

  toMillis() {
    return this.#seconds * 1000 + Math.floor(this.#nanoseconds / 1000000);
  }
}

/** 協定世界時の 2026-12-18 15:00:00 の秒（日本時間の 12/19 0 時） */
const MIDNIGHT_JST_SECONDS = Date.UTC(2026, 11, 18, 15, 0, 0) / 1000;

test("U8 formatTime: 記録の Timestamp を日本時間にする（ナノ秒は切り捨て・日付をまたぐ）", () => {
  assert.equal(admin.formatTime(new HandmadeTimestamp(MIDNIGHT_JST_SECONDS, 0)), "2026-12-19 00:00（日本時間）");
  assert.equal(admin.formatTime(new HandmadeTimestamp(MIDNIGHT_JST_SECONDS - 1, 999999999)), "2026-12-18 23:59（日本時間）");
  assert.equal(admin.formatTime(new HandmadeTimestamp(MIDNIGHT_JST_SECONDS + 59, 999999999)), "2026-12-19 00:00（日本時間）");
});

test("U8 formatTime: 欄が無ければ（無い）、読める時刻でなければ（形が合わない）。値は出さない", () => {
  assert.equal(admin.formatTime(undefined), "（無い）");
  for (const value of [
    null,
    0,
    MIDNIGHT_JST_SECONDS * 1000,
    "2026-12-19T00:00:00+09:00",
    new Date(MIDNIGHT_JST_SECONDS * 1000),
    // コンソールで書いた { seconds, nanoseconds } の map は、時刻でなく壊れた値（Core の readTime と同じ）
    { seconds: MIDNIGHT_JST_SECONDS, nanoseconds: 0 },
    { seconds: MIDNIGHT_JST_SECONDS, nanoseconds: 0, toMillis: () => MIDNIGHT_JST_SECONDS * 1000 },
    new HandmadeTimestamp(MIDNIGHT_JST_SECONDS, 1000000000),
    new HandmadeTimestamp(MIDNIGHT_JST_SECONDS, -1),
    new HandmadeTimestamp(MIDNIGHT_JST_SECONDS + 0.5, 0),
  ]) {
    assert.equal(admin.formatTime(value), "（形が合わない）", util.inspect(value));
  }
});

test("U8 formatTime: 読める時刻の判定は Core の readTime と同じ（今の結果・期限の判定と食い違わない）", () => {
  const core = require("./postModerationCore");
  const values = [
    undefined,
    null,
    { seconds: 1, nanoseconds: 0 },
    new HandmadeTimestamp(1, 0),
    new HandmadeTimestamp(1, 1000000000),
    new HandmadeTimestamp(1.5, 0),
  ];
  for (const value of values) {
    const readable = core.readTime(value) !== null;
    const formatted = admin.formatTime(value);
    assert.equal(readable, formatted !== "（形が合わない）" && formatted !== "（無い）", util.inspect(value));
  }
});

// MARK: - 記録の値の出し方（作業 3.2・要件 8.6）

test("shown: 形が合えばそのまま、欄が無ければ（無い）、ほかは（形が合わない）。null は「無い」でない", () => {
  const { isPrintableId } = soratomoAdmin;
  assert.equal(admin.shown(UID, isPrintableId), UID);
  assert.equal(admin.shown(POST, isPrintableId), POST);
  assert.equal(admin.shown(undefined, isPrintableId), "（無い）");
  for (const value of [null, "", "aa/aa", "aa aa", "a".repeat(129), 123, {}, ["aaaa"], "目印のキャプション"]) {
    assert.equal(admin.shown(value, isPrintableId), "（形が合わない）", util.inspect(value));
  }
});

test("isVisibility・isReviewResult: 決まった 3 種類だけ", () => {
  for (const value of ["public", "followers", "private"]) assert.equal(admin.isVisibility(value), true, value);
  for (const value of ["no_violation", "violation", "hold"]) assert.equal(admin.isReviewResult(value), true, value);
  for (const value of ["PUBLIC", "public ", "", null, undefined, ["public"], "pending", "constructor"]) {
    assert.equal(admin.isVisibility(value), false, util.inspect(value));
    assert.equal(admin.isReviewResult(value), false, util.inspect(value));
  }
  assert.equal(admin.shown("followers", admin.isVisibility), "followers");
  assert.equal(admin.shown("friends", admin.isVisibility), "（形が合わない）");
});

test("isShowableFileName: 英数字と「.」「_」「-」だけ", () => {
  for (const value of ["aaaa.jpg", "a_b-c.JPEG", "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.jpg"]) {
    assert.equal(admin.isShowableFileName(value), true, value);
  }
  for (const value of ["", "a b.jpg", "写真.jpg", "a/b.jpg", "a%2Fb.jpg", "a?token=x", "a".repeat(129), null, 1]) {
    assert.equal(admin.isShowableFileName(value), false, util.inspect(value));
  }
});

test("reasonLabel: 通報の知らせと同じ表示名。表に無い値は出さない（プロトタイプの名前も）", () => {
  assert.deepEqual(
    ["inappropriate", "spam", "harassment", "copyright", "other"].map((value) => admin.reasonLabel(value)),
    ["不適切なコンテンツ", "スパム・迷惑行為", "嫌がらせ・誹謗中傷", "著作権侵害", "その他"]
  );
  assert.equal(admin.reasonLabel(undefined), "（無い）");
  for (const value of ["constructor", "__proto__", "toString", "hasOwnProperty", "SPAM", "", null, 1, "目印の理由"]) {
    assert.equal(admin.reasonLabel(value), "（形が合わない）", util.inspect(value));
  }
});

// MARK: - 自前のエラー（作業 3.2・要件 8.7）

test("PostAdminError: 文言は表のキーでしか選べない。知らないキー・自由な文は TypeError", () => {
  const err = new admin.PostAdminError("commandMissing");
  assert.ok(err instanceof Error);
  assert.equal(err.name, "PostAdminError");
  assert.equal(err.message, admin.ERROR_MESSAGES.commandMissing);
  assert.ok(Object.isFrozen(admin.ERROR_MESSAGES));
  for (const key of [undefined, null, "", "自由な文", "constructor", "__proto__", "toString", 1]) {
    assert.throws(() => new admin.PostAdminError(key), TypeError, util.inspect(key));
  }
});

test("errorKind: PostAdminError は表の文言を出す。message を後から書き換えても、表の文言のまま", () => {
  const err = new admin.PostAdminError("commandMissing");
  assert.equal(admin.errorKind(err), admin.ERROR_MESSAGES.commandMissing);
  err.message = "目印のエラー本文";
  assert.equal(admin.errorKind(err), admin.ERROR_MESSAGES.commandMissing);
});

test("errorKind（断る側）: 表と同じ文の、ふつうの Error・名前だけ似せた物は、本文を出さない", () => {
  const text = admin.ERROR_MESSAGES.commandMissing;
  assert.equal(admin.errorKind(new Error(text)), "Error");
  assert.equal(admin.errorKind({ name: "PostAdminError", key: "commandMissing", message: "目印" }), "PostAdminError");
  const plain = Object.assign(new Error("目印のエラー本文"), { name: "PostAdminError", key: "commandMissing" });
  assert.equal(admin.errorKind(plain), "PostAdminError");
});

test("main: 表に無いコマンドは、つながずに 1（loadDeps 0 回・プロトタイプから借りた処理も呼ばない）", async (t) => {
  const inherited = [];
  const load = fakeLoadDeps();
  const commands = Object.create({
    pending: async () => {
      inherited.push("pending");
      return { lines: [], exitCode: 0 };
    },
  });
  const { exitCode, out, err, other } = await runMain(t, ["pending"], { env: {}, loadDeps: load.fn, commands });
  assert.equal(exitCode, 1);
  assert.equal(load.calls.length, 0);
  assert.deepEqual(inherited, []);
  assert.deepEqual(out, []);
  assert.deepEqual(err, [`❌ 失敗しました: ${admin.ERROR_MESSAGES.commandMissing}`]);
  assert.deepEqual(other, []);
});

// MARK: - U21 出してはいけないものの目印（作業 3.2 で土台。コマンドを作るたびに U21_SCENES へ足す）

/** 目印の鍵（読み取り用の鍵の形。見ただけで作り物と分かる形にする） */
const MARKER_TOKEN = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";

/**
 * 出してはいけないものの目印（要件 8.5・design.md の U21）。どれも作り物。
 * キャプションなど利用者の書いた文・表示名・メールアドレス・写真の URL・鍵・位置・エラーの本文。
 * 位置は数なので、文字にした形で探す。
 */
const MARKERS = Object.freeze({
  caption: "目印のキャプション・夕焼けの空",
  frameCaption: "目印の額縁の一言",
  panelLabel: "目印のパネルの一言",
  hashtag: "目印のタグ",
  displayName: "目印の表示名さん",
  bio: "目印の自己紹介",
  email: "marker-user@example.invalid",
  phoneNumber: "+810000000000",
  photoUrl: `https://firebasestorage.googleapis.com/v0/b/demo-marker.appspot.com/o/marker.jpg?alt=media&token=${MARKER_TOKEN}`,
  thumbnailUrl: "https://firebasestorage.googleapis.com/v0/b/demo-marker.appspot.com/o/marker-thumb.jpg?alt=media",
  profilePhotoUrl: "https://example.invalid/marker-profile.jpg",
  token: MARKER_TOKEN,
  latitude: "35.6812345",
  longitude: "139.7671234",
  city: "目印の市",
  prefecture: "目印の県",
  landmark: "目印の空見台",
  errorText: "目印のエラー本文 /Users/someone/.config/gcloud/application_default_credentials.json",
});

/**
 * 目印を入れた投稿の文書（欄の名前はアプリの投稿と同じ・docs/firestore-schema.md）。作業 4〜8 の U21 の場面で使う。
 * @param {Object} [overrides]
 */
function markerPostData(overrides = {}) {
  return {
    userId: UID,
    images: [{ url: MARKERS.photoUrl, thumbnail: MARKERS.thumbnailUrl, width: 1, height: 1, order: 0 }],
    caption: MARKERS.caption,
    frameCaption: MARKERS.frameCaption,
    panelLabels: [MARKERS.panelLabel],
    hashtags: [MARKERS.hashtag],
    location: {
      latitude: Number(MARKERS.latitude),
      longitude: Number(MARKERS.longitude),
      city: MARKERS.city,
      prefecture: MARKERS.prefecture,
      landmark: MARKERS.landmark,
    },
    visibility: "public",
    likesCount: 0,
    commentsCount: 0,
    createdAt: new HandmadeTimestamp(MIDNIGHT_JST_SECONDS, 0),
    updatedAt: new HandmadeTimestamp(MIDNIGHT_JST_SECONDS, 0),
    ...overrides,
  };
}

/** 目印を入れた Auth のアカウント（偽の auth.getUser が返す物） */
function markerAuthUser() {
  return {
    uid: UID,
    disabled: false,
    email: MARKERS.email,
    displayName: MARKERS.displayName,
    photoURL: MARKERS.profilePhotoUrl,
    phoneNumber: MARKERS.phoneNumber,
  };
}

/** 目印を入れた users の文書（表示名・写真・自己紹介は Firestore の users にある） */
function markerUserData() {
  return { displayName: MARKERS.displayName, photoURL: MARKERS.profilePhotoUrl, bio: MARKERS.bio, postsCount: 1 };
}

/**
 * 目印の短い芯。全文だけを探すと、頭だけ・丸めた位置・鍵を外した URL・メールの @ より前、のような
 * 切り詰めた出し方を見落とすため、芯でも探す。どの目印にも芯が 1 つ以上入っている（試験で見る）。
 * 芯は、決まった文言・作り物の ID・日時の表示と重ならない（試験で見る）。
 */
const MARKER_CORES = Object.freeze({
  japaneseText: "目印",
  markerWord: "marker",
  emailDomain: "example.invalid",
  storageHost: "firebasestorage.googleapis.com",
  tokenHead: "bbbbbbbb",
  latitudeHead: "35.6",
  longitudeHead: "139.7",
  phoneHead: "+8100",
  credentialsPath: "/Users/someone",
});

/**
 * 出力の中に見つかった目印の名前（見つからなければ空の配列）。全文の目印と、芯（「芯:」で始まる名前）の両方で探す。
 * @param {string[]} texts
 * @returns {string[]}
 */
function findMarkers(texts) {
  const targets = [
    ...Object.entries(MARKERS),
    ...Object.entries(MARKER_CORES).map(([name, core]) => [`芯:${name}`, core]),
  ];
  return targets.filter(([, marker]) => texts.some((text) => text.includes(marker))).map(([name]) => name);
}

/**
 * U21 の場面。作業 4〜8 でコマンドを作ったら、そのコマンドの場面を 1 つ以上足す（足さないと「足し忘れの止め」が赤）。
 *   - argv: main に渡す引数
 *   - makeDeps: 目印入りの記録を返す偽の deps と、目印入りの記録を読んだ回数を返す reads を作る
 *     （reads が 0 なら、目印を読まずに終わった空振りなので赤にする）
 * @type {Array<{ label: string, argv: string[], makeDeps: () => { deps: Object, reads: () => number } }>}
 */
const U21_SCENES = [
  // 作業 4.1 show。偽の世界は、ファイルの終わりの fakeShowWorld（関数の宣言なので、ここから使える）
  {
    label: "show（通報あり・隠していない・目印入りの投稿とアカウント）",
    argv: ["show", POST],
    makeDeps: () => markerShowWorld({}),
  },
  {
    label: "show（隠した後・控えに目印のファイル名と知らない項目）",
    argv: ["show", POST],
    makeDeps: () => markerShowWorld({ hidden: true }),
  },
  {
    label: "show（アカウントが目印入りのエラーで読めない）",
    argv: ["show", POST],
    makeDeps: () => markerShowWorld({ account: { error: markerError() } }),
  },
  {
    label: "show（投稿の持ち主の欄が目印の文字）",
    argv: ["show", POST],
    makeDeps: () => markerShowWorld({ ownerOverride: MARKERS.displayName }),
  },
  // 作業 4.2 posts。偽の世界は、ファイルの終わりの markerPostsWorld
  {
    label: "posts（目印入りの投稿・目印の投稿 ID・目印入りの別の人の投稿）",
    argv: ["posts", POST],
    makeDeps: () => markerPostsWorld("list"),
  },
  {
    label: "posts（--uid に目印のメールアドレス）",
    argv: ["posts", "--uid", MARKERS.email],
    makeDeps: () => markerPostsWorld("email"),
  },
  {
    label: "posts（投稿の持ち主の欄が目印の文字）",
    argv: ["posts", POST],
    makeDeps: () => markerPostsWorld("owner"),
  },
  {
    label: "posts（一覧の問い合わせが目印入りのエラーで失敗）",
    argv: ["posts", POST],
    makeDeps: () => markerPostsWorld("queryError"),
  },
  // 作業 5.1 stop・unstop。偽の世界は、ファイルの終わりの markerStopWorld
  {
    label: "stop（目印入りの投稿・アカウント・通報。updateUser の答えも目印入り）",
    argv: ["stop", POST],
    makeDeps: () => markerStopWorld("stop"),
  },
  {
    label: "stop（通報の問い合わせが目印入りのエラーで失敗）",
    argv: ["stop", POST],
    makeDeps: () => markerStopWorld("stopQueryError"),
  },
  {
    label: "stop（updateUser が目印入りのエラーで失敗）",
    argv: ["stop", POST],
    makeDeps: () => markerStopWorld("stopUpdateError"),
  },
  {
    label: "stop（投稿の持ち主の欄が目印の文字）",
    argv: ["stop", POST],
    makeDeps: () => markerStopWorld("stopOwner"),
  },
  {
    label: "unstop（目印入りの投稿と、止めている目印入りのアカウント）",
    argv: ["unstop", POST],
    makeDeps: () => markerStopWorld("unstop"),
  },
  {
    label: "unstop（--uid に目印のメールアドレス）",
    argv: ["unstop", "--uid", MARKERS.email],
    makeDeps: () => markerStopWorld("unstopEmail"),
  },
  {
    label: "unstop（アカウントが目印入りのエラーで読めない）",
    argv: ["unstop", POST],
    makeDeps: () => markerStopWorld("unstopReadError"),
  },
  // 作業 5.3 hide。偽の世界は、ファイルの終わりの markerHideWorld
  {
    label: "hide（目印入りの投稿・目印のファイル名と鍵と属性の写真・別のバケットの URL）",
    argv: ["hide", POST],
    makeDeps: () => markerHideWorld("hide"),
  },
  {
    label: "hide（写す・読み直す・状態を書く・数え直すが目印入りのエラーで失敗）",
    argv: ["hide", POST],
    makeDeps: () => markerHideWorld("hideErrors"),
  },
  {
    label: "hide（投稿の持ち主の欄が目印の文字）",
    argv: ["hide", POST],
    makeDeps: () => markerHideWorld("hideOwner"),
  },
  {
    label: "hide（隠すトランザクションが目印入りのエラーで失敗）",
    argv: ["hide", POST],
    makeDeps: () => markerHideWorld("hideTxError"),
  },
  // 作業 5.4 takedown。偽の世界は、ファイルの終わりの markerTakedownWorld
  {
    label: "takedown（目印入りの投稿・写真・アカウント・通報。updateUser の答えも目印入り）",
    argv: ["takedown", POST],
    makeDeps: () => markerTakedownWorld("takedown"),
  },
  {
    label: "takedown（止める・写す・読み直す・状態を書く・数え直す・通報を読むが目印入りのエラーで失敗）",
    argv: ["takedown", POST],
    makeDeps: () => markerTakedownWorld("takedownErrors"),
  },
  {
    label: "takedown（アカウントが目印入りのエラーで読めない）",
    argv: ["takedown", POST],
    makeDeps: () => markerTakedownWorld("takedownReadError"),
  },
  {
    label: "takedown（投稿の持ち主の欄が目印の文字）",
    argv: ["takedown", POST],
    makeDeps: () => markerTakedownWorld("takedownOwner"),
  },
  {
    label: "takedown（隠すトランザクションが目印入りのエラーで失敗）",
    argv: ["takedown", POST],
    makeDeps: () => markerTakedownWorld("takedownTxError"),
  },
  // 作業 6.2 restore。偽の世界は、ファイルの終わりの markerRestoreWorld
  {
    label: "restore（目印入りの投稿・写真・控え・通報。写真のファイル名と鍵と属性に目印）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restore"),
  },
  {
    label: "restore（写真を戻す口が目印入りのエラーで失敗・控えに目印の置き場所）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restorePhotoErrors"),
  },
  {
    label: "restore（公開範囲のトランザクションが目印入りのエラーで失敗）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreTxError"),
  },
  {
    label: "restore（後始末の消す・一覧・数え直すが目印入りのエラーで失敗）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreCleanupErrors"),
  },
  {
    label: "restore（後始末の控えを消す・読み直すが目印入りのエラーで失敗）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreFinalErrors"),
  },
  {
    label: "restore（投稿の持ち主の欄が目印の文字）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreOwner"),
  },
  {
    label: "restore（判定の読み込みが目印入りのエラーで失敗）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreReadError"),
  },
  // 作業 6.3 restore --accept（合言葉が合う回は、出力から合言葉を取る別の試験「U21 restore --accept（合言葉が合う・目印入り）」）
  {
    label: "restore（中身が変わった・合言葉の行。目印入りのキャプションと、足された目印のファイル名の写真）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreAcceptOffer"),
  },
  {
    label: "restore --accept（合言葉が合わない・目印入りの投稿と写真）",
    argv: ["restore", POST, "--accept", WORD],
    makeDeps: () => markerRestoreWorld("restoreAcceptOffer"),
  },
  // 作業 8.1 delete の 1 回目。偽の世界は、ファイルの終わりの markerDeleteWorld
  {
    label: "delete（隠した後・目印入りの投稿と写真・控えの写真に無い目印のファイル名の物・形が合わない目印の URL）",
    argv: ["delete", POST],
    makeDeps: () => markerDeleteWorld("delete"),
  },
  {
    label: "delete（運営だけの場所の stat が目印入りのエラーで失敗）",
    argv: ["delete", POST],
    makeDeps: () => markerDeleteWorld("deleteStatError"),
  },
  {
    label: "delete（運営だけの場所の一覧が目印入りのエラーで失敗）",
    argv: ["delete", POST],
    makeDeps: () => markerDeleteWorld("deleteListError"),
  },
  // 作業 8.2 delete の 2 回目（合言葉が合う回は、出力から合言葉を取る別の試験「U21 delete --confirm（合言葉が合う・目印入り）」）
  {
    label: "delete --confirm（合言葉が合わない・目印入りの投稿と写真・控えの写真に無い目印のファイル名の物）",
    argv: ["delete", POST, "--confirm", WORD],
    makeDeps: () => markerDeleteWorld("deleteConfirm"),
  },
  // 作業 7.1 review。偽の世界は、ファイルの終わりの markerReviewWorld
  {
    label: "review（目印入りの通報と控え。保全中を外す回）",
    argv: ["review", POST, "--result", "no_violation"],
    makeDeps: () => markerReviewWorld("review"),
  },
  {
    label: "review（控えの読み込みが目印入りのエラーで失敗）",
    argv: ["review", POST, "--result", "violation"],
    makeDeps: () => markerReviewWorld("reviewGetError"),
  },
  {
    label: "review（通報の問い合わせが目印入りのエラーで失敗）",
    argv: ["review", POST, "--result", "violation"],
    makeDeps: () => markerReviewWorld("reviewQueryError"),
  },
  {
    label: "review（書き込みが目印入りのエラーで失敗）",
    argv: ["review", POST, "--result", "hold"],
    makeDeps: () => markerReviewWorld("reviewCommitError"),
  },
  // 作業 7.2 pending。偽の世界は、ファイルの終わりの markerPendingWorld
  {
    label: "pending（目印入りの控え・投稿・通報。形の合わない控えの ID と通報の投稿 ID）",
    argv: ["pending"],
    makeDeps: () => markerPendingWorld("pending"),
  },
  {
    label: "pending（控えの読み込みが目印入りのエラーで失敗）",
    argv: ["pending"],
    makeDeps: () => markerPendingWorld("pendingRecordsError"),
  },
  {
    label: "pending（通報の問い合わせが目印入りのエラーで失敗）",
    argv: ["pending"],
    makeDeps: () => markerPendingWorld("pendingReportsError"),
  },
  {
    label: "pending（投稿の文書の読み込みが目印入りのエラーで失敗）",
    argv: ["pending"],
    makeDeps: () => markerPendingWorld("pendingPostError"),
  },
];

for (const scene of U21_SCENES) {
  test(`U21: ${scene.label} の出力に、目印が 1 度も出ない`, async (t) => {
    const { deps, reads } = scene.makeDeps();
    const { out, err, other } = await runMain(t, scene.argv, { env: {}, loadDeps: () => deps });
    assert.ok(reads() > 0, "目印入りの記録を 1 度も読んでいない（空振り）");
    assert.deepEqual(findMarkers([...out, ...err, ...other]), [], scene.label);
  });
}

test("U21（足し忘れの止め）: 作ったコマンド（notBuiltYet でないもの）には、どれも U21 の場面がある", () => {
  // 作業 8 の後に notBuiltYet が無くなったら、全部のコマンドを「作ったもの」として数える形に直す
  const built = Object.keys(admin.COMMANDS).filter((name) => admin.COMMANDS[name] !== admin.notBuiltYet);
  const covered = new Set(U21_SCENES.map((scene) => scene.argv[0]));
  assert.deepEqual(
    built.filter((name) => !covered.has(name)),
    []
  );
});

test("U21（陽性対照）: 目印を出す偽のコマンドは、どの漏らし方でも走査で見つかる", async (t) => {
  const leaks = {
    lines: async () => ({ lines: [`キャプション: ${MARKERS.caption}`], exitCode: 0 }),
    linesJson: async () => ({ lines: [JSON.stringify(markerPostData().location)], exitCode: 0 }),
    consoleLogObject: async () => {
      console.log({ caption: MARKERS.caption, user: markerAuthUser() });
      return { lines: [], exitCode: 0 };
    },
    consoleError: async () => {
      console.error("url", MARKERS.photoUrl);
      return { lines: [], exitCode: 0 };
    },
    consoleWarn: async () => {
      console.warn(markerUserData());
      return { lines: [], exitCode: 0 };
    },
    consoleInfo: async () => {
      console.info(`緯度 ${Number(MARKERS.latitude)}`);
      return { lines: [], exitCode: 0 };
    },
    // 切り詰めた出し方（全文の目印では見つからない。芯で見つける）
    truncatedCaption: async () => ({ lines: [`キャプションの頭: ${MARKERS.caption.slice(0, 3)}`], exitCode: 0 }),
    roundedLocation: async () => ({ lines: [`位置: ${Number(MARKERS.latitude).toFixed(2)}`], exitCode: 0 }),
    urlWithoutToken: async () => ({ lines: [MARKERS.photoUrl.split("?")[0]], exitCode: 0 }),
    emailLocalPart: async () => ({ lines: [MARKERS.email.split("@")[0]], exitCode: 0 }),
  };
  for (const [how, leak] of Object.entries(leaks)) {
    const commands = { ...fakeCommands().table, pending: leak };
    const { out, err, other } = await runMain(t, ["pending"], { env: {}, loadDeps: () => ({}), commands });
    assert.notDeepEqual(findMarkers([...out, ...err, ...other]), [], how);
  }
});

/** 目印を本文・code・cause・ほかの項目に入れたエラー（code は形が合わない URL なので出ない） */
function markerError() {
  return Object.assign(new Error(`${MARKERS.errorText} ${MARKERS.photoUrl}`), {
    code: MARKERS.photoUrl,
    cause: new Error(MARKERS.caption),
    details: MARKERS.email,
    customData: { displayName: MARKERS.displayName, token: MARKERS.token },
  });
}

test("U21（エラーの道）: loadDeps・コマンドが目印入りのエラーで失敗しても、出るのは種類だけで 1", async (t) => {
  const altered = new admin.PostAdminError("commandMissing");
  altered.message = MARKERS.errorText;
  altered.cause = markerError();
  /** [説明, loadDeps, コマンド, 期待する err] */
  const cases = [
    [
      "loadDeps が投げる",
      () => {
        throw markerError();
      },
      null,
      "❌ 失敗しました: Error",
    ],
    [
      "コマンドが目印入りの Error で失敗する",
      () => ({}),
      async () => {
        throw markerError();
      },
      "❌ 失敗しました: Error",
    ],
    [
      "コマンドが文字を投げる",
      () => ({}),
      async () => {
        throw MARKERS.errorText;
      },
      "❌ 失敗しました: 不明なエラー",
    ],
    [
      "コマンドが、名前に目印を入れた物を投げる",
      () => ({}),
      async () => {
        throw { name: MARKERS.caption, message: MARKERS.errorText };
      },
      "❌ 失敗しました: 不明なエラー",
    ],
    [
      "コマンドが、本文を書き換えた PostAdminError を投げる",
      () => ({}),
      async () => {
        throw altered;
      },
      `❌ 失敗しました: ${admin.ERROR_MESSAGES.commandMissing}`,
    ],
  ];
  for (const [label, loadDeps, command, expectedErr] of cases) {
    const commands = fakeCommands().table;
    if (command) commands.pending = command;
    const { exitCode, out, err, other } = await runMain(t, ["pending"], { env: {}, loadDeps, commands });
    assert.equal(exitCode, 1, label);
    assert.deepEqual(err, [expectedErr], label);
    assert.deepEqual(other, [], label);
    // つながる前の失敗では、接続先の行も出ない
    assert.deepEqual(out, command ? ["🔌 接続先 Firebase プロジェクト: soramoyou-ios"] : [], label);
    assert.deepEqual(findMarkers([...out, ...err, ...other]), [], label);
  }
});

test("U21（目印入りの記録）: 投稿・アカウント・users の偽物に、エラーの本文以外の目印が全部入っている", () => {
  // 場面の偽物をこれらから作れば、どの目印も「読める所にある」ことになる（入っていない目印は、走査しても空振り）
  const all = util.inspect(
    { post: markerPostData(), user: markerAuthUser(), profile: markerUserData() },
    { depth: null, maxStringLength: null }
  );
  const missing = Object.keys(MARKERS).filter((name) => !findMarkers([all]).includes(name));
  assert.deepEqual(missing, ["errorText"]);
});

test("U21（芯）: どの目印にも芯が 1 つ以上入っている", () => {
  const cores = Object.values(MARKER_CORES);
  const withoutCore = Object.entries(MARKERS)
    .filter(([, marker]) => !cores.some((core) => marker.includes(core)))
    .map(([name]) => name);
  assert.deepEqual(withoutCore, []);
});

test("U21（芯・対照）: 芯は、決まった文言・作り物の ID・日時の表示と重ならない（走査が正しい出力を赤にしない）", async (t) => {
  const { err: usage } = await runMain(t, [], { env: {}, loadDeps: () => ({}) });
  const fixed = [
    ...usage,
    "🔌 接続先 Firebase プロジェクト: soramoyou-ios",
    `❌ 失敗しました: ${admin.ERROR_MESSAGES.commandMissing}`,
    ...Object.values(admin.ERROR_MESSAGES),
    (await admin.notBuiltYet({}, { command: "pending" })).lines[0],
    "（無い）",
    "（形が合わない）",
    POST,
    UID,
    WORD,
    ...JST_CASES.map(([, expected]) => expected),
    ...["inappropriate", "spam", "harassment", "copyright", "other"].map((value) => admin.reasonLabel(value)),
  ];
  assert.ok(usage.length > 0);
  assert.deepEqual(findMarkers(fixed), []);
});

test("U21（目印の形）: 目印の鍵と URL は、作り物と分かる形。投稿 ID・uid と取り違えない", () => {
  assert.match(MARKER_TOKEN, /^b{8}-b{4}-4b{3}-8b{3}-b{12}$/);
  for (const marker of Object.values(MARKERS)) {
    assert.equal(marker.includes(POST), false, marker);
    assert.equal(marker.includes(UID), false, marker);
  }
});

// MARK: - U21 の断る道（作業 9.1・要件 8.5〜8.7, 11.8）
//
// 上の U21_SCENES の後に、目印入りの記録を読んでから断る道を、断る理由ごとに足す（2026-12-25 利用者の決定）。
// hide・takedown は、形が合わない写真が無く 0 で済む回もここで見る（上の場面は、別のバケットの URL があるので 1）。
// 断る理由のうち、目印入りの記録を 1 つも読まずに断る道は、出しようが無いので場面を置かない:
//   show の「全部無い」・posts と unstop の「相手が分からない」（投稿も控えも無い）・delete の「消すものが見つからない」・
//   review の「書く所が無い」（通報も控えも無い）。pending には断る道が無い。
// ⚠️ 狙った道まで来たことは、終了コードと、出力のどこかの行に狙った文が入っていることだけで見る（丸ごと一致にしない）。

/**
 * 断る道と「済んで 0」の場面。
 *   - argv: main に渡す引数。関数なら、deps と「先に出た行」の配列を受けて引数を返す
 *     （合言葉を 1 回目の出力から取るとき。1 回目の出力も走査する）
 *   - exitCode・proof: 狙った道まで来たことの確かめ（proof は、出力のどれかの行に入っている文）
 * @type {Array<{ label: string, argv: string[]|((deps: Object, before: string[]) => Promise<string[]>),
 *   makeDeps: () => { deps: Object, reads: () => number }, exitCode: number, proof: string }>}
 */
const U21_REFUSAL_SCENES = [
  {
    label: "stop（投稿が無い・目印入りの控えと通報とアカウント）",
    argv: ["stop", POST],
    makeDeps: () => markerStopWorld("stopNoPost"),
    exitCode: 1,
    proof: "投稿の文書が無いので、何も止めない",
  },
  {
    label: "unstop（投稿の持ち主の欄が目印の文字）",
    argv: ["unstop", POST],
    makeDeps: () => markerStopWorld("stopOwner"),
    exitCode: 1,
    proof: "戻さない。手順書の 6 章",
  },
  {
    label: "unstop（アカウントが無い・「無い」の答えのエラーに目印）",
    argv: ["unstop", POST],
    makeDeps: () => markerStopWorld("unstopMissing"),
    exitCode: 1,
    proof: "アカウント: 無いので、戻すアカウントが無い",
  },
  {
    label: "hide（投稿が無い・目印入りの控え）",
    argv: ["hide", POST],
    makeDeps: () => markerHideWorld("hideNoPost"),
    exitCode: 1,
    proof: "投稿の文書が無いので、何も隠さない",
  },
  {
    label: "hide（形が合わない写真が無く、隠し終えて 0）",
    argv: ["hide", POST],
    makeDeps: () => markerHideWorld("hideClean"),
    exitCode: 0,
    proof: "まだのこと: 無い",
  },
  {
    label: "takedown（投稿が無い・目印入りの控えと通報とアカウント）",
    argv: ["takedown", POST],
    makeDeps: () => markerTakedownWorld("takedownNoPost"),
    exitCode: 1,
    proof: "投稿の文書が無いので、何も隠さず、何も止めない",
  },
  {
    label: "takedown（形が合わない写真が無く、止めて隠し終えて 0）",
    argv: ["takedown", POST],
    makeDeps: () => markerTakedownWorld("takedownClean"),
    exitCode: 0,
    proof: "まだのこと: 無い",
  },
  {
    label: "restore（保全中・通報の最後の結果）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreHeld"),
    exitCode: 1,
    proof: "今の結果が保全中なので、戻さない",
  },
  {
    label: "restore（保全中・控えだけ）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreHeldRecord"),
    exitCode: 1,
    proof: "今の結果が保全中なので、戻さない",
  },
  {
    label: "restore（隠した後に投稿の文書が消された）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restorePostMissing"),
    exitCode: 1,
    proof: "投稿の文書が無い（隠した後に消された）ので、戻さない",
  },
  {
    label: "restore --accept（要らない・中身が隠したときと同じ）",
    argv: ["restore", POST, "--accept", WORD],
    makeDeps: () => markerRestoreWorld("restore"),
    exitCode: 1,
    proof: "--accept は要らない（投稿の中身が、隠したときと同じ）",
  },
  {
    label: "restore（中身が変わった・足された写真の段が private）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreAcceptPrivatePath"),
    exitCode: 1,
    proof: "の置き場所の公開範囲が、戻す公開範囲（public）と違う",
  },
  {
    label: "restore（中身が変わった・公開範囲が public）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreAcceptPublic"),
    exitCode: 1,
    proof: "公開範囲が private でない",
  },
  {
    label: "restore（中身が変わった・別の人の目印のファイル名の写真の参照）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreAcceptForeign"),
    exitCode: 1,
    proof: "形が合わない写真の参照が 1 件",
  },
  {
    label: "delete（保全中・通報の最後の結果）",
    argv: ["delete", POST],
    makeDeps: () => markerDeleteWorld("deleteHeld"),
    exitCode: 1,
    proof: "今の結果が保全中なので、消さない",
  },
  {
    label: "delete（保全中・控えだけ）",
    argv: ["delete", POST],
    makeDeps: () => markerDeleteWorld("deleteHeldRecord"),
    exitCode: 1,
    proof: "今の結果が保全中なので、消さない",
  },
  {
    label: "delete（投稿の持ち主の欄が目印の文字）",
    argv: ["delete", POST],
    makeDeps: () => markerDeleteWorld("deleteOwner"),
    exitCode: 1,
    // DELETE_MALFORMED_TAIL はこの表より後で定義する定数なので、文の頭を直に書く
    proof: "消さない（一覧も合言葉も出さない）。手順書の 6 章",
  },
  {
    label: "delete --confirm（合言葉は合う・形が合わない写真があり --leave-skipped が無い）",
    argv: async (deps, before) => ["delete", POST, "--confirm", await u21DeleteWord(deps, before)],
    makeDeps: () => markerDeleteWorld("delete"),
    exitCode: 1,
    proof: "形が合わない写真があるので、--confirm だけでは消さない",
  },
  {
    label: "delete --confirm --leave-skipped（合言葉は合う・形が合わない写真が無いので要らない）",
    argv: async (deps, before) => ["delete", POST, "--confirm", await u21DeleteWord(deps, before), "--leave-skipped"],
    makeDeps: () => markerDeleteWorld("deleteConfirm"),
    exitCode: 1,
    proof: "--leave-skipped は要らない（形が合わない写真が無い）",
  },
  {
    label: "delete --confirm（合言葉は合う・隠すトランザクションの中で持ち主が変わり、手順 2 が断る）",
    argv: async (deps, before) => ["delete", POST, "--confirm", await u21DeleteWord(deps, before)],
    makeDeps: () => markerDeleteWorld("deleteConfirmOwnerMoved"),
    exitCode: 1,
    proof: "消さない（何も書いていない）。手順書の 6 章",
  },
  {
    label: "delete --confirm（合言葉は合う・隠すトランザクションの中で投稿の文書が無くなる）",
    argv: async (deps, before) => ["delete", POST, "--confirm", await u21DeleteWord(deps, before)],
    makeDeps: () => markerDeleteWorld("deleteConfirmPostGone"),
    exitCode: 1,
    proof: "一覧の後に投稿の文書が無くなったので、何も消さない",
  },
  {
    label: "delete --confirm（合言葉は合う・隠していない投稿で、隠した後に持ち主が一覧のときと違う）",
    argv: async (deps, before) => ["delete", POST, "--confirm", await u21DeleteWord(deps, before)],
    makeDeps: () => markerDeleteWorld("deleteConfirmUnhiddenOwnerMoved"),
    exitCode: 1,
    proof: "投稿の文書の持ち主が、一覧のときと違う",
  },
  {
    label: "delete --confirm（合言葉は合う・写真を消す間に、キャプションと名前が目印の項目が変わる）",
    argv: async (deps, before) => ["delete", POST, "--confirm", await u21DeleteWord(deps, before)],
    makeDeps: () => markerDeleteWorld("deleteConfirmChangedAtDocDelete"),
    exitCode: 1,
    proof: "投稿の文書: 消す直前に比べ直したら、一覧のときと違ったので",
  },
  {
    label: "delete --confirm（合言葉は合う・数え直しの間に控えの持ち主が変わる）",
    argv: async (deps, before) => ["delete", POST, "--confirm", await u21DeleteWord(deps, before)],
    makeDeps: () => markerDeleteWorld("deleteConfirmRecordOwnerMoved"),
    exitCode: 1,
    proof: "控え: 消さなかった（消す直前に読んだら、持ち主が違っていた）",
  },
  {
    label: "restore（壊れた結果・結果の値が目印の文字）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreHeldBroken"),
    exitCode: 1,
    proof: "今の結果を保全中として扱う",
  },
  {
    label: "restore --accept（要らない・戻した後）",
    argv: ["restore", POST, "--accept", WORD],
    // 戻した後の世界（後始末の失敗の口は、--accept の「要らない」で断るので呼ばれない）
    makeDeps: () => markerRestoreWorld("restoreCleanupErrors"),
    exitCode: 1,
    proof: "--accept は要らない（公開範囲はもう戻してあり",
  },
  {
    label: "restore（写真を写すときに、キャプションと名前が目印の項目が変わる・書く直前の比べ直し）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreChangedAtWrite"),
    exitCode: 1,
    proof: "公開範囲: 書く直前に比べ直したら、判定のときと違ったので",
  },
  {
    label: "restore（戻した後の後始末の間に、控えが書き直される）",
    argv: ["restore", POST],
    makeDeps: () => markerRestoreWorld("restoreRecordRewritten"),
    exitCode: 1,
    proof: "控え: 消さなかった（後始末の間に控えが変わっていた",
  },
];

/**
 * delete の 1 回目を流して合言葉を取る（出た行は before に足す＝走査の対象にする）。
 * @param {Object} deps
 * @param {string[]} before
 * @returns {Promise<string>}
 */
async function u21DeleteWord(deps, before) {
  const listed = await admin.cmdDelete(deps, { postId: POST, confirm: null, leaveSkipped: false });
  before.push(...listed.lines);
  const word = deleteWordOf(listed.lines);
  assert.match(word ?? "", /^[0-9a-f]{8}$/, listed.lines.join("\n"));
  return word;
}

for (const scene of U21_REFUSAL_SCENES) {
  test(`U21（断る道・作業 9.1）: ${scene.label} の出力に、目印が 1 度も出ない`, async (t) => {
    const { deps, reads } = scene.makeDeps();
    const before = [];
    const argv = typeof scene.argv === "function" ? await scene.argv(deps, before) : scene.argv;
    const { out, err, other, exitCode } = await runMain(t, argv, { env: {}, loadDeps: () => deps });
    const all = [...before, ...out, ...err, ...other];
    assert.ok(reads() > 0, "目印入りの記録を 1 度も読んでいない（空振り）");
    // 空振りでないこと: 狙った道まで来た回である
    assert.equal(exitCode, scene.exitCode, all.join("\n"));
    assert.ok(out.some((line) => line.includes(scene.proof)), `狙った文が無い: ${scene.proof}\n${all.join("\n")}`);
    assert.deepEqual(findMarkers(all), [], scene.label);
  });
}

test("U21（断る道・作業 9.1）: 引数の形で断るとき、目印入りの引数は使い方の出力に出ない（loadDeps もコマンドも 0 回で 2）", async (t) => {
  const cases = [
    ["show", MARKERS.caption],
    ["hide", MARKERS.photoUrl],
    ["unstop", "--uid", MARKERS.photoUrl],
    ["review", POST, "--result", MARKERS.landmark],
    ["delete", POST, "--confirm", MARKERS.token],
    ["restore", POST, "--accept", MARKERS.email],
    [MARKERS.displayName, POST],
    ["pending", MARKERS.city],
  ];
  for (const argv of cases) {
    const load = fakeLoadDeps();
    const commands = fakeCommands();
    const { exitCode, out, err, other } = await runMain(t, argv, { env: {}, loadDeps: load.fn, commands: commands.table });
    assert.equal(exitCode, 2, argv.join(" "));
    assert.equal(load.calls.length, 0, argv.join(" "));
    assert.equal(commands.calls.length, 0, argv.join(" "));
    assert.ok(err.some((line) => line.startsWith("使い方")), argv.join(" "));
    assert.deepEqual(findMarkers([...out, ...err, ...other]), [], argv.join(" "));
  }
});

test("U21（断る道・作業 9.1）: エミュレーターの変数の値が目印でも、出るのは変数の名前だけ（loadDeps もコマンドも 0 回で 1）", async (t) => {
  const envs = [
    { FIRESTORE_EMULATOR_HOST: MARKERS.photoUrl },
    { FIREBASE_STORAGE_EMULATOR_HOST: MARKERS.email, STORAGE_EMULATOR_HOST: MARKERS.errorText },
  ];
  for (const env of envs) {
    const load = fakeLoadDeps();
    const commands = fakeCommands();
    const { exitCode, out, err, other } = await runMain(t, ["show", POST], { env, loadDeps: load.fn, commands: commands.table });
    assert.equal(exitCode, 1, Object.keys(env).join(" "));
    assert.equal(load.calls.length, 0);
    assert.equal(commands.calls.length, 0);
    for (const name of Object.keys(env)) assert.ok(err.some((line) => line.includes(name)), name);
    assert.deepEqual(findMarkers([...out, ...err, ...other]), [], Object.keys(env).join(" "));
  }
});

test("main（断る側・引数の形・余る・作業 9.1）: 引数が余れば、使い方を出して 2。loadDeps もコマンドも 0 回（対照は「main（対照・引数の形）」）", async (t) => {
  const cases = [
    ["show", POST, POST],
    ["pending", POST],
    ["delete", POST, "--confirm", WORD, "--leave-skipped", POST],
    ["review", POST, "--result", "hold", "hold"],
  ];
  for (const argv of cases) {
    const load = fakeLoadDeps();
    const commands = fakeCommands();
    const { exitCode, err } = await runMain(t, argv, { env: {}, loadDeps: load.fn, commands: commands.table });
    assert.equal(exitCode, 2, argv.join(" "));
    assert.equal(load.calls.length, 0, argv.join(" "));
    assert.equal(commands.calls.length, 0, argv.join(" "));
    assert.ok(err.some((line) => line.startsWith("使い方")), argv.join(" "));
  }
});

// MARK: - 写真 1 枚を移す・戻す（作業 3.3・状態の表の手順・U9 の残り・E3）

/** 作り物の写真の組（元の場所と運営だけの場所）。今の形（公開範囲の段あり） */
const CURRENT_REF = Object.freeze({
  path: `posts/${UID}/public/aaaa.jpg`,
  heldPath: `moderation/${UID}/${POST}/posts/public/aaaa.jpg`,
});
/** 古い形（2026-01-16 より前の投稿。公開範囲の段が無い） */
const LEGACY_REF = Object.freeze({
  path: `posts/${UID}/aaab.jpg`,
  heldPath: `moderation/${UID}/${POST}/posts/aaab.jpg`,
});
const PHOTO_SHAPES = [
  ["今の形", CURRENT_REF],
  ["古い形", LEGACY_REF],
];

/** 作り物の読み取り用の鍵（見ただけで作り物と分かる形）。OTHER_TOKEN は「鍵が違う」場面に使う */
const PHOTO_TOKEN = "cccccccc-cccc-4ccc-8ccc-cccccccccccc";
const OTHER_TOKEN = "dddddddd-dddd-4ddd-8ddd-dddddddddddd";

/** 移した先のカスタム属性の期待（鍵は別名で持つ）と、戻した元の期待（鍵は前の名前・前の値） */
const HELD_CUSTOM = Object.freeze({ note: "seed", heldDownloadTokens: PHOTO_TOKEN });
const RESTORED_CUSTOM = Object.freeze({ note: "seed", firebaseStorageDownloadTokens: PHOTO_TOKEN });

/**
 * アプリが置いた写真（元の場所）に見立てた PhotoObject（stat が返す形）。鍵とほかのカスタム属性を持つ。
 * @param {string} path
 * @param {Object} [overrides]
 */
function appPhoto(path, overrides = {}) {
  return {
    path,
    generation: "111",
    size: 10,
    crc32c: "AAAAAA==",
    md5Hash: "AAAAAAAAAAAAAAAAAAAAAA==",
    headers: { contentType: "image/jpeg", cacheControl: "public, max-age=31536000" },
    custom: { ...RESTORED_CUSTOM },
    ...overrides,
  };
}

/**
 * 運営だけの場所へ移した後の写真（鍵は別名）。世代は元と別の値にする（消す世代の取り違えを見分けるため）。
 * @param {string} heldPath
 * @param {Object} [overrides]
 */
function heldPhoto(heldPath, overrides = {}) {
  return appPhoto(heldPath, { generation: "500", custom: { ...HELD_CUSTOM }, ...overrides });
}

/** オブジェクトから 1 つのキーを抜いた写し */
function omitKey(record, key) {
  const { [key]: _omitted, ...rest } = record;
  return rest;
}

/**
 * 偽のゲートウェイ（Storage を手元の Map で真似る）。呼ばれ方を calls に順に残す（stat は返した物も残す＝=== を見るため）。
 *   - stat: あれば写し（呼び手が書き換えても Map は変わらない）、無ければ null
 *   - copy: 元の世代が合わなければ "changed"、行き先があれば "exists"、それ以外は写して "copied"
 *           （写した先は、元の中身とヘッダー・渡された custom・新しい世代）
 *   - remove: 無ければ "absent"、世代が合わなければ "changed"、合えば消して "deleted"
 * hooks で口ごとに答えを差し替える（undefined を返せば、ふつうの動きに進む）。
 *   hooks.stat(path, n, world) の n は、その置き場所を読んだ回数（1 から）。投げれば、その失敗になる。
 *   hooks.copy(src, destPath, custom, world)・hooks.remove(path, generation, world) も同じ。
 *   world.realCopy(src, destPath, custom) で、ふつうの写しをその場で行える（送り直しの場面を作るため）
 * @param {Object[]} initial 最初に置いておく写真
 * @param {Object} [hooks]
 */
function fakePhotoWorld(initial = [], hooks = {}) {
  const store = new Map(initial.map((photo) => [photo.path, structuredClone(photo)]));
  const calls = [];
  const statCount = new Map();
  let nextGeneration = 900;
  const world = {
    store,
    calls,
    realCopy(src, destPath, custom) {
      const current = store.get(src.path);
      if (!current || current.generation !== src.generation) return "changed";
      if (store.has(destPath)) return "exists";
      store.set(destPath, {
        ...structuredClone(current),
        path: destPath,
        generation: String(nextGeneration++),
        custom: structuredClone(custom),
      });
      return "copied";
    },
  };
  world.photos = {
    async stat(path) {
      const n = (statCount.get(path) ?? 0) + 1;
      statCount.set(path, n);
      let result = hooks.stat ? await hooks.stat(path, n, world) : undefined;
      if (result === undefined) result = store.has(path) ? structuredClone(store.get(path)) : null;
      calls.push({ op: "stat", path, result });
      return result;
    },
    async list() {
      throw new Error("偽のゲートウェイ: 写真の手順は list を呼ばない");
    },
    async copy(src, destPath, custom) {
      calls.push({ op: "copy", src, destPath, custom: structuredClone(custom) });
      const hooked = hooks.copy ? await hooks.copy(src, destPath, custom, world) : undefined;
      return hooked !== undefined ? hooked : world.realCopy(src, destPath, custom);
    },
    async remove(path, generation) {
      calls.push({ op: "remove", path, generation });
      const hooked = hooks.remove ? await hooks.remove(path, generation, world) : undefined;
      if (hooked !== undefined) return hooked;
      const current = store.get(path);
      if (!current) return "absent";
      if (current.generation !== generation) return "changed";
      store.delete(path);
      return "deleted";
    },
  };
  return world;
}

/**
 * 呼ばれた順を、読める短い形にする（元＝元の場所・先＝運営だけの場所）。
 * @param {ReturnType<typeof fakePhotoWorld>} world
 * @param {{ path: string, heldPath: string }} ref
 * @returns {string[]}
 */
function opsOf(world, ref) {
  const label = (path) => (path === ref.path ? "元" : path === ref.heldPath ? "先" : "ほか");
  return world.calls.map((call) =>
    call.op === "copy" ? `copy ${label(call.src.path)}→${label(call.destPath)}` : `${call.op} ${label(call.path)}`
  );
}

/** 呼ばれた中に「元を消す」があるか（元を消す門の確かめ） */
function removedOriginal(world, ref) {
  return world.calls.some((call) => call.op === "remove" && call.path === ref.path);
}

/** 読み戻した物の中身を 1 項目ずつ壊す（移す・戻すの両方。どれでも「中身が違う」になる） */
const CONTENT_BREAKS = [
  ["大きさが違う", (p) => ({ ...p, size: p.size + 1 })],
  ["crc32c が違う", (p) => ({ ...p, crc32c: "BBBBBB==" })],
  ["md5Hash が違う（両方にある）", (p) => ({ ...p, md5Hash: "BBBBBBBBBBBBBBBBBBBBBB==" })],
];

/** 中身は同じまま、ヘッダーとカスタム属性を 1 項目ずつ壊す（移す・戻すの両方） */
const HEADER_AND_CUSTOM_BREAKS = [
  ["ヘッダーの値が違う", (p) => ({ ...p, headers: { ...p.headers, contentType: "image/png" } })],
  ["ヘッダーが 1 つ足りない", (p) => ({ ...p, headers: omitKey(p.headers, "cacheControl") })],
  ["ヘッダーが 1 つ多い", (p) => ({ ...p, headers: { ...p.headers, contentLanguage: "ja" } })],
  ["カスタム属性が 1 つ多い", (p) => ({ ...p, custom: { ...p.custom, extra: "x" } })],
  ["カスタム属性が 1 つ足りない", (p) => ({ ...p, custom: omitKey(p.custom, "note") })],
];

/** 移した先の鍵の壊し方（生の鍵は「先に鍵あり」の行へ行くので、finish の壊し方には入れない） */
const HELD_TOKEN_BREAKS = [
  ["別名の鍵の値が違う", (p) => ({ ...p, custom: { ...p.custom, heldDownloadTokens: OTHER_TOKEN } })],
  ["別名の鍵が無い", (p) => ({ ...p, custom: omitKey(p.custom, "heldDownloadTokens") })],
];

/** 戻した元の鍵の壊し方 */
const RESTORED_TOKEN_BREAKS = [
  ["鍵の値が違う", (p) => ({ ...p, custom: { ...p.custom, firebaseStorageDownloadTokens: OTHER_TOKEN } })],
  ["鍵が無い", (p) => ({ ...p, custom: omitKey(p.custom, "firebaseStorageDownloadTokens") })],
  ["別名の鍵が残っている", (p) => ({ ...p, custom: { ...p.custom, heldDownloadTokens: PHOTO_TOKEN } })],
];

// --- 移す（holdPhoto）

for (const [shape, ref] of PHOTO_SHAPES) {
  test(`3.3 移す（${shape}・元あり・先なし）: 読む → 写す → 読み戻す → 元を消す → 読み直す の順で moved。先は鍵なし・鍵は別名`, async () => {
    const world = fakePhotoWorld([appPhoto(ref.path)]);
    assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "moved" });
    assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先", "copy 元→先", "stat 先", "remove 元", "stat 元"]);
    // 写す元は、最初に読んだ物そのもの。消す世代も、最初に読んだ元の世代（stat の答えだけを渡す・利用者の決定）
    const firstStat = world.calls[0].result;
    const copyCall = world.calls.find((call) => call.op === "copy");
    const removeCall = world.calls.find((call) => call.op === "remove");
    assert.equal(copyCall.src, firstStat);
    assert.equal(removeCall.generation, "111");
    // 鍵の付け替え（U9 の残り）: 写しの custom に生の鍵が無く、同じ値を別名で持つ
    assert.deepEqual(copyCall.custom, HELD_CUSTOM);
    assert.equal(world.store.has(ref.path), false);
    assert.deepEqual(world.store.get(ref.heldPath).custom, HELD_CUSTOM);
  });
}

test("3.3 移す（元あり・先あり・同じ・先に鍵なし＝前の回が写した後で止まった）: 写さずに確かめて、元を消して moved", async () => {
  const ref = CURRENT_REF;
  const world = fakePhotoWorld([appPhoto(ref.path), heldPhoto(ref.heldPath)]);
  assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "moved" });
  assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先", "remove 元", "stat 元"]);
  assert.equal(world.calls[2].generation, "111");
});

test("3.3 移す（元あり・先あり・同じ・先に生の鍵あり）: 先をその世代で消して写し直し、元を消して moved。先に生の鍵は残らない", async () => {
  const ref = CURRENT_REF;
  const tokened = heldPhoto(ref.heldPath, { custom: { ...HELD_CUSTOM, firebaseStorageDownloadTokens: OTHER_TOKEN } });
  const world = fakePhotoWorld([appPhoto(ref.path), tokened]);
  assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "moved" });
  assert.deepEqual(opsOf(world, ref), [
    "stat 元",
    "stat 先",
    "remove 先",
    "copy 元→先",
    "stat 先",
    "remove 元",
    "stat 元",
  ]);
  assert.equal(world.calls[2].generation, "500");
  assert.deepEqual(world.store.get(ref.heldPath).custom, HELD_CUSTOM);
});

test("3.3 移す（元あり・先あり・中身が違う）: conflict。写さず、どちらも消さない", async () => {
  const ref = CURRENT_REF;
  const world = fakePhotoWorld([appPhoto(ref.path), heldPhoto(ref.heldPath, { crc32c: "BBBBBB==" })]);
  const before = structuredClone([...world.store]);
  assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "conflict" });
  assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先"]);
  assert.deepEqual([...world.store], before);
});

test("3.3 移す（元なし・先あり）は moved・（元なし・先なし）は missing。どちらも読むだけ", async () => {
  const ref = CURRENT_REF;
  const moved = fakePhotoWorld([heldPhoto(ref.heldPath)]);
  assert.deepEqual(await admin.holdPhoto(moved.photos, ref), { outcome: "moved" });
  assert.deepEqual(opsOf(moved, ref), ["stat 元", "stat 先"]);
  const missing = fakePhotoWorld([]);
  assert.deepEqual(await admin.holdPhoto(missing.photos, ref), { outcome: "missing" });
  assert.deepEqual(opsOf(missing, ref), ["stat 元", "stat 先"]);
});

test("3.3 移す: 写しの答えが exists（送り直しで 1 回目が通っていた）でも、読み戻しが期待どおりなら元を消して moved", async () => {
  const ref = CURRENT_REF;
  const world = fakePhotoWorld([appPhoto(ref.path)], {
    copy: (src, destPath, custom, w) => {
      w.realCopy(src, destPath, custom);
      return "exists";
    },
  });
  assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "moved" });
  assert.equal(removedOriginal(world, ref), true);
});

test("3.3 移す（E3・412 の代わり）: 写しの答えが exists で、行き先がほかの写真なら、上書きせず元も消さずに pending（mismatch）", async () => {
  const ref = CURRENT_REF;
  const world = fakePhotoWorld([appPhoto(ref.path)], {
    copy: (_src, destPath, _custom, w) => {
      w.store.set(destPath, heldPhoto(destPath, { crc32c: "BBBBBB==" }));
      return "exists";
    },
  });
  assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "pending", reason: "mismatch" });
  assert.equal(removedOriginal(world, ref), false);
  assert.equal(world.store.has(ref.path), true);
  assert.equal(world.store.get(ref.heldPath).crc32c, "BBBBBB==");
});

test("3.3 移す（E3）: 読んだ後に元が置き直されたら、写しは changed。元を消さずに pending（changed）", async () => {
  const ref = CURRENT_REF;
  const world = fakePhotoWorld([appPhoto(ref.path)], {
    copy: (_src, _destPath, _custom, w) => {
      w.store.get(ref.path).generation = "112";
      return undefined;
    },
  });
  assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "pending", reason: "changed" });
  assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先", "copy 元→先"]);
  assert.equal(world.store.has(ref.path), true);
});

test("3.3 移す（E3）: 写した後に元が置き直されたら、元を最初の世代で消そうとして changed。元を消さずに pending（changed）", async () => {
  const ref = CURRENT_REF;
  const world = fakePhotoWorld([appPhoto(ref.path)], {
    copy: (src, destPath, custom, w) => {
      const answer = w.realCopy(src, destPath, custom);
      w.store.get(ref.path).generation = "112";
      return answer;
    },
  });
  assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "pending", reason: "changed" });
  assert.equal(world.calls.find((call) => call.op === "remove").generation, "111");
  assert.equal(world.store.get(ref.path).generation, "112");
});

test("3.3 移す（E3）: 先に生の鍵があって、先を消す答えが changed なら、写さず元も消さずに pending（changed）", async () => {
  const ref = CURRENT_REF;
  const tokened = heldPhoto(ref.heldPath, { custom: { ...HELD_CUSTOM, firebaseStorageDownloadTokens: OTHER_TOKEN } });
  const world = fakePhotoWorld([appPhoto(ref.path), tokened], {
    remove: (path) => (path === ref.heldPath ? "changed" : undefined),
  });
  assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "pending", reason: "changed" });
  assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先", "remove 先"]);
});

test("3.3 移す: 元を消す答えが absent（もう無かった）なら、読み直して無ければ moved", async () => {
  const ref = CURRENT_REF;
  const world = fakePhotoWorld([appPhoto(ref.path)], {
    remove: (path, _generation, w) => {
      if (path !== ref.path) return undefined;
      w.store.delete(path);
      return "absent";
    },
  });
  assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "moved" });
});

test("3.3 移す: 元を消した後に読み直して、元の場所に写真があれば pending（remains）", async () => {
  const ref = CURRENT_REF;
  const world = fakePhotoWorld([appPhoto(ref.path)], {
    stat: (path, n) => (path === ref.path && n === 2 ? appPhoto(ref.path, { generation: "222" }) : undefined),
  });
  assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "pending", reason: "remains" });
  assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先", "copy 元→先", "stat 先", "remove 元", "stat 元"]);
});

test("3.3 移す: ゲートウェイの答えが知らない語なら、消せていない側に倒して pending（changed）。対照は上の各試験", async () => {
  const ref = CURRENT_REF;
  const tokened = heldPhoto(ref.heldPath, { custom: { ...HELD_CUSTOM, firebaseStorageDownloadTokens: OTHER_TOKEN } });
  const cases = [
    ["写しの答え", [appPhoto(ref.path)], { copy: () => "done" }, false],
    ["元を消す答え", [appPhoto(ref.path)], { remove: (path) => (path === ref.path ? null : undefined) }, true],
    ["先を消す答え", [appPhoto(ref.path), tokened], { remove: (path) => (path === ref.heldPath ? "ok" : undefined) }, false],
  ];
  for (const [label, initial, hooks, removeCalled] of cases) {
    const world = fakePhotoWorld(initial, hooks);
    assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "pending", reason: "changed" }, label);
    assert.equal(removedOriginal(world, ref), removeCalled, label);
    // 元を消す答えが知らない語のときは、読み直しへ進まない（消せたとみなさない）
    assert.equal(opsOf(world, ref).filter((op) => op === "stat 元").length, 1, label);
  }
});

test("3.3 移す: 読み戻した先が期待と 1 項目でも違えば、元を消さずに pending（mismatch）", async () => {
  const ref = CURRENT_REF;
  const breaks = [
    ...CONTENT_BREAKS,
    ...HEADER_AND_CUSTOM_BREAKS,
    ...HELD_TOKEN_BREAKS,
    ["生の鍵が付いている", (p) => ({ ...p, custom: { ...p.custom, firebaseStorageDownloadTokens: PHOTO_TOKEN } })],
    ["読み戻すと無い", () => null],
  ];
  for (const [label, breakIt] of breaks) {
    const world = fakePhotoWorld([appPhoto(ref.path)], {
      stat: (path, n, w) => (path === ref.heldPath && n === 2 ? breakIt(structuredClone(w.store.get(path))) : undefined),
    });
    assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "pending", reason: "mismatch" }, label);
    assert.equal(removedOriginal(world, ref), false, label);
    assert.equal(world.store.has(ref.path), true, label);
  }
});

test("3.3 移す（対照）: md5Hash は両方にあるときだけ比べる。読み戻した先に md5Hash が無ければ、ほかが同じなら moved", async () => {
  const ref = CURRENT_REF;
  const world = fakePhotoWorld([appPhoto(ref.path)], {
    stat: (path, n, w) => (path === ref.heldPath && n === 2 ? { ...structuredClone(w.store.get(path)), md5Hash: null } : undefined),
  });
  assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "moved" });
});

test("3.3 移す（元あり・先あり・同じ・先に鍵なし）: 先のヘッダー・カスタム属性・別名の鍵が期待と違えば、元を消さずに pending（mismatch）", async () => {
  const ref = CURRENT_REF;
  for (const [label, breakIt] of [...HEADER_AND_CUSTOM_BREAKS, ...HELD_TOKEN_BREAKS]) {
    const world = fakePhotoWorld([appPhoto(ref.path), breakIt(heldPhoto(ref.heldPath))]);
    assert.deepEqual(await admin.holdPhoto(world.photos, ref), { outcome: "pending", reason: "mismatch" }, label);
    assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先"], label);
  }
});

test("3.3 移す: ゲートウェイが投げたら同じエラーを投げる。元を消す前の失敗なら、元を消していない", async () => {
  const ref = CURRENT_REF;
  /** [どこで投げるか, hooks, 元を消す口まで届くか] */
  const points = [
    ["元を読む", (boom) => ({ stat: (path, n) => (path === ref.path && n === 1 ? Promise.reject(boom) : undefined) }), false],
    ["先を読む", (boom) => ({ stat: (path, n) => (path === ref.heldPath && n === 1 ? Promise.reject(boom) : undefined) }), false],
    ["写す", (boom) => ({ copy: () => Promise.reject(boom) }), false],
    ["読み戻す", (boom) => ({ stat: (path, n) => (path === ref.heldPath && n === 2 ? Promise.reject(boom) : undefined) }), false],
    ["元を消す", (boom) => ({ remove: () => Promise.reject(boom) }), true],
    ["読み直す", (boom) => ({ stat: (path, n) => (path === ref.path && n === 2 ? Promise.reject(boom) : undefined) }), true],
  ];
  for (const [label, makeHooks, reachesRemove] of points) {
    const boom = Object.assign(new Error(`偽の失敗（${label}）`), { code: 503 });
    const world = fakePhotoWorld([appPhoto(ref.path)], makeHooks(boom));
    await assert.rejects(admin.holdPhoto(world.photos, ref), (err) => err === boom, label);
    assert.equal(removedOriginal(world, ref), reachesRemove, label);
  }
});

// --- 戻す（restorePhoto）

for (const [shape, ref] of PHOTO_SHAPES) {
  test(`3.3 戻す（${shape}・元なし・先あり）: 読む → 写す → 読み戻す で restored。鍵は前の名前・前の値。先は消さない`, async () => {
    const world = fakePhotoWorld([heldPhoto(ref.heldPath)]);
    assert.deepEqual(await admin.restorePhoto(world.photos, { ...ref, recordedState: "moved" }), {
      outcome: "restored",
    });
    assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先", "copy 先→元", "stat 元"]);
    const copyCall = world.calls.find((call) => call.op === "copy");
    assert.equal(copyCall.src, world.calls[1].result);
    assert.deepEqual(copyCall.custom, RESTORED_CUSTOM);
    assert.deepEqual(world.store.get(ref.path).custom, RESTORED_CUSTOM);
    assert.equal(world.store.has(ref.heldPath), true);
  });
}

test("3.3 戻す（元あり・先なし＝移す前に止まった分）: 何もせず restored", async () => {
  const ref = CURRENT_REF;
  const world = fakePhotoWorld([appPhoto(ref.path)]);
  assert.deepEqual(await admin.restorePhoto(world.photos, { ...ref, recordedState: "planned" }), {
    outcome: "restored",
  });
  assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先"]);
});

test("3.3 戻す（元あり・先あり・同じ）: 元の属性と鍵が、先から戻したときと同じなら、何もせず restored", async () => {
  const ref = CURRENT_REF;
  const world = fakePhotoWorld([appPhoto(ref.path), heldPhoto(ref.heldPath)]);
  assert.deepEqual(await admin.restorePhoto(world.photos, { ...ref, recordedState: "moved" }), {
    outcome: "restored",
  });
  assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先"]);
});

test("3.3 戻す（元あり・先あり・同じ）: 元のヘッダー・カスタム属性・鍵が期待と違えば、書かずに pending（mismatch）（作業 3.3 の前の利用者の決定）", async () => {
  const ref = CURRENT_REF;
  for (const [label, breakIt] of [...HEADER_AND_CUSTOM_BREAKS, ...RESTORED_TOKEN_BREAKS]) {
    const world = fakePhotoWorld([breakIt(appPhoto(ref.path)), heldPhoto(ref.heldPath)]);
    assert.deepEqual(
      await admin.restorePhoto(world.photos, { ...ref, recordedState: "moved" }),
      { outcome: "pending", reason: "mismatch" },
      label
    );
    assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先"], label);
  }
});

test("3.3 戻す（元あり・先あり・中身が違う）: conflict。何も書かない", async () => {
  const ref = CURRENT_REF;
  const world = fakePhotoWorld([appPhoto(ref.path), heldPhoto(ref.heldPath, { size: 11 })]);
  assert.deepEqual(await admin.restorePhoto(world.photos, { ...ref, recordedState: "moved" }), {
    outcome: "conflict",
  });
  assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先"]);
});

test("3.3 戻す（元なし・先なし）: 控えが missing なら absent（飛ばす）。それ以外の state は missing。どちらも読むだけ", async () => {
  const ref = CURRENT_REF;
  const cases = [
    ["missing", "absent"],
    ["planned", "missing"],
    ["moved", "missing"],
    [undefined, "missing"],
    [null, "missing"],
    ["MISSING", "missing"],
  ];
  for (const [recordedState, outcome] of cases) {
    const world = fakePhotoWorld([]);
    assert.deepEqual(await admin.restorePhoto(world.photos, { ...ref, recordedState }), { outcome }, String(recordedState));
    assert.deepEqual(opsOf(world, ref), ["stat 元", "stat 先"], String(recordedState));
  }
});

test("3.3 戻す: 写しの答えが exists でも、読み戻しが期待どおりなら restored。ほかの写真なら pending（mismatch）", async () => {
  const ref = CURRENT_REF;
  const retried = fakePhotoWorld([heldPhoto(ref.heldPath)], {
    copy: (src, destPath, custom, w) => {
      w.realCopy(src, destPath, custom);
      return "exists";
    },
  });
  assert.deepEqual(await admin.restorePhoto(retried.photos, { ...ref, recordedState: "moved" }), {
    outcome: "restored",
  });
  const someoneElse = fakePhotoWorld([heldPhoto(ref.heldPath)], {
    copy: (_src, destPath, _custom, w) => {
      w.store.set(destPath, appPhoto(destPath, { crc32c: "BBBBBB==" }));
      return "exists";
    },
  });
  assert.deepEqual(await admin.restorePhoto(someoneElse.photos, { ...ref, recordedState: "moved" }), {
    outcome: "pending",
    reason: "mismatch",
  });
  assert.equal(someoneElse.store.get(ref.path).crc32c, "BBBBBB==");
});

test("3.3 戻す（E3）: 読んだ後に先が置き直されたら changed で pending（changed）。知らない答えも pending（changed）", async () => {
  const ref = CURRENT_REF;
  const changed = fakePhotoWorld([heldPhoto(ref.heldPath)], {
    copy: (_src, _destPath, _custom, w) => {
      w.store.get(ref.heldPath).generation = "501";
      return undefined;
    },
  });
  assert.deepEqual(await admin.restorePhoto(changed.photos, { ...ref, recordedState: "moved" }), {
    outcome: "pending",
    reason: "changed",
  });
  assert.equal(changed.store.has(ref.path), false);
  const unknown = fakePhotoWorld([heldPhoto(ref.heldPath)], { copy: () => "ok" });
  assert.deepEqual(await admin.restorePhoto(unknown.photos, { ...ref, recordedState: "moved" }), {
    outcome: "pending",
    reason: "changed",
  });
});

test("3.3 戻す: 読み戻した元が期待と 1 項目でも違えば pending（mismatch）", async () => {
  const ref = CURRENT_REF;
  const breaks = [...CONTENT_BREAKS, ...HEADER_AND_CUSTOM_BREAKS, ...RESTORED_TOKEN_BREAKS, ["読み戻すと無い", () => null]];
  for (const [label, breakIt] of breaks) {
    const world = fakePhotoWorld([heldPhoto(ref.heldPath)], {
      stat: (path, n, w) => (path === ref.path && n === 2 ? breakIt(structuredClone(w.store.get(path))) : undefined),
    });
    assert.deepEqual(
      await admin.restorePhoto(world.photos, { ...ref, recordedState: "moved" }),
      { outcome: "pending", reason: "mismatch" },
      label
    );
  }
});

test("3.3 戻す: どの場面でも remove を 1 回も呼ばない（先を消すのは後始末の仕事）", async () => {
  const ref = CURRENT_REF;
  const scenes = [
    [[heldPhoto(ref.heldPath)], {}],
    [[appPhoto(ref.path)], {}],
    [[appPhoto(ref.path), heldPhoto(ref.heldPath)], {}],
    [[appPhoto(ref.path), heldPhoto(ref.heldPath, { size: 11 })], {}],
    [[RESTORED_TOKEN_BREAKS[0][1](appPhoto(ref.path)), heldPhoto(ref.heldPath)], {}],
    [[], {}],
  ];
  for (const [initial, hooks] of scenes) {
    const world = fakePhotoWorld(initial, hooks);
    await admin.restorePhoto(world.photos, { ...ref, recordedState: "moved" });
    assert.equal(
      world.calls.some((call) => call.op === "remove"),
      false
    );
  }
});

test("3.3 戻す: ゲートウェイが投げたら、同じエラーのまま投げる", async () => {
  const ref = CURRENT_REF;
  const points = [
    ["元を読む", (boom) => ({ stat: (path, n) => (path === ref.path && n === 1 ? Promise.reject(boom) : undefined) })],
    ["先を読む", (boom) => ({ stat: (path, n) => (path === ref.heldPath && n === 1 ? Promise.reject(boom) : undefined) })],
    ["写す", (boom) => ({ copy: () => Promise.reject(boom) })],
    ["読み戻す", (boom) => ({ stat: (path, n) => (path === ref.path && n === 2 ? Promise.reject(boom) : undefined) })],
  ];
  for (const [label, makeHooks] of points) {
    const boom = Object.assign(new Error(`偽の失敗（${label}）`), { code: 503 });
    const world = fakePhotoWorld([heldPhoto(ref.heldPath)], makeHooks(boom));
    await assert.rejects(admin.restorePhoto(world.photos, { ...ref, recordedState: "moved" }), (err) => err === boom, label);
  }
});

// --- 引数の組

test("3.3: path と heldPath が同じ写真の組でなければ、何も読まずに TypeError（文言は固定）。対照: 正しい組なら読む", async () => {
  const ref = CURRENT_REF;
  const wrong = [
    ["ゲートウェイが null", null, ref],
    ["引数が null", "world", null],
    ["path が文字列でない", "world", { path: 1, heldPath: ref.heldPath }],
    // originalPathOf は形の合わない heldPath に null を返すので、path も null だと「組が合う」に化ける
    ["path も heldPath の答えも null", "world", { path: null, heldPath: "moderation/x" }],
    ["heldPath がほかのファイル", "world", { path: ref.path, heldPath: ref.heldPath.replace("aaaa.jpg", "aaac.jpg") }],
    ["heldPath が古い形（path は今の形）", "world", { path: ref.path, heldPath: LEGACY_REF.heldPath }],
    ["heldPath が運営だけの場所の形でない", "world", { path: ref.path, heldPath: ref.path }],
    ["heldPath が無い", "world", { path: ref.path }],
  ];
  for (const fn of [admin.holdPhoto, admin.restorePhoto]) {
    for (const [label, gatewayKind, options] of wrong) {
      const world = fakePhotoWorld([appPhoto(ref.path)]);
      const gateway = gatewayKind === "world" ? world.photos : gatewayKind;
      await assert.rejects(
        fn(gateway, options),
        (err) => err instanceof TypeError && /^post-admin: 写真の手順の引数は/.test(err.message),
        `${fn.name}: ${label}`
      );
      assert.equal(world.calls.length, 0, `${fn.name}: ${label}`);
    }
    const world = fakePhotoWorld([appPhoto(ref.path)]);
    await fn(world.photos, { ...ref, recordedState: "moved" });
    assert.ok(world.calls.length > 0, `${fn.name}: 対照`);
  }
});

// --- 本物のゲートウェイを通す（U9 の残り・E3 の 412）

/**
 * 偽の bucket（@google-cloud/storage の Bucket の口のうち、ゲートウェイが使う物だけ）。手元の Map で真似て、
 * 写しと削除の要求を requests に残す。答えは本物と同じ形（404・412 は code が数値の Error）。
 *   - copy: 元の世代（file の第 2 引数の generation）が無ければ 404。ifGenerationMatch: 0 で行き先があれば 412。
 *           通れば、行き先は元の中身（大きさ・crc32c・md5Hash）と、要求で渡したヘッダーと metadata になる
 *   - delete: 無ければ 404。ifGenerationMatch が合わなければ 412
 * hooks.beforeCopy(store)・hooks.afterCopy(store) で、写しの前後に世界を変えられる（E3 の場面）。
 * @param {Record<string, Object>} objects 置き場所 → getMetadata の属性
 * @param {Object} [hooks]
 */
function fakeBucket(objects, hooks = {}) {
  const store = new Map(Object.entries(objects).map(([name, meta]) => [name, structuredClone(meta)]));
  const requests = { copy: [], delete: [] };
  let nextGeneration = 700;
  const statusError = (code) => Object.assign(new Error(`偽の bucket: ${code}`), { code });
  const bucket = {
    file(name, opts) {
      return {
        name,
        async getMetadata() {
          if (!store.has(name)) throw statusError(404);
          return [structuredClone(store.get(name))];
        },
        async copy(dest, options) {
          requests.copy.push({ source: name, sourceGeneration: opts?.generation, dest: dest.name, options: structuredClone(options) });
          if (hooks.beforeCopy) hooks.beforeCopy(store);
          const source = store.get(name);
          if (!source || source.generation !== opts?.generation) throw statusError(404);
          if (options?.preconditionOpts?.ifGenerationMatch === 0 && store.has(dest.name)) throw statusError(412);
          const { metadata, preconditionOpts: _preconditionOpts, ...headers } = options;
          store.set(dest.name, {
            name: dest.name,
            generation: String(nextGeneration++),
            size: source.size,
            crc32c: source.crc32c,
            md5Hash: source.md5Hash,
            ...headers,
            metadata,
          });
          if (hooks.afterCopy) hooks.afterCopy(store);
          return [dest, {}];
        },
        async delete(options) {
          requests.delete.push({ name, options: structuredClone(options) });
          const current = store.get(name);
          if (!current) throw statusError(404);
          if (options?.ifGenerationMatch !== undefined && current.generation !== options.ifGenerationMatch) {
            throw statusError(412);
          }
          store.delete(name);
          return [{}];
        },
      };
    },
    async getFiles() {
      throw new Error("偽の bucket: 写真の手順は一覧を呼ばない");
    },
  };
  return { bucket, store, requests };
}

/** 本物の getMetadata が返す形の属性（世代と大きさは文字列・カスタム属性は metadata の中） */
function bucketMeta(name, overrides = {}) {
  return {
    name,
    generation: "111",
    size: "10",
    crc32c: "AAAAAA==",
    md5Hash: "AAAAAAAAAAAAAAAAAAAAAA==",
    contentType: "image/jpeg",
    cacheControl: "public, max-age=31536000",
    metadata: { ...RESTORED_CUSTOM },
    ...overrides,
  };
}

test("3.3 U9 の残り（本物のゲートウェイ）: 移すときの写しの要求は、元の世代の固定・行き先の条件・ヘッダー・別名の鍵。消す要求は最初の世代", async () => {
  const ref = CURRENT_REF;
  const world = fakeBucket({ [ref.path]: bucketMeta(ref.path) });
  const photos = createPostPhotoGateway({ bucket: world.bucket });
  assert.deepEqual(await admin.holdPhoto(photos, ref), { outcome: "moved" });
  assert.equal(world.requests.copy.length, 1);
  const [copy] = world.requests.copy;
  assert.equal(copy.source, ref.path);
  assert.equal(copy.sourceGeneration, "111");
  assert.equal(copy.dest, ref.heldPath);
  assert.deepEqual(copy.options, {
    contentType: "image/jpeg",
    cacheControl: "public, max-age=31536000",
    metadata: HELD_CUSTOM,
    preconditionOpts: { ifGenerationMatch: 0 },
  });
  assert.equal(Object.hasOwn(copy.options.metadata, "firebaseStorageDownloadTokens"), false);
  assert.deepEqual(world.requests.delete, [{ name: ref.path, options: { ifGenerationMatch: "111" } }]);
  assert.equal(world.store.has(ref.path), false);
});

test("3.3 U9 の残り（本物のゲートウェイ）: 戻すときの写しの要求は、鍵を前の名前・前の値へ。削除の要求は出さない", async () => {
  const ref = CURRENT_REF;
  const world = fakeBucket({ [ref.heldPath]: bucketMeta(ref.heldPath, { generation: "500", metadata: { ...HELD_CUSTOM } }) });
  const photos = createPostPhotoGateway({ bucket: world.bucket });
  assert.deepEqual(await admin.restorePhoto(photos, { ...ref, recordedState: "moved" }), { outcome: "restored" });
  assert.equal(world.requests.copy.length, 1);
  assert.equal(world.requests.copy[0].sourceGeneration, "500");
  assert.deepEqual(world.requests.copy[0].options.metadata, RESTORED_CUSTOM);
  assert.equal(Object.hasOwn(world.requests.copy[0].options.metadata, "heldDownloadTokens"), false);
  assert.deepEqual(world.requests.delete, []);
});

test("3.3 E3（本物のゲートウェイ・412）: 写す直前に行き先へほかの写真が置かれたら、412 → 上書きせず元も消さずに pending（mismatch）", async () => {
  const ref = CURRENT_REF;
  const world = fakeBucket(
    { [ref.path]: bucketMeta(ref.path) },
    {
      beforeCopy: (store) => {
        if (!store.has(ref.heldPath)) store.set(ref.heldPath, bucketMeta(ref.heldPath, { generation: "600", crc32c: "BBBBBB==" }));
      },
    }
  );
  const photos = createPostPhotoGateway({ bucket: world.bucket });
  assert.deepEqual(await admin.holdPhoto(photos, ref), { outcome: "pending", reason: "mismatch" });
  assert.deepEqual(world.requests.delete, []);
  assert.equal(world.store.get(ref.heldPath).crc32c, "BBBBBB==");
  assert.equal(world.store.has(ref.path), true);
});

test("3.3 E3（本物のゲートウェイ・412）: 写した後に元が置き直されたら、最初の世代での削除が 412 → 元を消さずに pending（changed）", async () => {
  const ref = CURRENT_REF;
  const world = fakeBucket(
    { [ref.path]: bucketMeta(ref.path) },
    {
      afterCopy: (store) => {
        store.get(ref.path).generation = "112";
      },
    }
  );
  const photos = createPostPhotoGateway({ bucket: world.bucket });
  assert.deepEqual(await admin.holdPhoto(photos, ref), { outcome: "pending", reason: "changed" });
  assert.deepEqual(world.requests.delete, [{ name: ref.path, options: { ifGenerationMatch: "111" } }]);
  assert.equal(world.store.get(ref.path).generation, "112");
});

test("3.3 E3（本物のゲートウェイ）: 写す直前に元が置き直されたら（固定した世代が無い・404）、写さず元も消さずに pending（changed）", async () => {
  const ref = CURRENT_REF;
  const world = fakeBucket(
    { [ref.path]: bucketMeta(ref.path) },
    {
      beforeCopy: (store) => {
        store.get(ref.path).generation = "112";
      },
    }
  );
  const photos = createPostPhotoGateway({ bucket: world.bucket });
  assert.deepEqual(await admin.holdPhoto(photos, ref), { outcome: "pending", reason: "changed" });
  assert.equal(world.store.has(ref.heldPath), false);
  assert.deepEqual(world.requests.delete, []);
});

// --- 出してはいけないもの

test("3.3（目印）: 鍵・カスタム属性・置き場所に目印を入れても、答えと投げる文に目印が出ない", async () => {
  const ref = CURRENT_REF;
  const markerCustom = { firebaseStorageDownloadTokens: MARKERS.token, note: MARKERS.caption };
  const answers = [];
  const hold = fakePhotoWorld([appPhoto(ref.path, { custom: markerCustom })]);
  answers.push(await admin.holdPhoto(hold.photos, ref));
  const restore = fakePhotoWorld([heldPhoto(ref.heldPath, { custom: { note: MARKERS.caption, heldDownloadTokens: MARKERS.token } })]);
  answers.push(await admin.restorePhoto(restore.photos, { ...ref, recordedState: "moved" }));
  const mismatch = fakePhotoWorld([appPhoto(ref.path, { custom: markerCustom }), heldPhoto(ref.heldPath, { crc32c: "BBBBBB==" })]);
  answers.push(await admin.holdPhoto(mismatch.photos, ref));
  assert.deepEqual(answers.map((answer) => answer.outcome), ["moved", "restored", "conflict"]);
  // 引数の組が違うときの TypeError の文も、置き場所（目印入り）を入れない
  const markerPath = `posts/${UID}/public/${MARKERS.caption}.jpg`;
  const typeError = await admin.holdPhoto(fakePhotoWorld().photos, { path: markerPath, heldPath: ref.heldPath }).catch((err) => err);
  assert.ok(typeError instanceof TypeError);
  assert.deepEqual(findMarkers([JSON.stringify(answers), typeError.message, String(typeError)]), []);
});

// MARK: - アカウントの状態と、投稿数の数え直し（作業 3.4・design.md「post-admin」の readAccountState・recountPosts）

/** uid として通さない形（isUid の外。「/」入りは doc() で別の場所を指す） */
const BAD_UIDS = [
  ["空", ""],
  ["「/」入り", `${UID}/x`],
  ["129 文字", "a".repeat(129)],
  ["null", null],
  ["無い", undefined],
  ["数", 123],
];

/** uid の形が違うときの TypeError か（文言は固定） */
const isUidArgError = (err) => err instanceof TypeError && /^post-admin: アカウントと投稿数の手順の uid/.test(err.message);

// --- readAccountState

/**
 * 偽の Auth（readAccountState が使う getUser だけを持つ。updateUser などは持たない＝呼べば赤）。
 * 答えか失敗を 1 つ決めて渡す。呼ばれた uid を calls に残す。
 * @param {{ user?: unknown, error?: unknown }} behavior error があれば、その値で失敗する（null や文字も、そのまま投げる）
 */
function fakeAuth(behavior) {
  const calls = [];
  const auth = {
    async getUser(uid) {
      calls.push(uid);
      if (Object.hasOwn(behavior, "error")) throw behavior.error;
      return behavior.user;
    },
  };
  return { auth, calls };
}

test("3.4 readAccountState: disabled が false なら usable、true なら stopped。getUser は渡した uid で 1 回だけ", async () => {
  for (const [disabled, expected] of [
    [false, "usable"],
    [true, "stopped"],
  ]) {
    const { auth, calls } = fakeAuth({ user: { uid: UID, disabled } });
    assert.equal(await admin.readAccountState(auth, UID), expected);
    assert.deepEqual(calls, [UID]);
  }
});

test("3.4 readAccountState: getUser の失敗の code が auth/user-not-found のときだけ missing", async () => {
  const { auth, calls } = fakeAuth({ error: Object.assign(new Error("偽の失敗"), { code: "auth/user-not-found" }) });
  assert.equal(await admin.readAccountState(auth, UID), "missing");
  assert.deepEqual(calls, [UID]);
});

test("3.4 readAccountState（断る側）: ほかの失敗は「無い」と読まず、同じ失敗をそのまま投げる", async () => {
  /** [説明, 投げる値] どれも「アカウントが無い」の答えではない（似た語・似た数を含む） */
  const errors = [
    ["頭の無い user-not-found", Object.assign(new Error("偽の失敗"), { code: "user-not-found" })],
    ["大文字の code", Object.assign(new Error("偽の失敗"), { code: "AUTH/USER-NOT-FOUND" })],
    ["内部の失敗", Object.assign(new Error("偽の失敗"), { code: "auth/internal-error" })],
    ["数の 404", Object.assign(new Error("偽の失敗"), { code: 404 })],
    ["数の 5", Object.assign(new Error("偽の失敗"), { code: 5 })],
    ["本文にだけ、その語がある", new Error("auth/user-not-found")],
    ["code の無い失敗", new Error("偽の失敗")],
    ["その語を、文字のまま投げる", "auth/user-not-found"],
    ["null を投げる", null],
  ];
  for (const [label, error] of errors) {
    const { auth } = fakeAuth({ error });
    await assert.rejects(admin.readAccountState(auth, UID), (thrown) => thrown === error, label);
  }
});

test("3.4 readAccountState（断る側）: disabled が真偽値でない答えは、使える・止めているのどちらとも決めずに TypeError", async () => {
  const answers = [
    ["disabled が無い", { uid: UID }],
    ["文字の false", { uid: UID, disabled: "false" }],
    ["数の 0", { uid: UID, disabled: 0 }],
    ["数の 1", { uid: UID, disabled: 1 }],
    ["disabled が null", { uid: UID, disabled: null }],
    ["答えが null", null],
    ["答えが無い", undefined],
  ];
  for (const [label, user] of answers) {
    const { auth } = fakeAuth({ user });
    await assert.rejects(
      admin.readAccountState(auth, UID),
      (err) => err instanceof TypeError && /^post-admin: アカウントの disabled/.test(err.message),
      label
    );
  }
});

test("3.4 readAccountState（断る側）: uid の形が違えば、getUser を呼ばずに TypeError。対照: 正しい形なら呼ぶ", async () => {
  for (const [label, uid] of BAD_UIDS) {
    const { auth, calls } = fakeAuth({ user: { disabled: false } });
    await assert.rejects(admin.readAccountState(auth, uid), isUidArgError, label);
    assert.deepEqual(calls, [], label);
  }
  const { auth, calls } = fakeAuth({ user: { disabled: false } });
  assert.equal(await admin.readAccountState(auth, UID), "usable");
  assert.deepEqual(calls, [UID]);
});

test("3.4 readAccountState（目印）: 目印入りのアカウントでも、答えは閉じた語だけ。投げる文にも目印が出ない", async () => {
  const answer = await admin.readAccountState(fakeAuth({ user: markerAuthUser() }).auth, UID);
  assert.equal(answer, "usable");
  const uidError = await admin
    .readAccountState(fakeAuth({ user: markerAuthUser() }).auth, `${MARKERS.caption}/${MARKERS.email}`)
    .catch((err) => err);
  assert.ok(isUidArgError(uidError));
  const shapeError = await admin
    .readAccountState(fakeAuth({ user: { ...markerAuthUser(), disabled: MARKERS.caption } }).auth, UID)
    .catch((err) => err);
  assert.ok(shapeError instanceof TypeError);
  assert.deepEqual(findMarkers([answer, uidError.message, String(uidError), shapeError.message, String(shapeError)]), []);
});

// --- recountPosts

/** 本人でない作り物の uid（数え直しで数えてはいけない投稿の持ち主） */
const OTHER_UID = "cccccccccccccccccccccccccccc";

/**
 * 数え直しの試験の投稿（作り物）。数が全部違うように並べる（絞り込みを外す・取り違える壊し方で、数が変わるように）:
 *   本人の全部 7・本人の公開だけ 3・持ち主を見ない全部 9・持ち主を見ない公開だけ 5・記録の最初の値 40／41
 */
const RECOUNT_POSTS = Object.freeze([
  ...["public", "public", "public", "followers", "followers", "private"].map((visibility) => ({ userId: UID, visibility })),
  // 公開範囲の欄が無い投稿（公開には数えない。アプリの数え方と同じ）
  { userId: UID },
  { userId: OTHER_UID, visibility: "public" },
  { userId: OTHER_UID, visibility: "public" },
]);

/**
 * 本人の users と publicProfiles の記録。最初の postsCount は、数え直しの答え（7・3）と違う値にしておく。
 * @param {Array<"users"|"publicProfiles">} [which] 置く記録（既定は両方）
 */
function recountRecords(which = ["users", "publicProfiles"]) {
  const records = {};
  if (which.includes("users")) records[`users/${UID}`] = { postsCount: 40, bio: "種の自己紹介" };
  if (which.includes("publicProfiles")) records[`publicProfiles/${UID}`] = { postsCount: 41, displayName: "種の表示名" };
  return records;
}

/**
 * 偽の Firestore（recountPosts が使う口だけ）。
 *   - collection("posts").where(…).count().get() は、手元の投稿を where の条件で本当に絞って数える
 *   - doc().update() は、記録があれば中身に重ね、無ければ code が数の 5 の Error で失敗する（作らない。要確認 8 の実測と同じ答え）
 *   - 使わない口（set・create・delete・文書と問い合わせの get・add・batch・runTransaction など）は、呼ばれたら投げる
 *   - 呼ばれた口を calls に順に残す（where の中身・数えた条件・書いた置き場所と中身）
 * hooks で、失敗や形の違う数を差し込む: countError(filters)・countValue(n, filters)・updateError(docPath)
 * （どれも undefined を返せば、差し込まない）。
 * @param {{ posts?: Object[], records?: Record<string, Object>, hooks?: Object }} [options]
 */
function fakeFirestore({ posts = RECOUNT_POSTS, records = {}, hooks = {} } = {}) {
  const store = new Map(Object.entries(records).map(([docPath, data]) => [docPath, structuredClone(data)]));
  const calls = [];
  const forbidden = (name) => () => {
    throw new Error(`偽の Firestore: ${name} は、数え直しでは呼ばない口`);
  };
  const query = (collection, filters) => ({
    where(field, operator, value) {
      calls.push({ op: "where", collection, field, operator, value });
      return query(collection, [...filters, { field, operator, value }]);
    },
    count() {
      return {
        async get() {
          calls.push({ op: "count", collection, filters });
          const error = hooks.countError ? hooks.countError(filters) : undefined;
          if (error !== undefined) throw error;
          const matched =
            collection === "posts"
              ? posts.filter((post) => filters.every((f) => f.operator === "==" && post[f.field] === f.value)).length
              : 0;
          const count = hooks.countValue ? hooks.countValue(matched, filters) : matched;
          return { data: () => ({ count }) };
        },
      };
    },
    get: forbidden("問い合わせの get"),
    orderBy: forbidden("orderBy"),
    limit: forbidden("limit"),
    select: forbidden("select"),
  });
  const db = {
    collection(collection) {
      return {
        ...query(collection, []),
        doc(id) {
          const docPath = `${collection}/${id}`;
          return {
            path: docPath,
            async update(data) {
              calls.push({ op: "update", path: docPath, data: structuredClone(data) });
              const error = hooks.updateError ? hooks.updateError(docPath) : undefined;
              if (error !== undefined) throw error;
              if (!store.has(docPath)) throw Object.assign(new Error("偽の Firestore: 文書が無い"), { code: 5 });
              store.set(docPath, { ...store.get(docPath), ...data });
            },
            set: forbidden("set"),
            create: forbidden("create"),
            delete: forbidden("delete"),
            get: forbidden("文書の get"),
          };
        },
        add: forbidden("add"),
      };
    },
    doc: forbidden("db.doc"),
    batch: forbidden("batch"),
    runTransaction: forbidden("runTransaction"),
  };
  return { db, store, calls };
}

/** 書いた口だけを、置き場所と中身で並べる */
const updatesOf = (calls) => calls.filter((call) => call.op === "update").map(({ path, data }) => ({ path, data }));

/** 「文書が無い」に似ているが、要確認 8 で測った答え（数の 5）ではない失敗の code */
const NOT_NOT_FOUND_CODES = [
  ["文字の 5", "5"],
  ["数の 404", 404],
  ["not-found", "not-found"],
  ["NOT_FOUND", "NOT_FOUND"],
  ["権限（7）", 7],
  ["通信（14）", 14],
  ["code なし", undefined],
];

/** code を付けた偽の失敗（code が undefined なら、code の欄を持たない） */
const codedError = (code) => Object.assign(new Error("偽の失敗"), code === undefined ? {} : { code });

test("3.4 recountPosts: 本人の全部（7）を users に、公開だけ（3）を publicProfiles に書く。数え終えてから書き、書くのは postsCount だけ", async () => {
  const { db, store, calls } = fakeFirestore({ records: recountRecords() });
  assert.deepEqual(await admin.recountPosts(db, UID), { users: "updated", publicProfiles: "updated" });
  assert.deepEqual(store.get(`users/${UID}`), { postsCount: 7, bio: "種の自己紹介" });
  assert.deepEqual(store.get(`publicProfiles/${UID}`), { postsCount: 3, displayName: "種の表示名" });
  // 数えた条件は、アプリの recountPostsCount と同じ 2 つ（持ち主・持ち主＋公開）
  const userFilter = { field: "userId", operator: "==", value: UID };
  assert.deepEqual(
    calls.filter((call) => call.op === "count").map((call) => ({ collection: call.collection, filters: call.filters })),
    [
      { collection: "posts", filters: [userFilter] },
      { collection: "posts", filters: [userFilter, { field: "visibility", operator: "==", value: "public" }] },
    ]
  );
  // 書いたのは users → publicProfiles の順に、postsCount だけ
  assert.deepEqual(updatesOf(calls), [
    { path: `users/${UID}`, data: { postsCount: 7 } },
    { path: `publicProfiles/${UID}`, data: { postsCount: 3 } },
  ]);
  // 2 つとも数え終えてから書いている
  const ops = calls.map((call) => call.op);
  assert.ok(ops.lastIndexOf("count") < ops.indexOf("update"), "書いた後に数えている");
});

test("3.4 recountPosts: 記録が無い側は、作らずに no_record（失敗にしない）。ある側は数え直す（有無の組 4 通り）", async () => {
  const cases = [
    [["users", "publicProfiles"], { users: "updated", publicProfiles: "updated" }],
    [[], { users: "no_record", publicProfiles: "no_record" }],
    [["users"], { users: "updated", publicProfiles: "no_record" }],
    [["publicProfiles"], { users: "no_record", publicProfiles: "updated" }],
  ];
  for (const [which, expected] of cases) {
    const label = which.join("・") || "両方無い";
    const { db, store, calls } = fakeFirestore({ records: recountRecords(which) });
    assert.deepEqual(await admin.recountPosts(db, UID), expected, label);
    // 文書を新しく作っていない（置き場所の組が前と同じ）
    assert.deepEqual([...store.keys()].sort(), Object.keys(recountRecords(which)).sort(), label);
    if (which.includes("users")) assert.equal(store.get(`users/${UID}`).postsCount, 7, label);
    if (which.includes("publicProfiles")) assert.equal(store.get(`publicProfiles/${UID}`).postsCount, 3, label);
    // users が無くても、publicProfiles を書きに行く
    assert.deepEqual(
      updatesOf(calls).map((update) => update.path),
      [`users/${UID}`, `publicProfiles/${UID}`],
      label
    );
  }
});

test("3.4 recountPosts: 投稿が 0 件の人は、0 を書く（0 は形の合う件数）", async () => {
  const { db, store } = fakeFirestore({ posts: [], records: recountRecords() });
  assert.deepEqual(await admin.recountPosts(db, UID), { users: "updated", publicProfiles: "updated" });
  assert.equal(store.get(`users/${UID}`).postsCount, 0);
  assert.equal(store.get(`publicProfiles/${UID}`).postsCount, 0);
});

test("3.4 recountPosts: もう一度流しても、同じ値を書くだけ（文書は増えない）", async () => {
  const { db, store } = fakeFirestore({ records: recountRecords() });
  await admin.recountPosts(db, UID);
  const first = structuredClone(Object.fromEntries(store));
  assert.deepEqual(await admin.recountPosts(db, UID), { users: "updated", publicProfiles: "updated" });
  assert.deepEqual(Object.fromEntries(store), first);
});

test("3.4 recountPosts（断る側）: 書くときの失敗が数の 5 でなければ、「記録が無い」と読まずに同じ失敗を投げる。users で失敗したら publicProfiles は書かない", async () => {
  for (const [label, code] of NOT_NOT_FOUND_CODES) {
    for (const target of ["users", "publicProfiles"]) {
      const error = codedError(code);
      const { db, store, calls } = fakeFirestore({
        records: recountRecords(),
        hooks: { updateError: (docPath) => (docPath === `${target}/${UID}` ? error : undefined) },
      });
      await assert.rejects(admin.recountPosts(db, UID), (thrown) => thrown === error, `${label}・${target}`);
      assert.deepEqual(
        updatesOf(calls).map((update) => update.path),
        target === "users" ? [`users/${UID}`] : [`users/${UID}`, `publicProfiles/${UID}`],
        `${label}・${target}`
      );
      // 失敗した側は、前の値のまま
      assert.equal(store.get(`${target}/${UID}`).postsCount, target === "users" ? 40 : 41, `${label}・${target}`);
    }
  }
});

test("3.4 recountPosts（断る側）: 数えるのに失敗したら、code が 5 でも「記録が無い」と読まず、何も書かずに同じ失敗を投げる", async () => {
  for (const nth of [1, 2]) {
    for (const [label, code] of [["数の 5", 5], ...NOT_NOT_FOUND_CODES]) {
      const error = codedError(code);
      let seen = 0;
      const { db, calls } = fakeFirestore({
        records: recountRecords(),
        hooks: { countError: () => (++seen === nth ? error : undefined) },
      });
      await assert.rejects(admin.recountPosts(db, UID), (thrown) => thrown === error, `${nth} つ目・${label}`);
      assert.deepEqual(updatesOf(calls), [], `${nth} つ目・${label}`);
    }
  }
});

test("3.4 recountPosts（断る側）: 数えた件数が 0 以上の整数でなければ、何も書かずに TypeError", async () => {
  const values = [
    ["負の数", -1],
    ["小数", 1.5],
    ["文字", "7"],
    ["null", null],
    ["無い", undefined],
    ["NaN", Number.NaN],
    ["安全な整数の外", 2 ** 53],
    ["BigInt", 7n],
  ];
  for (const nth of [1, 2]) {
    for (const [label, value] of values) {
      let seen = 0;
      const { db, calls } = fakeFirestore({
        records: recountRecords(),
        hooks: { countValue: (matched) => (++seen === nth ? value : matched) },
      });
      await assert.rejects(
        admin.recountPosts(db, UID),
        (err) => err instanceof TypeError && /^post-admin: 数えた投稿の件数/.test(err.message),
        `${nth} つ目・${label}`
      );
      assert.deepEqual(updatesOf(calls), [], `${nth} つ目・${label}`);
    }
  }
});

test("3.4 recountPosts（断る側）: uid の形が違えば、何も読み書きせずに TypeError。対照: 正しい形なら数えて書く", async () => {
  for (const [label, uid] of BAD_UIDS) {
    const { db, calls } = fakeFirestore({ records: recountRecords() });
    await assert.rejects(admin.recountPosts(db, uid), isUidArgError, label);
    assert.deepEqual(calls, [], label);
  }
  const { db, calls } = fakeFirestore({ records: recountRecords() });
  await admin.recountPosts(db, UID);
  assert.equal(updatesOf(calls).length, 2);
});

test("3.4 recountPosts（目印）: 目印入りの記録でも、答えは閉じた語だけ。書くのは postsCount の数だけ。投げる文にも目印が出ない", async () => {
  const { db, calls } = fakeFirestore({
    records: { [`users/${UID}`]: markerUserData(), [`publicProfiles/${UID}`]: markerUserData() },
  });
  const answer = await admin.recountPosts(db, UID);
  assert.deepEqual(answer, { users: "updated", publicProfiles: "updated" });
  assert.deepEqual(
    updatesOf(calls).map((update) => update.data),
    [{ postsCount: 7 }, { postsCount: 3 }]
  );
  const uidError = await admin.recountPosts(db, `${MARKERS.caption}/x`).catch((err) => err);
  assert.ok(isUidArgError(uidError));
  assert.deepEqual(findMarkers([JSON.stringify(answer), uidError.message, String(uidError)]), []);
});

// MARK: - 4.1 show（U14・design.md「post-admin」の「show の細部」・要件 1.1〜1.8, 5.5）
//
// ⚠️ 偽物と種はどれも関数の宣言にする（上の U21_SCENES から、ファイルを読み終える前に呼ばれうるため）。

/** show の試験の今の時刻（日本時間の 12/19 3:00） */
function showNowMs() {
  return (MIDNIGHT_JST_SECONDS + 3 * 60 * 60) * 1000;
}

/** 日本時間の 12/19 0:00 から minutes 分後の時刻 */
function jstMidnightPlus(minutes) {
  return new HandmadeTimestamp(MIDNIGHT_JST_SECONDS + minutes * 60, 0);
}

/** 試験の Firestore のコンソールの場所（偽の deps の projectId は demo-show） */
function showConsoleUrl(...segments) {
  return `https://console.firebase.google.com/project/demo-show/firestore/databases/-default-/data/${segments
    .map((segment) => `~2F${segment}`)
    .join("")}`;
}

/** 試験の Storage のフォルダのコンソールの場所（偽の deps は demo-show・demo-show.appspot.com）。folder は「/」区切り */
function showFolderUrl(folder) {
  return `https://console.firebase.google.com/project/demo-show/storage/demo-show.appspot.com/files/${folder
    .split("/")
    .map((segment) => `~2F${segment}`)
    .join("")}`;
}

/** 出力の中の、Storage のフォルダの URL の行 */
function folderLinesOf(lines) {
  return lines.filter((line) => line.includes("/storage/"));
}

/** 次に流す 1 行の形 */
function showCommand(rest) {
  return `node scripts/post-admin.js ${rest}`;
}

/**
 * show の偽の世界。読む口だけを持ち、ほかの口（書く口・写真のゲートウェイ・updateUser・orderBy など）は
 * 呼ばれたら misuse に名前を残して投げる（どの試験でも misuse が空であることを見る＝書く口を 1 回も呼ばない）。
 *   - docs: { "posts/<id>": 中身, "moderationRecords/<id>": 中身 }。doc().get() はここから答える
 *   - reports: [{ data, createTime, updateTime }]。collection("reports").where(…).get() は、where の等式で本当に絞って答える
 *   - posts: [{ id, data }]（作業 4.2 の posts で足した）。collection("posts").where(…).get() も、等式で本当に絞って id 付きで答える
 *   - account: { user } か { error }（getUser の答え）
 *   - hooks: getError(path)・queryError(collection)（undefined なら差し込まない）・updateError（updateUser の失敗）
 *   - allowUpdateUser（作業 5.1 の stop・unstop で足した。既定は false＝今までどおり呼んだら misuse）:
 *     true なら updateUser を受け、reads に { op: "updateUser", uid, props } を残し（読みとの順番を見るため）、
 *     アカウントの disabled を書き換える（同じ 1 行の 2 回目が、本当に書かないことを見るため）。答えは書き換えた後のアカウント
 */
function fakeShowWorld({
  docs = {},
  reports = [],
  posts = [],
  account = { user: { uid: UID, disabled: false } },
  hooks = {},
  allowUpdateUser = false,
} = {}) {
  const reads = [];
  const misuse = [];
  const refuse =
    (name) =>
    (..._args) => {
      misuse.push(name);
      throw new Error(`偽の世界: ${name} は show では呼ばない口`);
    };
  const query = (collection, filters) => ({
    where(field, operator, value) {
      return query(collection, [...filters, { field, operator, value }]);
    },
    async get() {
      reads.push({ op: "query", collection, filters });
      const error = hooks.queryError ? hooks.queryError(collection) : undefined;
      if (error !== undefined) throw error;
      const sources = { reports, posts };
      const source = Object.hasOwn(sources, collection) ? sources[collection] : [];
      return {
        docs: source
          .filter((item) => filters.every((f) => f.operator === "==" && item.data[f.field] === f.value))
          .map((item) => ({ id: item.id, data: () => item.data, createTime: item.createTime, updateTime: item.updateTime })),
      };
    },
    orderBy: refuse("orderBy"),
    limit: refuse("limit"),
    select: refuse("select"),
    count: refuse("count"),
  });
  const db = {
    collection(collection) {
      return {
        ...query(collection, []),
        doc(id) {
          const path = `${collection}/${id}`;
          return {
            path,
            async get() {
              reads.push({ op: "get", path });
              const error = hooks.getError ? hooks.getError(path) : undefined;
              if (error !== undefined) throw error;
              const exists = Object.hasOwn(docs, path);
              return { exists, data: () => (exists ? docs[path] : undefined) };
            },
            set: refuse("set"),
            update: refuse("update"),
            create: refuse("create"),
            delete: refuse("delete"),
          };
        },
        add: refuse("add"),
      };
    },
    doc: refuse("db.doc"),
    batch: refuse("batch"),
    runTransaction: refuse("runTransaction"),
    getAll: refuse("getAll"),
  };
  // 種の account.user は書き換えない（書き換えるのは、この世界の中の写しだけ）
  let currentUser = account.user;
  const auth = {
    async getUser(uid) {
      reads.push({ op: "getUser", uid });
      if (Object.hasOwn(account, "error")) throw account.error;
      return currentUser;
    },
    updateUser: allowUpdateUser
      ? async (uid, props) => {
          reads.push({ op: "updateUser", uid, props });
          if (hooks.updateError !== undefined) throw hooks.updateError;
          currentUser = { ...currentUser, disabled: props.disabled };
          return currentUser;
        }
      : refuse("updateUser"),
  };
  const photos = {
    stat: refuse("photos.stat"),
    list: refuse("photos.list"),
    copy: refuse("photos.copy"),
    remove: refuse("photos.remove"),
  };
  const deps = {
    db,
    auth,
    photos,
    projectId: "demo-show",
    // 目印の URL のバケット（demo-marker…）と違い、目印の芯（marker）を含まない名前
    bucketName: "demo-show.appspot.com",
    nowMs: showNowMs,
    serverTimestamp: refuse("serverTimestamp"),
  };
  return { deps, reads, misuse };
}

/**
 * 通報 1 件の偽物（reports の文書の中身と、文書の作成時刻・更新時刻）。
 * updateTime を渡さなければ、作ったまま（作成時刻と同じ＝作った後に書かれていない）。
 */
function showReport(overrides = {}, createTime = jstMidnightPlus(0), updateTime = createTime) {
  return {
    data: {
      postId: POST,
      reporterId: "cccccccccccccccccccccccccccc",
      reportedUserId: UID,
      reason: "spam",
      createdAt: jstMidnightPlus(0),
      ...overrides,
    },
    createTime,
    updateTime,
  };
}

/** 作った後に結果の 2 項目を書いた通報の偽物（更新時刻は reviewedAt と同じ時刻にする） */
function showReviewedReport(result, reviewedAt) {
  return showReport({ reviewResult: result, reviewedAt }, jstMidnightPlus(0), reviewedAt);
}

/** 投稿の文書の偽物（今の形の写真 1 枚＝本体とサムネイルの置き場所） */
function showPost(overrides = {}) {
  return {
    userId: UID,
    visibility: "public",
    createdAt: jstMidnightPlus(-60),
    images: [{ storagePath: `posts/${UID}/public/aaaa.jpg`, thumbnailStoragePath: `thumbnails/${UID}/public/aaaa.jpg` }],
    ...overrides,
  };
}

/** 控えの偽物（隠している。本体は移した・サムネイルはまだ） */
function showRecord(overrides = {}) {
  return {
    postId: POST,
    ownerId: UID,
    originalVisibility: "public",
    hiddenAt: jstMidnightPlus(30),
    fieldHashes: {},
    photos: [
      { path: `posts/${UID}/public/aaaa.jpg`, state: "moved" },
      { path: `thumbnails/${UID}/public/aaaa.jpg`, state: "planned" },
    ],
    skippedCount: 0,
    ...overrides,
  };
}

/**
 * U21 の show の場面の世界。投稿・通報・控え・アカウントに目印を入れる。
 * 写真は、目印の URL（別のバケットなので形が合わない）・出してよいファイル名・目印のファイル名の 3 つ。
 */
function markerShowWorld({ hidden = false, account = { user: markerAuthUser() }, ownerOverride } = {}) {
  const post = markerPostData({
    images: [
      ...markerPostData().images,
      { storagePath: `posts/${UID}/public/aaaa-show.jpg` },
      { storagePath: `posts/${UID}/public/${MARKERS.caption}.jpg` },
    ],
    ...(ownerOverride === undefined ? {} : { userId: ownerOverride }),
    ...(hidden ? { visibility: "private" } : {}),
  });
  const docs = { [`posts/${POST}`]: post };
  if (hidden) {
    docs[`moderationRecords/${POST}`] = showRecord({
      photos: [
        { path: `posts/${UID}/public/aaaa-show.jpg`, state: "moved" },
        { path: `posts/${UID}/public/${MARKERS.caption}.jpg`, state: "moved" },
        { path: `posts/${UID}/public/${MARKERS.landmark}.jpg`, state: "planned" },
        { path: MARKERS.photoUrl, state: "moved" },
      ],
      note: MARKERS.bio,
    });
  }
  const reports = [
    showReport({ reason: MARKERS.caption, reportedUserId: MARKERS.email, detail: MARKERS.landmark }),
    showReport({ reason: "spam", createdAt: { seconds: 1, nanoseconds: 0, note: MARKERS.city } }),
  ];
  const world = fakeShowWorld({ docs, reports, account });
  return { deps: world.deps, reads: () => world.reads.length };
}

/** cmdShow を偽の世界で流す */
async function runShow(world) {
  return admin.cmdShow(world.deps, { postId: POST });
}

/** 「次に流す 1 行:」より後の行 */
function nextLinesOf(lines) {
  return lines.slice(lines.indexOf("次に流す 1 行:") + 1);
}

test("U14 show（偽物の陽性対照）: 書く口・写真の口・updateUser・orderBy は、呼ばれたら misuse に残して投げる", async () => {
  const { deps, misuse } = fakeShowWorld();
  await assert.rejects(async () => deps.photos.stat("x"));
  await assert.rejects(async () => deps.db.collection("posts").doc(POST).update({}));
  await assert.rejects(async () => deps.auth.updateUser(UID, { disabled: true }));
  await assert.rejects(async () => deps.db.collection("reports").orderBy("createdAt"));
  assert.deepEqual(misuse, ["photos.stat", "update", "updateUser", "orderBy"]);
});

test("U14 show（通報あり・隠していない）: 決まった行を出して 0。読むのは文書 2 つ・通報の等式だけ・アカウント。書く口は 0 回", async () => {
  const world = fakeShowWorld({
    docs: { [`posts/${POST}`]: showPost() },
    reports: [
      // 受け付けた時刻は作成時刻（createdAt は既定の 00:00 のまま）
      showReport({ reason: "spam" }, jstMidnightPlus(10)),
      showReport({ reason: "inappropriate" }),
      showReport({ postId: "dddddddd-dddd-4ddd-8ddd-dddddddddddd", reason: "other" }),
    ],
  });
  const { lines, exitCode } = await runShow(world);
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    "通報: 2 件",
    "  - 不適切なコンテンツ・受け付けた時刻: 2026-12-19 00:00（日本時間）",
    "  - スパム・迷惑行為・受け付けた時刻: 2026-12-19 00:10（日本時間）",
    "期限: 2026-12-20 00:00（日本時間）・残り 21 時間 0 分",
    "今の結果: まだ無い",
    "投稿の文書: あり",
    "  作成日時: 2026-12-18 23:00（日本時間）",
    "  公開範囲: public",
    "  写真: 1 枚",
    "隠しているか: 隠していない",
    `持ち主（uid）: ${UID}`,
    "アカウント: 使える",
    "コンソールの場所:",
    `  投稿の文書: ${showConsoleUrl("posts", POST)}`,
    "写真の置き場所（Storage。道具は写真を開かない）:",
    `  - posts/${UID}/public/aaaa.jpg`,
    `  - thumbnails/${UID}/public/aaaa.jpg`,
    "写真のフォルダ（コンソール）:",
    `  - https://console.firebase.google.com/project/demo-show/storage/demo-show.appspot.com/files/~2Fposts~2F${UID}~2Fpublic`,
    `  - https://console.firebase.google.com/project/demo-show/storage/demo-show.appspot.com/files/~2Fthumbnails~2F${UID}~2Fpublic`,
    "次に流す 1 行:",
    `  違反なら（隠す＋止める）: ${showCommand(`takedown ${POST}`)}`,
    `  違反でなければ（結果を書く）: ${showCommand(`review ${POST} --result no_violation`)}`,
  ]);
  assert.deepEqual(world.reads, [
    { op: "get", path: `posts/${POST}` },
    { op: "get", path: `moderationRecords/${POST}` },
    { op: "query", collection: "reports", filters: [{ field: "postId", operator: "==", value: POST }] },
    { op: "getUser", uid: UID },
  ]);
  assert.deepEqual(world.misuse, []);
});

test("U14 show（通報なし・要件 1.6）: 0 件と出し、期限の行は出さない。違反でなければ流すものは無い", async () => {
  const world = fakeShowWorld({ docs: { [`posts/${POST}`]: showPost() } });
  const { lines, exitCode } = await runShow(world);
  assert.equal(exitCode, 0);
  assert.ok(lines.includes("通報: 0 件（この投稿への通報は無い）"));
  assert.equal(lines.some((line) => line.startsWith("期限")), false);
  assert.deepEqual(nextLinesOf(lines), [
    `  違反なら（隠す＋止める）: ${showCommand(`takedown ${POST}`)}`,
    "  違反でなければ: 流すものは無い（通報が無いので、結果を書く所が無い）",
  ]);
  assert.deepEqual(world.misuse, []);
});

test("U14 show（投稿なし・要件 1.7）: 投稿が無いと出し、通報と結果は出す。reportedUserId でアカウントを読まない", async () => {
  const world = fakeShowWorld({ reports: [showReport()] });
  const { lines, exitCode } = await runShow(world);
  assert.equal(exitCode, 0);
  assert.ok(lines.includes("投稿の文書: 無い（消されたか、投稿 ID が違う）"));
  assert.ok(lines.includes("  - スパム・迷惑行為・受け付けた時刻: 2026-12-19 00:00（日本時間）"));
  assert.ok(lines.includes("今の結果: まだ無い"));
  assert.ok(lines.includes("アカウント: 持ち主が分からないか形が合わないので、読まない"));
  assert.equal(world.reads.some((read) => read.op === "getUser"), false);
  // 結果ごとに 1 行（「|」で並べると、貼ったときにシェルのパイプになるため）
  assert.deepEqual(nextLinesOf(lines), [
    `  結果を書く（違反なし）: ${showCommand(`review ${POST} --result no_violation`)}`,
    `  結果を書く（違反）: ${showCommand(`review ${POST} --result violation`)}`,
    `  結果を書く（保全中）: ${showCommand(`review ${POST} --result hold`)}`,
  ]);
  assert.equal(lines.some((line) => line.includes("|")), false);
  assert.deepEqual(world.misuse, []);
});

test("U14 show（全部無い）: 投稿・通報・控えのどれも無ければ、その旨だけを出して 1。アカウントは読まない", async () => {
  const world = fakeShowWorld();
  const { lines, exitCode } = await runShow(world);
  assert.equal(exitCode, 1);
  assert.deepEqual(lines, [`投稿 ID: ${POST}`, "投稿・通報・控えのどれも無い（投稿 ID を確かめる）"]);
  assert.equal(world.reads.length, 3);
  assert.deepEqual(world.misuse, []);
});

test("U14 show（隠した後）: 隠した日時と元の公開範囲、移した写真は運営だけの場所を出す。次は posts・delete・restore", async () => {
  const world = fakeShowWorld({
    docs: { [`posts/${POST}`]: showPost({ visibility: "private" }), [`moderationRecords/${POST}`]: showRecord() },
    reports: [showReport()],
  });
  const { lines, exitCode } = await runShow(world);
  assert.equal(exitCode, 0);
  assert.ok(lines.includes("隠しているか: 隠している（隠した日時: 2026-12-19 00:30（日本時間）・元の公開範囲: public）"));
  assert.ok(lines.includes(`  控え: ${showConsoleUrl("moderationRecords", POST)}`));
  assert.ok(lines.includes(`  - moderation/${UID}/${POST}/posts/public/aaaa.jpg（移した（運営だけの場所））`));
  assert.ok(lines.includes(`  - thumbnails/${UID}/public/aaaa.jpg（まだ移していない記録（元の場所））`));
  assert.equal(lines.includes(`  - posts/${UID}/public/aaaa.jpg`), false);
  // フォルダの URL は、出した置き場所と同じ（移した写真は運営だけの場所の 5 段・まだの写真は元の場所）
  assert.deepEqual(folderLinesOf(lines), [
    `  - ${showFolderUrl(`moderation/${UID}/${POST}/posts/public`)}`,
    `  - ${showFolderUrl(`thumbnails/${UID}/public`)}`,
  ]);
  assert.equal(lines.some((line) => line.includes("private でない")), false);
  assert.deepEqual(nextLinesOf(lines), [
    `  ほかの投稿を見る: ${showCommand(`posts ${POST}`)}`,
    `  違反なら（消す）: ${showCommand(`delete ${POST}`)}`,
    `  違反でなければ（戻す）: ${showCommand(`restore ${POST}`)}`,
  ]);
  assert.deepEqual(world.misuse, []);
});

test("U14 show（隠した後・作業 5.2）: 控えの元の公開範囲が absent（欄が無い古い投稿）なら「（無かった）」と出す。対照: 3 種類はそのまま・知らない値は形が合わない", async () => {
  const cases = [
    [admin.ORIGINAL_VISIBILITY_ABSENT, "（無かった）（アプリは public と読む）"],
    ["followers", "followers"],
    ["private", "private"],
    ["unknown", "（形が合わない）"],
    [null, "（形が合わない）"],
  ];
  for (const [value, text] of cases) {
    const world = fakeShowWorld({
      docs: {
        [`posts/${POST}`]: showPost({ visibility: "private" }),
        [`moderationRecords/${POST}`]: showRecord({ originalVisibility: value }),
      },
    });
    const { lines, exitCode } = await runShow(world);
    assert.equal(exitCode, 0, String(value));
    assert.ok(
      lines.includes(`隠しているか: 隠している（隠した日時: 2026-12-19 00:30（日本時間）・元の公開範囲: ${text}）`),
      String(value)
    );
    assert.deepEqual(world.misuse, [], String(value));
  }
});

test("U14 show（写真のフォルダ・作業 10.5）: 同じフォルダは 1 行。ファイル名だけ伏せた写真もフォルダは出す", async () => {
  const world = fakeShowWorld({
    docs: {
      [`posts/${POST}`]: showPost({
        images: [
          { storagePath: `posts/${UID}/public/aaaa.jpg` },
          { storagePath: `posts/${UID}/public/bbbb.jpg` },
          { storagePath: `posts/${UID}/followers/空.jpg` },
        ],
      }),
    },
  });
  const { lines } = await runShow(world);
  assert.ok(lines.includes(`  - posts/${UID}/followers/（ファイル名の形が合わない）`));
  assert.deepEqual(lines.slice(lines.indexOf("写真のフォルダ（コンソール）:"), lines.indexOf("次に流す 1 行:")), [
    "写真のフォルダ（コンソール）:",
    `  - ${showFolderUrl(`posts/${UID}/public`)}`,
    `  - ${showFolderUrl(`posts/${UID}/followers`)}`,
  ]);
  assert.deepEqual(world.misuse, []);
});

test("U14 show（写真のフォルダ・作業 10.5）: 形が合わない写真だけなら、見出しも URL も出さない。対照: 合う写真があれば出る", async () => {
  const odd = { storagePath: `videos/${UID}/public/aaaa.jpg` };
  const oddRecord = { photos: [{ path: odd.storagePath, state: "moved" }] };
  const cases = [
    ["隠していない", { [`posts/${POST}`]: showPost({ images: [odd] }) }],
    [
      "隠した後",
      {
        [`posts/${POST}`]: showPost({ visibility: "private", images: [odd] }),
        [`moderationRecords/${POST}`]: showRecord(oddRecord),
      },
    ],
  ];
  for (const [label, docs] of cases) {
    const world = fakeShowWorld({ docs });
    const { lines } = await runShow(world);
    assert.ok(lines.some((line) => line.startsWith("形が合わない写真: 1 件")), label);
    assert.equal(lines.includes("写真のフォルダ（コンソール）:"), false, label);
    assert.deepEqual(folderLinesOf(lines), [], label);
    assert.deepEqual(world.misuse, [], label);
  }
  const mixed = fakeShowWorld({
    docs: { [`posts/${POST}`]: showPost({ images: [odd, { storagePath: `posts/${UID}/public/aaaa.jpg` }] }) },
  });
  const { lines } = await runShow(mixed);
  assert.ok(lines.includes("写真のフォルダ（コンソール）:"));
  assert.deepEqual(folderLinesOf(lines), [`  - ${showFolderUrl(`posts/${UID}/public`)}`]);
});

test("U14 show（控えあり・非公開でない）: そのことを出し、次の 1 行の先頭に hide を添える", async () => {
  const world = fakeShowWorld({
    docs: { [`posts/${POST}`]: showPost(), [`moderationRecords/${POST}`]: showRecord() },
  });
  const { lines, exitCode } = await runShow(world);
  assert.equal(exitCode, 0);
  assert.ok(lines.includes("  ⚠️ 控えがあるのに、公開範囲が private でない"));
  assert.equal(nextLinesOf(lines)[0], `  隠し直す: ${showCommand(`hide ${POST}`)}`);
  assert.deepEqual(world.misuse, []);
});

test("U14 show（戻した後）: 戻した日時を出し、写真は元の場所。次は restore（後始末の続き）だけ", async () => {
  const world = fakeShowWorld({
    docs: {
      [`posts/${POST}`]: showPost(),
      [`moderationRecords/${POST}`]: showRecord({ restoredAt: jstMidnightPlus(90) }),
    },
  });
  const { lines, exitCode } = await runShow(world);
  assert.equal(exitCode, 0);
  assert.ok(lines.includes("隠しているか: 戻した（後始末が残っている・戻した日時: 2026-12-19 01:30（日本時間））"));
  assert.ok(lines.includes(`  - posts/${UID}/public/aaaa.jpg`));
  assert.equal(lines.some((line) => line.includes("moderation/")), false);
  assert.deepEqual(nextLinesOf(lines), [`  後始末の続き: ${showCommand(`restore ${POST}`)}`]);
  assert.deepEqual(world.misuse, []);
});

/**
 * 時刻として読めない restoredAt（作業 11.1 の F1・2026-12-26 利用者の決定）。コンソールで書き間違えた値に見立てる。
 * [説明, 値]。ふつうの map は、seconds・nanoseconds が整数でも時刻ではない（Core の readTime が null）
 */
const BAD_RESTORED_AT_CASES = [
  ["null", null],
  ["文字列", "2026-12-19 01:30"],
  ["ふつうの map", { seconds: 1, nanoseconds: 0 }],
];
/** 読めない restoredAt の問題の語 */
const RESTORED_AT_PROBLEM = "控えの戻した日時（restoredAt）の形が合わない";

test("U14 show（F1・控えの restoredAt が時刻として読めない）: 投稿があれば ⚠️ を出して 6 章だけで 1（restore・delete を出さない）。投稿が無ければ ⚠️ は出さず次は delete。「隠しているか」はどちらも「戻した」と読まない", async () => {
  for (const [label, restoredAt] of BAD_RESTORED_AT_CASES) {
    const withPost = fakeShowWorld({
      docs: {
        [`posts/${POST}`]: showPost({ visibility: "private" }),
        [`moderationRecords/${POST}`]: showRecord({ restoredAt }),
      },
    });
    const { lines, exitCode } = await runShow(withPost);
    assert.equal(exitCode, 1, `${label}\n${lines.join("\n")}`);
    assert.ok(lines.includes(`⚠️ ${RESTORED_AT_PROBLEM}`), label);
    assert.ok(lines.includes(`隠しているか: 分からない（${RESTORED_AT_PROBLEM}）`), `${label}\n${lines.join("\n")}`);
    assert.equal(lines.some((line) => line.startsWith("隠しているか: 戻した（")), false, label);
    assert.deepEqual(nextLinesOf(lines), ["  手順書の 6 章（コンソールで行うとき）で、文書を確かめる"], label);
    assert.deepEqual(withPost.misuse, [], label);

    // 投稿が無いとき: 形の問題に足さない（delete の 1 回目も文書が無ければ見ないため）。次は今どおり delete
    const noPost = fakeShowWorld({ docs: { [`moderationRecords/${POST}`]: showRecord({ restoredAt }) } });
    const result = await runShow(noPost);
    assert.equal(result.exitCode, 0, `${label}\n${result.lines.join("\n")}`);
    assert.equal(result.lines.includes(`⚠️ ${RESTORED_AT_PROBLEM}`), false, label);
    assert.ok(result.lines.includes(`隠しているか: 分からない（${RESTORED_AT_PROBLEM}）`), label);
    assert.equal(result.lines.some((line) => line.startsWith("隠しているか: 戻した（")), false, label);
    assert.deepEqual(nextLinesOf(result.lines), [`  消す（控えと運営だけの場所が残っている）: ${showCommand(`delete ${POST}`)}`], label);
    assert.deepEqual(noPost.misuse, [], label);
  }
});

test("U14 show（F1 の表示・投稿あり）: 控えの restoredAt が読めなければ、元の場所の写真に加えて、運営だけの場所のフォルダとその URL も出す（戻した後かが控えから分からないため・Storage は読まない）。控えの state は出さない。対照: 読める restoredAt なら運営だけの場所は出さない", async () => {
  const heldFolder = `moderation/${UID}/${POST}`;
  for (const [label, restoredAt] of BAD_RESTORED_AT_CASES) {
    const world = fakeShowWorld({
      docs: {
        [`posts/${POST}`]: showPost({ visibility: "private" }),
        [`moderationRecords/${POST}`]: showRecord({ restoredAt }),
      },
    });
    const { lines } = await runShow(world);
    const text = `${label}\n${lines.join("\n")}`;
    // 元の場所の写真は今どおり投稿の文書から
    assert.ok(lines.includes(`  - posts/${UID}/public/aaaa.jpg`), text);
    assert.ok(lines.includes(`  - thumbnails/${UID}/public/aaaa.jpg`), text);
    // 運営だけの場所は、写真ごとでなくフォルダ 1 つ（控えの state は restore が書き直さないので、今の場所を言わない）
    assert.ok(lines.includes(`  - ${heldFolder}/ の下（運営だけの場所。戻した後かが控えから分からないので、こちらも見る）`), text);
    assert.equal(lines.some((line) => line.includes("（移した（運営だけの場所））")), false, text);
    assert.equal(lines.some((line) => line.includes("（まだ移していない記録（元の場所））")), false, text);
    assert.deepEqual(
      folderLinesOf(lines),
      [
        `  - ${showFolderUrl(`posts/${UID}/public`)}`,
        `  - ${showFolderUrl(`thumbnails/${UID}/public`)}`,
        `  - ${showFolderUrl(heldFolder)}`,
      ],
      text
    );
    assert.deepEqual(world.misuse, [], label);
  }
  // 対照: 読める restoredAt（戻した後）なら、運営だけの場所の行も URL も出さない
  const restored = fakeShowWorld({
    docs: {
      [`posts/${POST}`]: showPost(),
      [`moderationRecords/${POST}`]: showRecord({ restoredAt: jstMidnightPlus(90) }),
    },
  });
  const restoredResult = await runShow(restored);
  // （控えの文書の URL は moderationRecords を含むので、置き場所の「moderation/」とフォルダの URL の段で見る）
  assert.equal(restoredResult.lines.some((line) => line.includes("moderation/")), false, restoredResult.lines.join("\n"));
  assert.equal(folderLinesOf(restoredResult.lines).some((line) => line.includes("~2Fmoderation~2F")), false, restoredResult.lines.join("\n"));
  assert.deepEqual(restored.misuse, []);
});

test("U14 show（投稿なし・控えあり・E6 の単体の分）: 控えの持ち主でアカウントを読み、写真は控えから。次は delete", async () => {
  const world = fakeShowWorld({ docs: { [`moderationRecords/${POST}`]: showRecord() } });
  const { lines, exitCode } = await runShow(world);
  assert.equal(exitCode, 0);
  assert.ok(lines.includes("アカウント: 使える"));
  assert.ok(world.reads.some((read) => read.op === "getUser" && read.uid === UID));
  assert.ok(lines.includes(`  - moderation/${UID}/${POST}/posts/public/aaaa.jpg（移した（運営だけの場所））`));
  assert.deepEqual(nextLinesOf(lines), [
    `  消す（控えと運営だけの場所が残っている）: ${showCommand(`delete ${POST}`)}`,
  ]);
  assert.deepEqual(world.misuse, []);
  // 戻した後に投稿が消えた（restoredAt あり）でも、写真は控えから出し、次は delete
  const restored = fakeShowWorld({
    docs: { [`moderationRecords/${POST}`]: showRecord({ restoredAt: jstMidnightPlus(90) }) },
  });
  const restoredResult = await runShow(restored);
  assert.ok(restoredResult.lines.includes(`  - moderation/${UID}/${POST}/posts/public/aaaa.jpg（移した（運営だけの場所））`));
  assert.deepEqual(nextLinesOf(restoredResult.lines), [
    `  消す（控えと運営だけの場所が残っている）: ${showCommand(`delete ${POST}`)}`,
  ]);
  assert.deepEqual(restored.misuse, []);
});

test("U14 show（保全中）: 今の結果を出し、次の 1 行から restore と delete を外して 3 章を足す。壊れた結果も同じ", async () => {
  const docs = { [`posts/${POST}`]: showPost({ visibility: "private" }), [`moderationRecords/${POST}`]: showRecord() };
  const held = fakeShowWorld({
    docs,
    reports: [showReviewedReport("hold", jstMidnightPlus(60))],
  });
  const heldResult = await runShow(held);
  assert.ok(heldResult.lines.includes("今の結果: hold（保全中・2026-12-19 01:00（日本時間））"));
  const expectedNext = [
    `  ほかの投稿を見る: ${showCommand(`posts ${POST}`)}`,
    "  保全中なので、戻す・消すは流さない（手順書の 3 章）",
  ];
  assert.deepEqual(nextLinesOf(heldResult.lines), expectedNext);
  const broken = fakeShowWorld({ docs, reports: [showReviewedReport("ok", jstMidnightPlus(60))] });
  const brokenResult = await runShow(broken);
  assert.ok(brokenResult.lines.includes("今の結果: 保全中として扱う（結果が食い違う・形が合わない記録がある）"));
  assert.deepEqual(nextLinesOf(brokenResult.lines), expectedNext);
  // 対照: 保全中でなければ restore・delete が出る（上の「隠した後」）。結果の表示名も出る
  const violation = fakeShowWorld({
    docs,
    reports: [showReviewedReport("violation", jstMidnightPlus(60))],
  });
  const violationResult = await runShow(violation);
  assert.ok(violationResult.lines.includes("今の結果: violation（違反・2026-12-19 01:00（日本時間））"));
  assert.equal(nextLinesOf(violationResult.lines).length, 3);
  assert.deepEqual([...held.misuse, ...broken.misuse, ...violation.misuse], []);
});

test("U14 show（アカウントだけ読めない）: 読めた分は出し、読めなかったことと種類を出して 1。止めている・無いは 0", async () => {
  const failed = fakeShowWorld({
    docs: { [`posts/${POST}`]: showPost() },
    account: { error: Object.assign(new Error("偽の失敗"), { code: "app/network-error" }) },
  });
  const failedResult = await runShow(failed);
  assert.equal(failedResult.exitCode, 1);
  assert.ok(failedResult.lines.includes("アカウント: 読めなかった（app/network-error）"));
  assert.ok(failedResult.lines.includes("  公開範囲: public"));
  assert.ok(failedResult.lines.includes("次に流す 1 行:"));
  for (const [account, expected] of [
    [{ user: { uid: UID, disabled: true } }, "アカウント: 止めている"],
    [{ error: Object.assign(new Error("偽の失敗"), { code: "auth/user-not-found" }) }, "アカウント: 無い（アカウントがもう無い）"],
  ]) {
    const world = fakeShowWorld({ docs: { [`posts/${POST}`]: showPost() }, account });
    const { lines, exitCode } = await runShow(world);
    assert.equal(exitCode, 0, expected);
    assert.ok(lines.includes(expected), expected);
  }
  assert.deepEqual(failed.misuse, []);
});

test("U14 show（断る側・形の問題）: 持ち主か公開範囲の形が合わない・控えの持ち主と違うと、6 章だけを案内して 1", async () => {
  /** [説明, 投稿の差し替え, 控え（無ければ undefined）, 出る行, アカウントを読むか] */
  const cases = [
    ["持ち主が出せない形", { userId: "名前さん" }, undefined, "⚠️ 投稿の持ち主（userId）の形が合わない", false],
    ["公開範囲が知らない語", { visibility: "everyone" }, undefined, "⚠️ 投稿の公開範囲（visibility）の形が合わない", true],
    [
      "控えの持ち主と違う",
      { visibility: "private" },
      showRecord({ ownerId: "eeeeeeeeeeeeeeeeeeeeeeeeeeee" }),
      "⚠️ 投稿の持ち主と、控えの持ち主が違う（値は出さない）",
      true,
    ],
    ["控えの持ち主の形が合わない", { visibility: "private" }, showRecord({ ownerId: 7 }), "⚠️ 控えの持ち主（ownerId）の形が合わない", true],
  ];
  for (const [label, overrides, record, expected, readsAccount] of cases) {
    const docs = { [`posts/${POST}`]: showPost(overrides) };
    if (record !== undefined) docs[`moderationRecords/${POST}`] = record;
    const world = fakeShowWorld({ docs });
    const { lines, exitCode } = await runShow(world);
    assert.equal(exitCode, 1, label);
    assert.ok(lines.includes(expected), label);
    assert.deepEqual(nextLinesOf(lines), ["  手順書の 6 章（コンソールで行うとき）で、文書を確かめる"], label);
    assert.equal(world.reads.some((read) => read.op === "getUser"), readsAccount, label);
    assert.deepEqual(world.misuse, [], label);
  }
  // 持ち主が出せない形なら、その値も、置き場所も出さない
  const world = fakeShowWorld({ docs: { [`posts/${POST}`]: showPost({ userId: "名前さん" }) } });
  const { lines } = await runShow(world);
  assert.equal(lines.some((line) => line.includes("名前さん")), false);
  assert.ok(lines.includes("  （持ち主が分からないか形が合わないので、出せない）"));
});

test("U14 show（公開範囲の欄が無い古い投稿）: アプリと同じく公開と読み、0 で takedown も出す。null は形が合わない側", async () => {
  const world = fakeShowWorld({ docs: { [`posts/${POST}`]: showPost({ visibility: undefined }) }, reports: [showReport()] });
  const { lines, exitCode } = await runShow(world);
  assert.equal(exitCode, 0);
  assert.ok(lines.includes("  公開範囲: （無い）（アプリは public と読む）"));
  assert.equal(lines.some((line) => line.includes("公開範囲（visibility）の形が合わない")), false);
  assert.deepEqual(nextLinesOf(lines), [
    `  違反なら（隠す＋止める）: ${showCommand(`takedown ${POST}`)}`,
    `  違反でなければ（結果を書く）: ${showCommand(`review ${POST} --result no_violation`)}`,
  ]);
  assert.deepEqual(world.misuse, []);
  // 対照: 欄はあるが null なら、形が合わないとして 6 章を案内して 1（決定は「欄が無い」ときだけ）
  const nullWorld = fakeShowWorld({ docs: { [`posts/${POST}`]: showPost({ visibility: null }) } });
  const nullResult = await runShow(nullWorld);
  assert.equal(nullResult.exitCode, 1);
  assert.ok(nullResult.lines.includes("⚠️ 投稿の公開範囲（visibility）の形が合わない"));
});

test("U14 show（期限）: 過ぎた・受け付けた時刻が読めない（0）・受け付けた時刻は文書の作成時刻・結果の無い通報が無い", async () => {
  /** [説明, 通報, 出る行] */
  const cases = [
    [
      "過ぎた",
      [showReport({}, jstMidnightPlus(-25 * 60))],
      "期限: 2026-12-18 23:00（日本時間）・4 時間 0 分過ぎた",
    ],
    [
      "読めない",
      [showReport({ createdAt: { seconds: 1, nanoseconds: 0 } }, null)],
      "期限: 受け付けた時刻が読めない通報があるので、もう過ぎたものとして扱う",
    ],
    [
      "文書の作成時刻",
      [showReport({ createdAt: undefined }, jstMidnightPlus(60))],
      "期限: 2026-12-20 01:00（日本時間）・残り 22 時間 0 分",
    ],
    [
      "結果あり",
      [showReviewedReport("no_violation", jstMidnightPlus(5))],
      "期限: 結果の無い通報は無い",
    ],
  ];
  for (const [label, reports, expected] of cases) {
    const world = fakeShowWorld({ docs: { [`posts/${POST}`]: showPost() }, reports });
    const { lines } = await runShow(world);
    assert.ok(lines.includes(expected), `${label}: ${lines.find((line) => line.startsWith("期限"))}`);
    assert.deepEqual(world.misuse, [], label);
  }
  // 読めない時刻の通報は先頭に並び、時刻は（形が合わない）。受け付けた時刻はいつも作成時刻なので、添え書きは付けない
  const world = fakeShowWorld({
    docs: { [`posts/${POST}`]: showPost() },
    reports: [showReport({ createdAt: undefined }, jstMidnightPlus(60)), showReport({ createdAt: null }, null)],
  });
  const { lines } = await runShow(world);
  const start = lines.indexOf("通報: 2 件");
  assert.deepEqual(lines.slice(start + 1, start + 3), [
    "  - スパム・迷惑行為・受け付けた時刻: （形が合わない）",
    "  - スパム・迷惑行為・受け付けた時刻: 2026-12-19 01:00（日本時間）",
  ]);
});

test("U14 show（控えの結果）: 控えにだけ結果があっても今の結果に出す。控えの hold は保全中として restore・delete を外す（通報なし・通報に結果なしの両方）", async () => {
  const docs = (record) => ({ [`posts/${POST}`]: showPost({ visibility: "private" }), [`moderationRecords/${POST}`]: record });
  for (const reports of [[], [showReport()]]) {
    const label = `通報 ${reports.length} 件`;
    const violation = fakeShowWorld({
      docs: docs(showRecord({ reviewResult: "violation", reviewedAt: jstMidnightPlus(45) })),
      reports,
    });
    const violationResult = await runShow(violation);
    assert.ok(violationResult.lines.includes("今の結果: violation（違反・2026-12-19 00:45（日本時間））"), label);
    assert.equal(nextLinesOf(violationResult.lines).length, 3, label);
    const held = fakeShowWorld({ docs: docs(showRecord({ reviewResult: "hold", reviewedAt: jstMidnightPlus(45) })), reports });
    const heldResult = await runShow(held);
    assert.ok(heldResult.lines.includes("今の結果: hold（保全中・2026-12-19 00:45（日本時間））"), label);
    assert.deepEqual(
      nextLinesOf(heldResult.lines),
      [`  ほかの投稿を見る: ${showCommand(`posts ${POST}`)}`, "  保全中なので、戻す・消すは流さない（手順書の 3 章）"],
      label
    );
    // 対照: 控えに結果が無ければ「まだ無い」
    const none = fakeShowWorld({ docs: docs(showRecord()), reports });
    assert.ok((await runShow(none)).lines.includes("今の結果: まだ無い"), label);
    assert.deepEqual([...violation.misuse, ...held.misuse, ...none.misuse], [], label);
  }
});

test("U14 show（結果の数え方）: 作った後に書かれていない 2 項目は、今の結果に出さず、期限に数える（対照: 作った後に書かれていれば出す）", async () => {
  const docs = { [`posts/${POST}`]: showPost() };
  const notWrittenLater = [
    ["no_violation", showReport({ reviewResult: "no_violation", reviewedAt: jstMidnightPlus(5) })],
    ["violation", showReport({ reviewResult: "violation", reviewedAt: jstMidnightPlus(5) })],
    ["hold", showReport({ reviewResult: "hold", reviewedAt: jstMidnightPlus(5) })],
    ["知らない結果", showReport({ reviewResult: "ok", reviewedAt: jstMidnightPlus(5) })],
    ["結果だけ", showReport({ reviewResult: "violation" })],
    // 更新時刻が作成時刻より前・読めない
    ["更新が前", showReport({ reviewResult: "no_violation", reviewedAt: jstMidnightPlus(5) }, jstMidnightPlus(0), jstMidnightPlus(-1))],
    ["更新が読めない", showReport({ reviewResult: "no_violation", reviewedAt: jstMidnightPlus(5) }, jstMidnightPlus(0), null)],
  ];
  const notYetNext = [
    `  違反なら（隠す＋止める）: ${showCommand(`takedown ${POST}`)}`,
    `  違反でなければ（結果を書く）: ${showCommand(`review ${POST} --result no_violation`)}`,
  ];
  for (const [label, report] of notWrittenLater) {
    const world = fakeShowWorld({ docs, reports: [report] });
    const { lines, exitCode } = await runShow(world);
    assert.equal(exitCode, 0, label);
    assert.ok(lines.includes("今の結果: まだ無い"), `${label}: ${lines.find((line) => line.startsWith("今の結果"))}`);
    assert.ok(lines.includes("期限: 2026-12-20 00:00（日本時間）・残り 21 時間 0 分"), label);
    assert.deepEqual(nextLinesOf(lines), notYetNext, label);
    assert.deepEqual(world.misuse, [], label);
  }
  // 対照: 同じ 2 項目を、作った後に書いた通報にする
  const written = fakeShowWorld({ docs, reports: [showReviewedReport("no_violation", jstMidnightPlus(5))] });
  const { lines } = await runShow(written);
  assert.ok(lines.includes("今の結果: no_violation（違反なし・2026-12-19 00:05（日本時間））"), lines.join("\n"));
  assert.ok(lines.includes("期限: 結果の無い通報は無い"));
  // 数える通報と数えない通報が並んでも、数える通報の結果を出す
  const mixed = fakeShowWorld({
    docs,
    reports: [
      showReviewedReport("violation", jstMidnightPlus(5)),
      showReport({ reviewResult: "no_violation", reviewedAt: jstMidnightPlus(90) }, jstMidnightPlus(80)),
    ],
  });
  const mixedResult = await runShow(mixed);
  assert.ok(mixedResult.lines.includes("今の結果: violation（違反・2026-12-19 00:05（日本時間））"), mixedResult.lines.join("\n"));
  assert.deepEqual([...written.misuse, ...mixed.misuse], []);
});

test("U14 show（通報の投稿者の食い違い）: 持ち主と違う通報の件数だけを出す（値は出さない）。対照は通報ありの試験", async () => {
  const world = fakeShowWorld({
    docs: { [`posts/${POST}`]: showPost() },
    reports: [showReport(), showReport({ reportedUserId: "eeeeeeeeeeeeeeeeeeeeeeeeeeee" }), showReport({ reportedUserId: 3 })],
  });
  const { lines, exitCode } = await runShow(world);
  assert.equal(exitCode, 0);
  assert.ok(lines.includes("  ⚠️ 通報に書かれた投稿者が、持ち主と違う通報: 2 件（値は出さない）"));
  assert.equal(lines.some((line) => line.includes("eeeeeeee")), false);
});

test("U14 show（写真）: 出せないファイル名の段だけを伏せ、形が合わない写真は件数と位置だけ。枚数は images の要素の数", async () => {
  const world = fakeShowWorld({
    docs: {
      [`posts/${POST}`]: showPost({
        images: [
          { storagePath: `posts/${UID}/public/a b.jpg` },
          { url: "https://firebasestorage.googleapis.com/v0/b/other.appspot.com/o/x.jpg?alt=media" },
        ],
      }),
    },
  });
  const { lines } = await runShow(world);
  assert.ok(lines.includes("  写真: 2 枚"));
  assert.ok(lines.includes(`  - posts/${UID}/public/（ファイル名の形が合わない）`));
  assert.ok(lines.includes("形が合わない写真: 1 件（位置: images[1].url。道具では動かさない。コンソールで見る）"));
  assert.equal(lines.some((line) => line.includes("a b.jpg") || line.includes("other.appspot")), false);
  assert.deepEqual(world.misuse, []);
});

test("U14 show（読み込みの失敗）: 投稿・控え・通報の失敗は同じ失敗を投げ、main は種類だけを出して 1（0 件と出さない）", async (t) => {
  const failure = () => Object.assign(new Error("偽の失敗"), { code: "unavailable" });
  for (const hooks of [
    { getError: (path) => (path.startsWith("posts/") ? failure() : undefined) },
    { getError: (path) => (path.startsWith("moderationRecords/") ? failure() : undefined) },
    { queryError: (collection) => (collection === "reports" ? failure() : undefined) },
  ]) {
    const world = fakeShowWorld({ docs: { [`posts/${POST}`]: showPost() }, reports: [showReport()], hooks });
    await assert.rejects(() => runShow(world), { code: "unavailable" });
    const { exitCode, out, err } = await runMain(t, ["show", POST], { env: {}, loadDeps: () => world.deps });
    assert.equal(exitCode, 1);
    assert.deepEqual(err, ["❌ 失敗しました: unavailable"]);
    assert.deepEqual(out, ["🔌 接続先 Firebase プロジェクト: soramoyou-ios"]);
    assert.deepEqual(world.misuse, []);
  }
});

// MARK: - 4.2 posts（U20・design.md「post-admin」の「posts の細部」・要件 5.1〜5.3, 5.6）
//
// 偽の世界は show と同じ fakeShowWorld（posts の問い合わせも、userId の等式で本当に絞って id 付きで答える）。
// ⚠️ 偽物と種はどれも関数の宣言にする（上の U21_SCENES から呼ばれるため）。

/** 一覧の種の投稿 ID（作り物。番号は並びの試しに使う） */
function postsId(n) {
  return `aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa${String(n).padStart(2, "0")}`;
}

/** 別の人の uid（この人の投稿は、どの一覧にも出ない） */
function postsOtherUid() {
  return "dddddddddddddddddddddddddddd";
}

/**
 * 一覧の種（posts の問い合わせが答える物）。並びの試しのため、わざと並びの順と違う順に置く。
 * 持ち主の投稿 8 件（投稿 ID の形が合わない 1 件を含む）と、別の人の投稿 1 件。
 */
function postsSeed() {
  const own = (data) => ({ userId: UID, visibility: "public", images: [{}], ...data });
  return [
    { id: postsId(3), data: own({ createdAt: jstMidnightPlus(0) }) },
    // 作成日時・公開範囲・写真の欄が無い古い投稿
    { id: postsId(5), data: { userId: UID } },
    { id: POST, data: showPost() },
    { id: postsId(1), data: own({ visibility: "private", createdAt: jstMidnightPlus(60), images: [{}, {}] }) },
    { id: "aaaa aaaa", data: own({ createdAt: jstMidnightPlus(-120) }) },
    // 読めない作成日時（コンソールで書いた map の形）
    { id: postsId(4), data: own({ visibility: "followers", createdAt: { seconds: 1, nanoseconds: 0 } }) },
    { id: postsId(2), data: own({ createdAt: jstMidnightPlus(0) }) },
    // postsId(2)・(3) より 1 ナノ秒だけ新しい
    { id: postsId(6), data: own({ createdAt: new HandmadeTimestamp(MIDNIGHT_JST_SECONDS, 1) }) },
    { id: postsId(7), data: { userId: postsOtherUid(), visibility: "public", createdAt: jstMidnightPlus(90), images: [{}] } },
  ];
}

/** postsSeed の持ち主の一覧の行（作成日時の無い・読めない投稿が先頭、ほかは新しい順、同じなら投稿 ID の順） */
function postsListLines() {
  return [
    `  - ${postsId(4)}・作成日時: （形が合わない）・公開範囲: followers・写真: 1 枚`,
    `  - ${postsId(5)}・作成日時: （無い）・公開範囲: （無い）（アプリは public と読む）・写真: （無い）`,
    `  - ${postsId(1)}・作成日時: 2026-12-19 01:00（日本時間）・公開範囲: private・写真: 2 枚`,
    `  - ${postsId(6)}・作成日時: 2026-12-19 00:00（日本時間）・公開範囲: public・写真: 1 枚`,
    `  - ${postsId(2)}・作成日時: 2026-12-19 00:00（日本時間）・公開範囲: public・写真: 1 枚`,
    `  - ${postsId(3)}・作成日時: 2026-12-19 00:00（日本時間）・公開範囲: public・写真: 1 枚`,
    `  - ${POST}・作成日時: 2026-12-18 23:00（日本時間）・公開範囲: public・写真: 1 枚`,
    "  - （形が合わない）・作成日時: 2026-12-18 22:00（日本時間）・公開範囲: public・写真: 1 枚",
  ];
}

/** 持ち主の一覧の問い合わせ（読んだ記録の形） */
function postsQueryRead(uid) {
  return { op: "query", collection: "posts", filters: [{ field: "userId", operator: "==", value: uid }] };
}

/** 投稿 ID から引くときの、文書 2 つの読み（読んだ記録の形） */
function postsDocReads() {
  return [
    { op: "get", path: `posts/${POST}` },
    { op: "get", path: `moderationRecords/${POST}` },
  ];
}

/**
 * U21 の posts の場面の世界。
 *   - list: 目印入りの投稿・目印の投稿 ID・目印入りの別の人の投稿
 *   - email: --uid に目印のメールアドレスを渡す（その値を持ち主にした投稿が 1 件ある）
 *   - owner: 投稿の持ち主の欄が目印の文字
 *   - queryError: 一覧の問い合わせが目印入りのエラーで失敗する
 */
function markerPostsWorld(kind) {
  const docs = { [`posts/${POST}`]: markerPostData(kind === "owner" ? { userId: MARKERS.displayName } : {}) };
  let posts = [
    { id: POST, data: markerPostData() },
    {
      id: MARKERS.caption,
      data: markerPostData({
        createdAt: { seconds: 1, nanoseconds: 0, note: MARKERS.city },
        visibility: MARKERS.hashtag,
        images: MARKERS.landmark,
      }),
    },
    { id: postsId(7), data: markerPostData({ userId: postsOtherUid(), caption: MARKERS.bio }) },
  ];
  if (kind === "email") posts = [{ id: postsId(1), data: markerPostData({ userId: MARKERS.email }) }];
  const hooks = kind === "queryError" ? { queryError: (collection) => (collection === "posts" ? markerError() : undefined) } : {};
  const world = fakeShowWorld({ docs, posts, hooks });
  return { deps: world.deps, reads: () => world.reads.length };
}

test("U20 posts（投稿から）: 持ち主の投稿だけを、作成日時の無い・読めない投稿を先頭に新しい順で出して 0。書く口は 0 回", async () => {
  const world = fakeShowWorld({ docs: { [`posts/${POST}`]: showPost() }, posts: postsSeed() });
  const { lines, exitCode } = await admin.cmdPosts(world.deps, { postId: POST, uid: null });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    `相手（uid）: ${UID}（投稿の文書の持ち主）`,
    ...postsListLines(),
    "合計: 8 件",
  ]);
  assert.deepEqual(world.reads, [...postsDocReads(), postsQueryRead(UID)]);
  assert.deepEqual(world.misuse, []);
});

test("U20 posts（控えから・要件 5.3）: 投稿の文書が無くても、控えの持ち主で一覧を出して 0（相手が分からない、の対照）", async () => {
  const world = fakeShowWorld({
    docs: { [`moderationRecords/${POST}`]: showRecord() },
    posts: postsSeed().filter((item) => item.id !== POST),
  });
  const { lines, exitCode } = await admin.cmdPosts(world.deps, { postId: POST, uid: null });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    `相手（uid）: ${UID}（控えの持ち主（投稿の文書は無い））`,
    ...postsListLines().filter((line) => !line.includes(POST)),
    "合計: 7 件",
  ]);
  assert.deepEqual(world.reads, [...postsDocReads(), postsQueryRead(UID)]);
  assert.deepEqual(world.misuse, []);
});

test("U20 posts（断る側・相手が分からない）: 投稿も控えも無ければ、一覧を問い合わせずに --uid の形を案内して 1", async () => {
  const world = fakeShowWorld({ posts: postsSeed() });
  const { lines, exitCode } = await admin.cmdPosts(world.deps, { postId: POST, uid: null });
  assert.equal(exitCode, 1);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    "投稿の文書も控えも無いので、相手が分からない（投稿 ID を確かめる）",
    `  uid が分かっていれば: ${showCommand("posts --uid <uid>")}`,
  ]);
  assert.deepEqual(world.reads, postsDocReads());
  assert.deepEqual(world.misuse, []);
});

test("U20 posts（--uid）: 文書を読まずに、渡した uid の一覧を出して 0。別の人の uid なら、その人の投稿だけ", async () => {
  const world = fakeShowWorld({ posts: postsSeed() });
  const own = await admin.cmdPosts(world.deps, { postId: null, uid: UID });
  assert.equal(own.exitCode, 0);
  assert.deepEqual(own.lines, [`相手（uid）: ${UID}（渡した uid）`, ...postsListLines(), "合計: 8 件"]);
  const other = await admin.cmdPosts(world.deps, { postId: null, uid: postsOtherUid() });
  assert.equal(other.exitCode, 0);
  assert.deepEqual(other.lines, [
    `相手（uid）: ${postsOtherUid()}（渡した uid）`,
    `  - ${postsId(7)}・作成日時: 2026-12-19 01:30（日本時間）・公開範囲: public・写真: 1 枚`,
    "合計: 1 件",
  ]);
  assert.deepEqual(world.reads, [postsQueryRead(UID), postsQueryRead(postsOtherUid())]);
  assert.deepEqual(world.misuse, []);
});

test("U20 posts（--uid の形）: isPrintableId の形でない uid は、問い合わせはするが値を出さない", async () => {
  const world = fakeShowWorld({ posts: postsSeed() });
  const { lines, exitCode } = await admin.cmdPosts(world.deps, { postId: null, uid: "名前の形" });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, ["相手（uid）: （形が合わない）（渡した uid）", "合計: 0 件"]);
  assert.deepEqual(world.reads, [postsQueryRead("名前の形")]);
});

test("U20 posts（0 件と失敗を分ける・要件 5.6）: 投稿が無ければ「合計: 0 件」で 0。問い合わせの失敗は同じ失敗を投げ、main は種類だけで 1", async (t) => {
  const empty = fakeShowWorld({ posts: postsSeed() });
  const none = await admin.cmdPosts(empty.deps, { postId: null, uid: "eeeeeeeeeeeeeeeeeeeeeeeeeeee" });
  assert.equal(none.exitCode, 0);
  assert.deepEqual(none.lines, ["相手（uid）: eeeeeeeeeeeeeeeeeeeeeeeeeeee（渡した uid）", "合計: 0 件"]);

  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  const failing = () =>
    fakeShowWorld({
      docs: { [`posts/${POST}`]: showPost() },
      posts: postsSeed(),
      hooks: { queryError: (collection) => (collection === "posts" ? failure : undefined) },
    });
  await assert.rejects(admin.cmdPosts(failing().deps, { postId: POST, uid: null }), (err) => err === failure);
  const viaMain = await runMain(t, ["posts", POST], { env: {}, loadDeps: () => failing().deps });
  assert.equal(viaMain.exitCode, 1);
  assert.deepEqual(viaMain.err, ["❌ 失敗しました: 14"]);
  assert.deepEqual(viaMain.out, ["🔌 接続先 Firebase プロジェクト: soramoyou-ios"]);
});

test("U20 posts（読み込みの失敗）: 投稿の文書の失敗では控えへ進まず、控えの失敗では一覧へ進まず、同じ失敗を投げる", async () => {
  for (const failedPath of [`posts/${POST}`, `moderationRecords/${POST}`]) {
    const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
    const world = fakeShowWorld({
      docs: { [`posts/${POST}`]: showPost(), [`moderationRecords/${POST}`]: showRecord() },
      posts: postsSeed(),
      hooks: { getError: (path) => (path === failedPath ? failure : undefined) },
    });
    await assert.rejects(admin.cmdPosts(world.deps, { postId: POST, uid: null }), (err) => err === failure, failedPath);
    const stopAt = postsDocReads().findIndex((read) => read.path === failedPath);
    assert.deepEqual(world.reads, postsDocReads().slice(0, stopAt + 1), failedPath);
  }
});

test("U20 posts（断る側・持ち主の形）: 投稿の持ち主の形が合わない・控えの持ち主の形が合わない・2 つが違う、のどれも一覧を問い合わせずに 6 章を案内して 1", async () => {
  const cases = [
    ["投稿の持ち主の形", showPost({ userId: "名前の形" }), null, "⚠️ 投稿の持ち主（userId）の形が合わない"],
    ["控えの持ち主の形", showPost(), showRecord({ ownerId: "名前の形" }), "⚠️ 控えの持ち主（ownerId）の形が合わない"],
    ["持ち主が違う", showPost(), showRecord({ ownerId: postsOtherUid() }), "⚠️ 投稿の持ち主と、控えの持ち主が違う（値は出さない）"],
  ];
  for (const [label, post, record, problem] of cases) {
    const docs = { [`posts/${POST}`]: post };
    if (record !== null) docs[`moderationRecords/${POST}`] = record;
    const world = fakeShowWorld({ docs, posts: postsSeed() });
    const { lines, exitCode } = await admin.cmdPosts(world.deps, { postId: POST, uid: null });
    assert.equal(exitCode, 1, label);
    assert.deepEqual(
      lines,
      [`投稿 ID: ${POST}`, problem, "一覧は出さない。手順書の 6 章（コンソールで行うとき）で、文書を確かめる"],
      label
    );
    assert.deepEqual(world.reads, postsDocReads(), label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U20 posts（対照・持ち主の形）: 控えの持ち主が同じなら一覧を出す。投稿の公開範囲の形が合わないだけでは断らない", async () => {
  const world = fakeShowWorld({
    docs: { [`posts/${POST}`]: showPost({ visibility: "secret" }), [`moderationRecords/${POST}`]: showRecord() },
    posts: postsSeed(),
  });
  const { lines, exitCode } = await admin.cmdPosts(world.deps, { postId: POST, uid: null });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    `相手（uid）: ${UID}（投稿の文書の持ち主）`,
    ...postsListLines(),
    "合計: 8 件",
  ]);
  assert.deepEqual(world.reads, [...postsDocReads(), postsQueryRead(UID)]);
});

// MARK: - 5.1 stop・unstop（U16・design.md「post-admin」の「stop・unstop の細部」・要件 2.2, 2.4〜2.6, 2.8, 3.8, 5.4, 11.8）
//
// 偽の世界は show と同じ fakeShowWorld に allowUpdateUser を付けたもの（updateUser を受けて、アカウントの状態を書き換える）。
// ⚠️ 偽物と種はどれも関数の宣言にする（上の U21_SCENES から呼ばれるため）。

/** stop・unstop の世界。既定は、投稿あり・控えなし・通報 1 件（書かれた投稿者は持ち主）・使えるアカウント */
function stopWorld({
  docs = { [`posts/${POST}`]: showPost() },
  reports = [showReport()],
  account = { user: { uid: UID, disabled: false } },
  hooks = {},
} = {}) {
  return fakeShowWorld({ docs, reports, account, hooks, allowUpdateUser: true });
}

/** 止めているアカウント */
function stoppedAccount() {
  return { user: { uid: UID, disabled: true } };
}

/** 無いアカウント（getUser の失敗の code が auth/user-not-found） */
function missingAccount() {
  return { error: Object.assign(new Error("偽の失敗"), { code: "auth/user-not-found" }) };
}

/** stop の次に流す 1 行（試験の今の時刻 3:00 の 1 時間後）。withUnstop が false なら unstop の 1 行を出さない */
function stopNextLines(uid = UID, { withUnstop = true, later = "2026-12-19 04:00（日本時間）" } = {}) {
  const lines = [`  ${later}（今から 1 時間後）に、ほかの投稿をもう一度見る: ${showCommand(`posts --uid ${uid}`)}`];
  if (withUnstop) lines.push(`  アカウントを戻すとき: ${showCommand(`unstop --uid ${uid}`)}`);
  return lines;
}

/** 世界の reads のうち、updateUser の呼び出しだけ */
function userUpdatesOf(world) {
  return world.reads.filter((read) => read.op === "updateUser");
}

/** 通報の問い合わせ（読んだ記録の形） */
function reportsQueryRead() {
  return { op: "query", collection: "reports", filters: [{ field: "postId", operator: "==", value: POST }] };
}

/** 止める・戻すの updateUser の呼び出し（読んだ記録の形） */
function updateUserRead(disabled, uid = UID) {
  return { op: "updateUser", uid, props: { disabled } };
}

/**
 * U21 の stop・unstop の場面の世界。投稿・通報・アカウントに目印を入れ、updateUser の答えも目印入りにする。
 *   - stop: 使える目印入りのアカウントを止める（通報に書かれた投稿者は目印のメールアドレス）
 *   - stopQueryError: 止めた後の通報の問い合わせが、目印入りのエラーで失敗する
 *   - stopUpdateError: updateUser が目印入りのエラーで失敗する
 *   - stopOwner: 投稿の持ち主の欄が目印の文字
 *   - unstop: 止めている目印入りのアカウントを戻す
 *   - unstopEmail: --uid に目印のメールアドレスを渡す（そのアカウントは止めてある）
 *   - unstopReadError: アカウントが目印入りのエラーで読めない
 *   - stopNoPost: 投稿の文書が無く、目印入りの控えだけがある（作業 9.1 の断る道）
 *   - unstopMissing: アカウントが無い（「無い」の答えのエラーにも目印。作業 9.1 の断る道）
 */
function markerStopWorld(kind) {
  const docs = { [`posts/${POST}`]: markerPostData(kind === "stopOwner" ? { userId: MARKERS.displayName } : {}) };
  // 作業 9.1 の断る道: stopNoPost は投稿の文書が無く、目印入りの控えだけが残っている（控えの持ち主へ落ちれば目印の世界が動く）
  if (kind === "stopNoPost") {
    delete docs[`posts/${POST}`];
    docs[`moderationRecords/${POST}`] = showRecord({
      photos: [{ path: `posts/${UID}/public/${MARKERS.caption}.jpg`, state: "moved" }, { path: MARKERS.photoUrl, state: "moved" }],
      note: MARKERS.bio,
    });
  }
  const reports = [
    showReport({ reason: MARKERS.caption, reportedUserId: MARKERS.email, detail: MARKERS.landmark }),
    showReport({ reason: "spam" }),
  ];
  let account = { user: { ...markerAuthUser(), disabled: kind.startsWith("unstop") } };
  if (kind === "unstopReadError") account = { error: markerError() };
  // 作業 9.1 の断る道: unstopMissing はアカウントが無い（目印入りの投稿は読んでから、前提に合わないで 1）。
  // 「無い」の答えは、本文などに目印を入れたエラーに、無いことを表す code だけを付けたもの
  if (kind === "unstopMissing") account = { error: Object.assign(markerError(), { code: "auth/user-not-found" }) };
  const hooks = {};
  if (kind === "stopQueryError") hooks.queryError = (collection) => (collection === "reports" ? markerError() : undefined);
  if (kind === "stopUpdateError") hooks.updateError = markerError();
  const world = fakeShowWorld({ docs, reports, account, hooks, allowUpdateUser: true });
  return { deps: world.deps, reads: () => world.reads.length };
}

test("U16（偽物）: allowUpdateUser の世界は updateUser を受けてアカウントを書き換え、既定の世界は今までどおり misuse に残して投げる", async () => {
  const world = stopWorld();
  await world.deps.auth.updateUser(UID, { disabled: true });
  assert.equal((await world.deps.auth.getUser(UID)).disabled, true);
  assert.deepEqual(world.misuse, []);
  const plain = fakeShowWorld();
  await assert.rejects(async () => plain.deps.auth.updateUser(UID, { disabled: true }));
  assert.deepEqual(plain.misuse, ["updateUser"]);
});

test("U16 stop（使える）: 投稿の文書の持ち主を { disabled: true } で 1 回だけ止め、1 時間後の posts と unstop の 1 行を出して 0", async () => {
  const world = stopWorld();
  const { lines, exitCode } = await admin.cmdStop(world.deps, { postId: POST });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    `相手（uid）: ${UID}（投稿の文書の持ち主）`,
    "アカウント: 止めた",
    "次に流す 1 行:",
    ...stopNextLines(),
  ]);
  // 読む → 止める → 通報を読む、の順。書くのは updateUser の disabled だけ（Firestore の書く口・写真の口は 0 回）
  assert.deepEqual(world.reads, [...postsDocReads(), { op: "getUser", uid: UID }, updateUserRead(true), reportsQueryRead()]);
  assert.deepEqual(world.misuse, []);
});

test("U16 stop（同じ 1 行をもう一度・要件 2.8）: 2 回目は書かずに「もう止めてあった」で 0。1 時間後は、その回の今から数える", async () => {
  const world = stopWorld();
  await admin.cmdStop(world.deps, { postId: POST });
  // 2 回目は 30 分後に流す
  const second = await admin.cmdStop({ ...world.deps, nowMs: () => showNowMs() + 30 * 60 * 1000 }, { postId: POST });
  assert.equal(second.exitCode, 0);
  assert.deepEqual(second.lines, [
    `投稿 ID: ${POST}`,
    `相手（uid）: ${UID}（投稿の文書の持ち主）`,
    "アカウント: もう止めてあった（書いていない）",
    "次に流す 1 行:",
    ...stopNextLines(UID, { later: "2026-12-19 04:30（日本時間）" }),
  ]);
  assert.deepEqual(userUpdatesOf(world), [updateUserRead(true)]);
  // 種から止めてあっても同じ（updateUser は 0 回）
  const already = stopWorld({ account: stoppedAccount() });
  const result = await admin.cmdStop(already.deps, { postId: POST });
  assert.equal(result.exitCode, 0);
  assert.ok(result.lines.includes("アカウント: もう止めてあった（書いていない）"));
  assert.deepEqual(already.reads, [...postsDocReads(), { op: "getUser", uid: UID }, reportsQueryRead()]);
  assert.deepEqual(already.misuse, []);
});

test("U16 stop（アカウントが無い・2026-12-20 利用者の決定）: 書かずに「止める必要が無い」で 0。1 時間後の posts の 1 行は出し、unstop の 1 行は出さない", async () => {
  const world = stopWorld({ account: missingAccount() });
  const { lines, exitCode } = await admin.cmdStop(world.deps, { postId: POST });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    `相手（uid）: ${UID}（投稿の文書の持ち主）`,
    "アカウント: もう無いので、止める必要が無い（書いていない）",
    "次に流す 1 行:",
    ...stopNextLines(UID, { withUnstop: false }),
  ]);
  assert.deepEqual(world.reads, [...postsDocReads(), { op: "getUser", uid: UID }, reportsQueryRead()]);
  assert.deepEqual(world.misuse, []);
});

test("U16 stop（断る側・投稿が無い・要件 2.5）: 控えの持ち主や通報に書かれた投稿者で止めず、getUser・updateUser 0 回で 1（対照: 投稿があれば 1 回・0）", async () => {
  // 落ち先を種に入れる: 生きた持ち主の控え・持ち主を書いた通報・使えるアカウント（どれかへ落ちれば updateUser が呼ばれる）
  const withRecord = stopWorld({ docs: { [`moderationRecords/${POST}`]: showRecord() } });
  const refused = await admin.cmdStop(withRecord.deps, { postId: POST });
  assert.equal(refused.exitCode, 1);
  assert.deepEqual(refused.lines, [
    `投稿 ID: ${POST}`,
    "投稿の文書が無いので、何も止めない（止める相手は、投稿の文書の持ち主だけから決める）",
    `  消す（控えと運営だけの場所が残っている）: ${showCommand(`delete ${POST}`)}`,
  ]);
  assert.deepEqual(withRecord.reads, postsDocReads());
  assert.deepEqual(withRecord.misuse, []);

  const bare = stopWorld({ docs: {} });
  const refusedBare = await admin.cmdStop(bare.deps, { postId: POST });
  assert.equal(refusedBare.exitCode, 1);
  assert.deepEqual(refusedBare.lines, [
    `投稿 ID: ${POST}`,
    "投稿の文書が無いので、何も止めない（止める相手は、投稿の文書の持ち主だけから決める）",
    "  投稿 ID を確かめる",
  ]);
  assert.deepEqual(bare.reads, postsDocReads());

  // 対照: 同じ控え・通報・アカウントに投稿を足せば、止める
  const control = stopWorld({ docs: { [`posts/${POST}`]: showPost(), [`moderationRecords/${POST}`]: showRecord() } });
  const done = await admin.cmdStop(control.deps, { postId: POST });
  assert.equal(done.exitCode, 0);
  assert.deepEqual(userUpdatesOf(control), [updateUserRead(true)]);
});

test("U16 stop（断る側・持ち主の形）: 投稿の持ち主の形・控えの持ち主の形・2 つが違う、のどれも getUser を呼ばずに 6 章を案内して 1", async () => {
  const cases = [
    ["投稿の持ち主の形", showPost({ userId: "名前の形" }), null, "⚠️ 投稿の持ち主（userId）の形が合わない"],
    ["控えの持ち主の形", showPost(), showRecord({ ownerId: "名前の形" }), "⚠️ 控えの持ち主（ownerId）の形が合わない"],
    ["持ち主が違う", showPost(), showRecord({ ownerId: postsOtherUid() }), "⚠️ 投稿の持ち主と、控えの持ち主が違う（値は出さない）"],
  ];
  for (const [label, post, record, problem] of cases) {
    const docs = { [`posts/${POST}`]: post };
    if (record !== null) docs[`moderationRecords/${POST}`] = record;
    const world = stopWorld({ docs });
    const { lines, exitCode } = await admin.cmdStop(world.deps, { postId: POST });
    assert.equal(exitCode, 1, label);
    assert.deepEqual(
      lines,
      [`投稿 ID: ${POST}`, problem, "止めない。手順書の 6 章（コンソールで行うとき）で、文書を確かめる"],
      label
    );
    assert.deepEqual(world.reads, postsDocReads(), label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U16 stop（対照・公開範囲の形・2026-12-20 利用者の決定）: 公開範囲の形が合わないだけでは断らず、止めて 0", async () => {
  for (const visibility of ["secret", null]) {
    const world = stopWorld({
      docs: { [`posts/${POST}`]: showPost({ visibility }), [`moderationRecords/${POST}`]: showRecord() },
    });
    const { lines, exitCode } = await admin.cmdStop(world.deps, { postId: POST });
    assert.equal(exitCode, 0, String(visibility));
    assert.ok(lines.includes("アカウント: 止めた"), String(visibility));
    assert.deepEqual(userUpdatesOf(world), [updateUserRead(true)], String(visibility));
  }
});

test("U16 stop（通報に書かれた投稿者の食い違い・要件 2.6）: 違う通報の件数だけを出し（値は出さない）、止めるのは投稿の文書の持ち主", async () => {
  const world = stopWorld({
    reports: [
      showReport({ reportedUserId: postsOtherUid() }),
      showReport(),
      showReport({ reportedUserId: postsOtherUid() }),
      // 別の投稿への通報は数えない
      showReport({ postId: "dddddddd-dddd-4ddd-8ddd-dddddddddddd", reportedUserId: postsOtherUid() }),
    ],
  });
  const { lines, exitCode } = await admin.cmdStop(world.deps, { postId: POST });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    `相手（uid）: ${UID}（投稿の文書の持ち主）`,
    "アカウント: 止めた",
    "⚠️ 通報に書かれた投稿者が、持ち主と違う通報: 2 件（値は出さない。止めたのは投稿の文書の持ち主）",
    "次に流す 1 行:",
    ...stopNextLines(),
  ]);
  assert.deepEqual(
    world.reads.filter((read) => read.op === "getUser" || read.op === "updateUser").map((read) => read.uid),
    [UID, UID]
  );
  assert.equal(lines.some((line) => line.includes(postsOtherUid())), false);
});

test("U16 stop（通報が読めない・2026-12-20 利用者の決定）: 止めた行と次の 1 行は残し、確かめられなかったことと種類を出して 1（main も行を捨てない）", async (t) => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  const failing = () => stopWorld({ hooks: { queryError: (collection) => (collection === "reports" ? failure : undefined) } });
  const world = failing();
  const { lines, exitCode } = await admin.cmdStop(world.deps, { postId: POST });
  assert.equal(exitCode, 1);
  const expected = [
    `投稿 ID: ${POST}`,
    `相手（uid）: ${UID}（投稿の文書の持ち主）`,
    "アカウント: 止めた",
    "⚠️ 通報に書かれた投稿者との食い違いを、確かめられなかった（14）",
    "次に流す 1 行:",
    ...stopNextLines(),
  ];
  assert.deepEqual(lines, expected);
  assert.deepEqual(userUpdatesOf(world), [updateUserRead(true)]);
  const viaMain = await runMain(t, ["stop", POST], { env: {}, loadDeps: () => failing().deps });
  assert.equal(viaMain.exitCode, 1);
  assert.deepEqual(viaMain.err, []);
  assert.deepEqual(viaMain.out, ["🔌 接続先 Firebase プロジェクト: soramoyou-ios", ...expected]);
});

test("U16 stop（読めない・書けない）: 文書・アカウントの読み込みと updateUser の失敗は、同じ失敗を投げる。その先へ進まず、main は種類だけで 1", async (t) => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  // 文書の読み込みの失敗では、アカウントへ進まない
  for (const failedPath of [`posts/${POST}`, `moderationRecords/${POST}`]) {
    const world = stopWorld({ hooks: { getError: (path) => (path === failedPath ? failure : undefined) } });
    await assert.rejects(admin.cmdStop(world.deps, { postId: POST }), (err) => err === failure, failedPath);
    const stopAt = postsDocReads().findIndex((read) => read.path === failedPath);
    assert.deepEqual(world.reads, postsDocReads().slice(0, stopAt + 1), failedPath);
  }
  // アカウントが読めなければ、書かない・通報へ進まない
  const readFail = stopWorld({ account: { error: failure } });
  await assert.rejects(admin.cmdStop(readFail.deps, { postId: POST }), (err) => err === failure);
  assert.deepEqual(readFail.reads, [...postsDocReads(), { op: "getUser", uid: UID }]);
  // 書けなければ、通報へ進まない
  const writeFail = stopWorld({ hooks: { updateError: failure } });
  await assert.rejects(admin.cmdStop(writeFail.deps, { postId: POST }), (err) => err === failure);
  assert.deepEqual(writeFail.reads, [...postsDocReads(), { op: "getUser", uid: UID }, updateUserRead(true)]);
  const viaMain = await runMain(t, ["stop", POST], {
    env: {},
    loadDeps: () => stopWorld({ hooks: { updateError: failure } }).deps,
  });
  assert.equal(viaMain.exitCode, 1);
  assert.deepEqual(viaMain.err, ["❌ 失敗しました: 14"]);
});

test("U16 stop（uid の先頭が -）: 止めるが、貼っても引数で断られる 1 行は出さずに 6 章を案内する", async () => {
  const dashUid = "-aaaaaaaaaaaaaaaaaaaaaaaaaaa";
  const world = stopWorld({
    docs: { [`posts/${POST}`]: showPost({ userId: dashUid }) },
    reports: [showReport({ reportedUserId: dashUid })],
    account: { user: { uid: dashUid, disabled: false } },
  });
  const { lines, exitCode } = await admin.cmdStop(world.deps, { postId: POST });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    `相手（uid）: ${dashUid}（投稿の文書の持ち主）`,
    "アカウント: 止めた",
    "次に流す 1 行:",
    "  2026-12-19 04:00（日本時間）（今から 1 時間後）に、ほかの投稿をもう一度見る" +
      "（uid が引数の形に合わないので、1 行は出せない。手順書の 6 章（コンソールで行うとき）で見る）",
  ]);
  assert.deepEqual(userUpdatesOf(world), [updateUserRead(true, dashUid)]);
  // 対照: 出さなかった 1 行は、本当に parseArgs が断る形
  assert.equal(admin.parseArgs(["unstop", "--uid", dashUid]).ok, false);
  assert.equal(admin.parseArgs(["posts", "--uid", dashUid]).ok, false);
});

test("U16 unstop（投稿から・要件 3.8）: 止めていたアカウントを { disabled: false } で 1 回だけ戻して 0。通報は読まない。2 回目は書かずに「もう使える」", async () => {
  const world = stopWorld({ account: stoppedAccount() });
  const first = await admin.cmdUnstop(world.deps, { postId: POST, uid: null });
  assert.equal(first.exitCode, 0);
  assert.deepEqual(first.lines, [`投稿 ID: ${POST}`, `相手（uid）: ${UID}（投稿の文書の持ち主）`, "アカウント: 戻した（使える）"]);
  assert.deepEqual(world.reads, [...postsDocReads(), { op: "getUser", uid: UID }, updateUserRead(false)]);
  const second = await admin.cmdUnstop(world.deps, { postId: POST, uid: null });
  assert.equal(second.exitCode, 0);
  assert.deepEqual(second.lines, [
    `投稿 ID: ${POST}`,
    `相手（uid）: ${UID}（投稿の文書の持ち主）`,
    "アカウント: もう使える（書いていない）",
  ]);
  assert.deepEqual(userUpdatesOf(world), [updateUserRead(false)]);
  assert.deepEqual(world.misuse, []);
});

test("U16 unstop（控えから・投稿が無くなった後）: 控えの持ち主のアカウントを戻して 0", async () => {
  const world = stopWorld({ docs: { [`moderationRecords/${POST}`]: showRecord() }, account: stoppedAccount() });
  const { lines, exitCode } = await admin.cmdUnstop(world.deps, { postId: POST, uid: null });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    `相手（uid）: ${UID}（控えの持ち主（投稿の文書は無い））`,
    "アカウント: 戻した（使える）",
  ]);
  assert.deepEqual(world.reads, [...postsDocReads(), { op: "getUser", uid: UID }, updateUserRead(false)]);
  assert.deepEqual(world.misuse, []);
});

test("U16 unstop（--uid・投稿と控えが無くなった後）: 文書を読まずに、渡した uid のアカウントを戻して 0。isPrintableId の形でない uid は値を出さない", async () => {
  const world = stopWorld({ docs: {}, account: stoppedAccount() });
  const { lines, exitCode } = await admin.cmdUnstop(world.deps, { postId: null, uid: UID });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, [`相手（uid）: ${UID}（渡した uid）`, "アカウント: 戻した（使える）"]);
  assert.deepEqual(world.reads, [{ op: "getUser", uid: UID }, updateUserRead(false)]);

  const odd = stopWorld({ docs: {}, account: stoppedAccount() });
  const oddResult = await admin.cmdUnstop(odd.deps, { postId: null, uid: "名前の形" });
  assert.equal(oddResult.exitCode, 0);
  assert.deepEqual(oddResult.lines, ["相手（uid）: （形が合わない）（渡した uid）", "アカウント: 戻した（使える）"]);
  assert.deepEqual(odd.reads, [{ op: "getUser", uid: "名前の形" }, updateUserRead(false, "名前の形")]);
});

test("U16 unstop（アカウントが無い）: 書かずに 1（前提に合わない）。対照: 止めていれば戻して 0（上の試験）", async () => {
  const world = stopWorld({ account: missingAccount() });
  const { lines, exitCode } = await admin.cmdUnstop(world.deps, { postId: POST, uid: null });
  assert.equal(exitCode, 1);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    `相手（uid）: ${UID}（投稿の文書の持ち主）`,
    "アカウント: 無いので、戻すアカウントが無い（書いていない）",
  ]);
  assert.deepEqual(userUpdatesOf(world), []);
});

test("U16 unstop（断る側・相手が分からない）: 投稿も控えも無ければ、通報に書かれた投稿者でも戻さず、getUser 0 回で --uid の形を案内して 1", async () => {
  // 落ち先を種に入れる: 持ち主を書いた通報・止めているアカウント
  const world = stopWorld({ docs: {}, account: stoppedAccount() });
  const { lines, exitCode } = await admin.cmdUnstop(world.deps, { postId: POST, uid: null });
  assert.equal(exitCode, 1);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    "投稿の文書も控えも無いので、相手が分からない（投稿 ID を確かめる）",
    `  uid が分かっていれば: ${showCommand("unstop --uid <uid>")}`,
  ]);
  assert.deepEqual(world.reads, postsDocReads());
  assert.deepEqual(world.misuse, []);
});

test("U16 unstop（断る側・持ち主の形・2026-12-20 利用者の決定 ①）: posts と同じ 3 つで、getUser を呼ばずに 6 章を案内して 1。対照: 公開範囲の形だけなら戻す", async () => {
  const cases = [
    ["投稿の持ち主の形", showPost({ userId: "名前の形" }), null, "⚠️ 投稿の持ち主（userId）の形が合わない"],
    ["控えの持ち主の形", showPost(), showRecord({ ownerId: "名前の形" }), "⚠️ 控えの持ち主（ownerId）の形が合わない"],
    ["持ち主が違う", showPost(), showRecord({ ownerId: postsOtherUid() }), "⚠️ 投稿の持ち主と、控えの持ち主が違う（値は出さない）"],
  ];
  for (const [label, post, record, problem] of cases) {
    const docs = { [`posts/${POST}`]: post };
    if (record !== null) docs[`moderationRecords/${POST}`] = record;
    const world = stopWorld({ docs, account: stoppedAccount() });
    const { lines, exitCode } = await admin.cmdUnstop(world.deps, { postId: POST, uid: null });
    assert.equal(exitCode, 1, label);
    assert.deepEqual(
      lines,
      [`投稿 ID: ${POST}`, problem, "戻さない。手順書の 6 章（コンソールで行うとき）で、文書を確かめる"],
      label
    );
    assert.deepEqual(world.reads, postsDocReads(), label);
  }
  const control = stopWorld({
    docs: { [`posts/${POST}`]: showPost({ visibility: "secret" }), [`moderationRecords/${POST}`]: showRecord() },
    account: stoppedAccount(),
  });
  const done = await admin.cmdUnstop(control.deps, { postId: POST, uid: null });
  assert.equal(done.exitCode, 0);
  assert.deepEqual(userUpdatesOf(control), [updateUserRead(false)]);
});

test("U16 unstop（読めない・書けない）: アカウントの読み込みと updateUser の失敗は、同じ失敗を投げる。読めなければ書かない", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  const readFail = stopWorld({ account: { error: failure } });
  await assert.rejects(admin.cmdUnstop(readFail.deps, { postId: POST, uid: null }), (err) => err === failure);
  assert.deepEqual(userUpdatesOf(readFail), []);
  const writeFail = stopWorld({ account: stoppedAccount(), hooks: { updateError: failure } });
  await assert.rejects(admin.cmdUnstop(writeFail.deps, { postId: null, uid: UID }), (err) => err === failure);
  assert.deepEqual(writeFail.reads, [{ op: "getUser", uid: UID }, updateUserRead(false)]);
});

test("U16 setAccountDisabled（断る側）: disabled が真偽値でない・uid の形が違うと、getUser を呼ばずに TypeError（文言は固定）。対照: 正しい形なら読む", async () => {
  for (const disabled of ["true", 1, undefined, null]) {
    const { auth, calls } = fakeAuth({ user: { disabled: false } });
    await assert.rejects(
      admin.setAccountDisabled(auth, UID, disabled),
      (err) => err instanceof TypeError && /^post-admin: アカウントの有効・無効の手順の disabled/.test(err.message),
      String(disabled)
    );
    assert.deepEqual(calls, [], String(disabled));
  }
  for (const [label, uid] of BAD_UIDS) {
    const { auth, calls } = fakeAuth({ user: { disabled: false } });
    await assert.rejects(admin.setAccountDisabled(auth, uid, true), isUidArgError, label);
    assert.deepEqual(calls, [], label);
  }
  // 対照: 正しい形なら読む（もうその状態なので、updateUser を持たない偽物でも書かずに unchanged）
  const { auth, calls } = fakeAuth({ user: { disabled: true } });
  assert.equal(await admin.setAccountDisabled(auth, UID, true), "unchanged");
  assert.deepEqual(calls, [UID]);
});

// MARK: - U15 の前半 hideInTransaction（作業 5.2・design.md「post-admin」の「hide の最初の手の細部」）
//
// 控えを書くのと、投稿を非公開にするのを、1 つのトランザクションで行う（要件 3.2）。偽の世界は、トランザクションの中の
// 書き込みを溜めておき、中身の関数が通ったときだけまとめて当てる（投げたら 1 つも当てない＝全部か 0 か）。
// 本物の Firestore で片方が失敗したときの答えは、エミュレーターの試験（5.2 E4 の土台）で見る。

const { recordFingerprints: coreRecordFingerprints, OTHER_FIELDS_KEY } = require("./postModerationCore");

/**
 * 偽のサーバーの時刻の形（serverTimestamp が返す印の 1 個だけを作る）。
 * 本物の Firestore は、書いた後に時刻として読めるので、Core の readTime で読める形にする（seconds・nanoseconds が整数・
 * toMillis を持つ・ふつうのオブジェクトでない）。作業 11.1 の F1 で、読めない restoredAt を形の問題にしたため（2026-12-26 利用者の承認）。
 * 列挙される目印の欄 fake を残すのは、ほかの時刻と strict で比べたときに取り違えないため
 * （HandmadeTimestamp は値を private に持つので、違う時刻どうしでも同じと読まれる）。
 */
class FakeServerTime {
  constructor(seconds, nanoseconds) {
    this.fake = "serverTimestamp";
    this.seconds = seconds;
    this.nanoseconds = nanoseconds;
  }

  toMillis() {
    return this.seconds * 1000 + Math.floor(this.nanoseconds / 1000000);
  }
}

/** 偽のサーバーの時刻（serverTimestamp が返す印。日本時間の 12/19 2:00 として読める） */
const HIDE_SERVER_TIME = Object.freeze(new FakeServerTime(MIDNIGHT_JST_SECONDS + 2 * 60 * 60, 0));
/** 偽の「欄を消す」印（deleteField が返す印。作業 6.2 の restore で足した） */
const FAKE_DELETE_FIELD = Object.freeze({ fake: "deleteField" });

/**
 * update を当てた後の中身から、FAKE_DELETE_FIELD の欄を消す（本物の FieldValue.delete() と同じ結果にする）。
 * @param {Object} data
 * @returns {Object}
 */
function withoutDeletedFields(data) {
  return Object.fromEntries(Object.entries(data).filter(([, value]) => value !== FAKE_DELETE_FIELD));
}
/** 隠す試験のバケット（URL しか書かれていない写真を解くときに使う） */
const HIDE_BUCKET = "demo-hide.appspot.com";

/**
 * 隠すトランザクションの偽の世界。
 *   - docs: { "posts/<id>": 中身, "moderationRecords/<id>": 中身 }。種の物は書き換えず、トランザクションが通ったときだけ
 *     この世界の中の表（store）を新しい物に置き換える
 *   - runTransaction(fn): tx の get・create・set・update・delete を渡す。書く口は溜めておき、fn が通ったら、create は文書が無いこと・
 *     update は文書があることを全部確かめてから、まとめて当てる（どれか合わなければ 1 つも当てない）。
 *     delete（作業 6.2 の restore で足した）は文書を消す。update の値が FAKE_DELETE_FIELD なら、その欄を消す（FieldValue.delete() の代わり）
 *   - 書く口を呼んだ後に tx.get を呼んだら投げる（本物と同じ「読むのが先」の決まり）。set の合わせ書きの指定は misuse
 *   - トランザクションの外の口（文書の get・set・update・create・delete、batch、問い合わせ）は、呼ばれたら misuse に残して投げる
 *   - calls に、tx の口を順に残す（{ op, path, data? }）
 *   - hooks: getError(path)・writeError(op, path)（tx の書く口を呼んだときに投げる）・commitError（当てる前に投げる）
 */
function fakeHideWorld({ docs = {}, hooks = {} } = {}) {
  const store = new Map(Object.entries(docs));
  const calls = [];
  const misuse = [];
  let serverCalls = 0;
  const refuse =
    (name) =>
    (..._args) => {
      misuse.push(name);
      throw new Error(`偽の世界: ${name} は隠すトランザクションでは呼ばない口`);
    };
  const db = {
    collection(collection) {
      return {
        doc(id) {
          const path = `${collection}/${id}`;
          return {
            path,
            get: refuse("文書の get（トランザクションの外）"),
            set: refuse("set（トランザクションの外）"),
            update: refuse("update（トランザクションの外）"),
            create: refuse("create（トランザクションの外）"),
            delete: refuse("delete"),
          };
        },
        where: refuse("where"),
        get: refuse("問い合わせの get"),
        add: refuse("add"),
      };
    },
    doc: refuse("db.doc"),
    batch: refuse("batch"),
    getAll: refuse("getAll"),
    async runTransaction(fn) {
      const pending = [];
      const tx = {
        async get(ref) {
          if (pending.length > 0) {
            misuse.push("書いた後の tx.get");
            throw new Error("偽の世界: 書く口の後に読んだ（本物は読むのが先）");
          }
          calls.push({ op: "get", path: ref.path });
          const error = hooks.getError ? hooks.getError(ref.path) : undefined;
          if (error !== undefined) throw error;
          const exists = store.has(ref.path);
          return { exists, data: () => (exists ? store.get(ref.path) : undefined) };
        },
        create: (ref, data) => write("create", ref, data),
        set: (ref, data, options) => {
          if (options !== undefined) refuse("set の合わせ書き")();
          return write("set", ref, data);
        },
        update: (ref, data) => write("update", ref, data),
        delete: (ref) => write("delete", ref, undefined),
      };
      const write = (op, ref, data) => {
        calls.push({ op, path: ref.path, data });
        const error = hooks.writeError ? hooks.writeError(op, ref.path) : undefined;
        if (error !== undefined) throw error;
        pending.push({ op, path: ref.path, data });
        return tx;
      };
      const result = await fn(tx);
      if (hooks.commitError !== undefined) throw hooks.commitError;
      for (const { op, path } of pending) {
        if (op === "create" && store.has(path)) throw Object.assign(new Error("偽の世界: もうある"), { code: 6 });
        if (op === "update" && !store.has(path)) throw Object.assign(new Error("偽の世界: 文書が無い"), { code: 5 });
      }
      for (const { op, path, data } of pending) {
        if (op === "delete") {
          store.delete(path);
          continue;
        }
        store.set(path, op === "update" ? withoutDeletedFields({ ...store.get(path), ...data }) : { ...data });
      }
      return result;
    },
  };
  const deps = {
    db,
    auth: { getUser: refuse("getUser"), updateUser: refuse("updateUser") },
    photos: { stat: refuse("photos.stat"), list: refuse("photos.list"), copy: refuse("photos.copy"), remove: refuse("photos.remove") },
    projectId: "demo-hide",
    bucketName: HIDE_BUCKET,
    nowMs: () => {
      misuse.push("nowMs");
      return 0;
    },
    serverTimestamp: () => {
      serverCalls += 1;
      return HIDE_SERVER_TIME;
    },
  };
  return { deps, store, calls, misuse, serverCalls: () => serverCalls };
}

const HIDE_POST_PATH = `posts/${POST}`;
const HIDE_RECORD_PATH = `moderationRecords/${POST}`;

/** 書く口の呼び出しだけ（op・置き場所・中身） */
const hideWritesOf = (world) => world.calls.filter((call) => call.op !== "get");
/** 読む口の 2 つ（投稿 → 控え） */
const HIDE_READS = [
  { op: "get", path: HIDE_POST_PATH },
  { op: "get", path: HIDE_RECORD_PATH },
];

/** 隠す前の投稿の偽物（今の形の写真 1 枚＝本体・サムネイル・元の写真。公開） */
function hidePostData(overrides = {}) {
  return {
    userId: UID,
    visibility: "public",
    caption: "隠す試験の種",
    images: [{ storagePath: `posts/${UID}/public/aaaa.jpg`, thumbnailStoragePath: `thumbnails/${UID}/public/aaaa.jpg` }],
    originalImages: [{ storagePath: `originals/${UID}/public/aaaa.jpg` }],
    likesCount: 3,
    commentsCount: 1,
    createdAt: new HandmadeTimestamp(MIDNIGHT_JST_SECONDS - 3600, 0),
    updatedAt: new HandmadeTimestamp(MIDNIGHT_JST_SECONDS - 1800, 0),
    ...overrides,
  };
}

/** hidePostData の写真を、控えの planned の一覧にしたもの */
const HIDE_PLANNED = [
  { path: `posts/${UID}/public/aaaa.jpg`, state: "planned" },
  { path: `thumbnails/${UID}/public/aaaa.jpg`, state: "planned" },
  { path: `originals/${UID}/public/aaaa.jpg`, state: "planned" },
];

/** もう隠している控えの偽物（最初の 3 項目は、今の投稿から作る値と違う物にしておく） */
function hideRecordData(overrides = {}) {
  return {
    postId: POST,
    ownerId: UID,
    originalVisibility: "followers",
    hiddenAt: new HandmadeTimestamp(MIDNIGHT_JST_SECONDS, 0),
    fieldHashes: { caption: "最初の指紋の種" },
    photos: HIDE_PLANNED.map(({ path }) => ({ path, state: "moved" })),
    skippedCount: 0,
    ...overrides,
  };
}

test("U15 hideInTransaction（控えなし・公開）: 控えを作り、投稿は visibility だけを private にする。読むのが先・書くのは 1 回ずつ", async () => {
  const post = hidePostData();
  const world = fakeHideWorld({ docs: { [HIDE_POST_PATH]: post } });
  const result = await admin.hideInTransaction(world.deps, POST);
  assert.deepEqual(result, {
    outcome: "hidden",
    record: "created",
    madePrivate: true,
    addedPhotos: 3,
    ownerId: UID,
    photos: HIDE_PLANNED,
    skipped: [],
  });
  const expectedRecord = {
    postId: POST,
    ownerId: UID,
    originalVisibility: "public",
    hiddenAt: HIDE_SERVER_TIME,
    fieldHashes: coreRecordFingerprints(post),
    photos: HIDE_PLANNED,
    skippedCount: 0,
  };
  assert.deepEqual(world.calls, [
    ...HIDE_READS,
    { op: "create", path: HIDE_RECORD_PATH, data: expectedRecord },
    { op: "update", path: HIDE_POST_PATH, data: { visibility: "private" } },
  ]);
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH), expectedRecord);
  // 投稿は visibility だけが変わる（createdAt・updatedAt・いいねの数などは同じ物のまま）
  assert.deepEqual(world.store.get(HIDE_POST_PATH), { ...post, visibility: "private" });
  assert.equal(world.serverCalls(), 1);
  assert.deepEqual(world.misuse, []);
});

test("U15 hideInTransaction（欄が無い古い投稿・作業 5.2 の決定）: 元の公開範囲は absent、写真は古い形（3 段）も集める。対照: 欄がある投稿はその値", async () => {
  const old = hidePostData({
    images: [{ storagePath: `posts/${UID}/aaaa.jpg`, thumbnailStoragePath: `thumbnails/${UID}/aaaa.jpg` }],
    originalImages: undefined,
  });
  delete old.visibility;
  delete old.originalImages;
  const world = fakeHideWorld({ docs: { [HIDE_POST_PATH]: old } });
  const result = await admin.hideInTransaction(world.deps, POST);
  assert.equal(result.outcome, "hidden");
  assert.equal(result.madePrivate, true);
  const record = world.store.get(HIDE_RECORD_PATH);
  assert.equal(record.originalVisibility, admin.ORIGINAL_VISIBILITY_ABSENT);
  assert.equal(admin.ORIGINAL_VISIBILITY_ABSENT, "absent");
  assert.deepEqual(record.photos, [
    { path: `posts/${UID}/aaaa.jpg`, state: "planned" },
    { path: `thumbnails/${UID}/aaaa.jpg`, state: "planned" },
  ]);
  assert.deepEqual(world.store.get(HIDE_POST_PATH), { ...old, visibility: "private" });
  assert.deepEqual(world.misuse, []);

  // 対照: 欄がある投稿は、その値を控える
  for (const visibility of ["public", "followers"]) {
    const control = fakeHideWorld({ docs: { [HIDE_POST_PATH]: hidePostData({ visibility }) } });
    await admin.hideInTransaction(control.deps, POST);
    assert.equal(control.store.get(HIDE_RECORD_PATH).originalVisibility, visibility);
    assert.equal(control.store.get(HIDE_POST_PATH).visibility, "private");
  }
});

test("U15 hideInTransaction（控えなし・もう private）: 控えは作り（元の公開範囲は private）、投稿には書かない", async () => {
  const post = hidePostData({ visibility: "private" });
  const world = fakeHideWorld({ docs: { [HIDE_POST_PATH]: post } });
  const result = await admin.hideInTransaction(world.deps, POST);
  assert.equal(result.record, "created");
  assert.equal(result.madePrivate, false);
  assert.deepEqual(
    hideWritesOf(world).map(({ op, path }) => ({ op, path })),
    [{ op: "create", path: HIDE_RECORD_PATH }]
  );
  assert.equal(world.store.get(HIDE_RECORD_PATH).originalVisibility, "private");
  assert.equal(world.store.get(HIDE_POST_PATH), post);
});

test("U15 hideInTransaction（もう一度・要件 2.8, 3.3）: 2 回目は控えにも投稿にも書かず、サーバーの時刻も取らない。控えの最初の値は同じ", async () => {
  const world = fakeHideWorld({ docs: { [HIDE_POST_PATH]: hidePostData() } });
  await admin.hideInTransaction(world.deps, POST);
  const firstRecord = world.store.get(HIDE_RECORD_PATH);
  const firstPost = world.store.get(HIDE_POST_PATH);
  const before = world.calls.length;
  const again = await admin.hideInTransaction(world.deps, POST);
  assert.deepEqual(again, {
    outcome: "hidden",
    record: "kept",
    madePrivate: false,
    addedPhotos: 0,
    ownerId: UID,
    photos: HIDE_PLANNED,
    skipped: [],
  });
  assert.deepEqual(world.calls.slice(before), HIDE_READS);
  assert.equal(world.store.get(HIDE_RECORD_PATH), firstRecord);
  assert.equal(world.store.get(HIDE_POST_PATH), firstPost);
  assert.equal(world.serverCalls(), 1);
  assert.deepEqual(world.misuse, []);
});

test("U15 hideInTransaction（控えあり・公開範囲が戻されている）: 投稿だけを private に直し、控えの最初の値は書き換えない", async () => {
  const record = hideRecordData();
  const world = fakeHideWorld({ docs: { [HIDE_POST_PATH]: hidePostData({ visibility: "public" }), [HIDE_RECORD_PATH]: record } });
  const result = await admin.hideInTransaction(world.deps, POST);
  assert.equal(result.record, "kept");
  assert.equal(result.madePrivate, true);
  assert.deepEqual(result.photos, record.photos);
  assert.deepEqual(hideWritesOf(world), [{ op: "update", path: HIDE_POST_PATH, data: { visibility: "private" } }]);
  assert.equal(world.store.get(HIDE_RECORD_PATH), record);
  assert.equal(world.serverCalls(), 0);
});

test("U15 hideInTransaction（控えあり・写真が増えた・形が合わない写真が増えた）: 控えに無い写真を planned で後ろに足し、skippedCount を今の数にする。前の要素と最初の値は変えない", async () => {
  const record = hideRecordData({ photos: [{ path: `posts/${UID}/public/aaaa.jpg`, state: "moved" }] });
  const post = hidePostData({
    visibility: "private",
    images: [
      { storagePath: `posts/${UID}/public/aaaa.jpg` },
      { storagePath: `posts/${UID}/public/bbbb.jpg` },
      { storagePath: `posts/someone-else/public/cccc.jpg` },
    ],
  });
  delete post.originalImages;
  const world = fakeHideWorld({ docs: { [HIDE_POST_PATH]: post, [HIDE_RECORD_PATH]: record } });
  const result = await admin.hideInTransaction(world.deps, POST);
  const photos = [
    { path: `posts/${UID}/public/aaaa.jpg`, state: "moved" },
    { path: `posts/${UID}/public/bbbb.jpg`, state: "planned" },
  ];
  assert.deepEqual(result, {
    outcome: "hidden",
    record: "kept",
    madePrivate: false,
    addedPhotos: 1,
    ownerId: UID,
    photos,
    skipped: ["images[2].storagePath"],
  });
  assert.deepEqual(hideWritesOf(world), [{ op: "update", path: HIDE_RECORD_PATH, data: { photos, skippedCount: 1 } }]);
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH), { ...record, photos, skippedCount: 1 });
  // 前の要素は、同じ物のまま並ぶ
  assert.equal(world.store.get(HIDE_RECORD_PATH).photos[0], record.photos[0]);
  assert.equal(world.serverCalls(), 0);

  // skippedCount だけが違っても書く（写真は同じ一覧）
  const onlySkipped = fakeHideWorld({
    docs: { [HIDE_POST_PATH]: post, [HIDE_RECORD_PATH]: { ...record, photos, skippedCount: 0 } },
  });
  const second = await admin.hideInTransaction(onlySkipped.deps, POST);
  assert.equal(second.addedPhotos, 0);
  assert.deepEqual(hideWritesOf(onlySkipped), [{ op: "update", path: HIDE_RECORD_PATH, data: { photos, skippedCount: 1 } }]);
});

test("U15 hideInTransaction（restoredAt のある控え）: 新しく隠すものとして書き直す。前の写真は置き場所を残して state を planned に戻し（2026-12-20 利用者の決定）、無い写真を足す。結果の 2 項目は引き継ぎ、restoredAt は無くなる", async () => {
  const reviewedAt = new HandmadeTimestamp(MIDNIGHT_JST_SECONDS + 60, 0);
  const record = hideRecordData({
    // 前の一覧: 今の投稿にもある写真（移した）と、今の投稿には無い写真（元も先も無かった）
    photos: [
      { path: `posts/${UID}/public/aaaa.jpg`, state: "moved" },
      { path: `posts/${UID}/public/zzzz.jpg`, state: "missing" },
    ],
    skippedCount: 2,
    restoredAt: new HandmadeTimestamp(MIDNIGHT_JST_SECONDS + 120, 0),
    reviewResult: "no_violation",
    reviewedAt,
  });
  const post = hidePostData({ visibility: "public" });
  const world = fakeHideWorld({ docs: { [HIDE_POST_PATH]: post, [HIDE_RECORD_PATH]: record } });
  const result = await admin.hideInTransaction(world.deps, POST);
  const photos = [
    { path: `posts/${UID}/public/aaaa.jpg`, state: "planned" },
    { path: `posts/${UID}/public/zzzz.jpg`, state: "planned" },
    { path: `thumbnails/${UID}/public/aaaa.jpg`, state: "planned" },
    { path: `originals/${UID}/public/aaaa.jpg`, state: "planned" },
  ];
  assert.equal(result.record, "rewritten");
  assert.equal(result.madePrivate, true);
  assert.equal(result.addedPhotos, 2);
  const expected = {
    postId: POST,
    ownerId: UID,
    originalVisibility: "public",
    hiddenAt: HIDE_SERVER_TIME,
    fieldHashes: coreRecordFingerprints(post),
    photos,
    skippedCount: 0,
    reviewResult: "no_violation",
    reviewedAt,
  };
  assert.deepEqual(world.calls, [
    ...HIDE_READS,
    { op: "set", path: HIDE_RECORD_PATH, data: expected },
    { op: "update", path: HIDE_POST_PATH, data: { visibility: "private" } },
  ]);
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH), expected);
  assert.equal(Object.hasOwn(world.store.get(HIDE_RECORD_PATH), "restoredAt"), false);
  assert.equal(world.serverCalls(), 1);

  // 対照: 結果の 2 項目が無い控えなら、書き直した控えにも欄を作らない（undefined の欄も置かない）
  const plain = fakeHideWorld({
    docs: { [HIDE_POST_PATH]: post, [HIDE_RECORD_PATH]: hideRecordData({ restoredAt: record.restoredAt }) },
  });
  await admin.hideInTransaction(plain.deps, POST);
  const rewritten = plain.store.get(HIDE_RECORD_PATH);
  assert.equal(Object.hasOwn(rewritten, "reviewResult"), false);
  assert.equal(Object.hasOwn(rewritten, "reviewedAt"), false);
  assert.equal(Object.hasOwn(rewritten, "restoredAt"), false);
});

test("U15 hideInTransaction（断る側: 投稿が無い・要件 2.5）: 書かずに no_post と控えの有無を返す。対照: 投稿があれば書く", async () => {
  for (const docs of [{}, { [HIDE_RECORD_PATH]: hideRecordData() }]) {
    const world = fakeHideWorld({ docs });
    const result = await admin.hideInTransaction(world.deps, POST);
    assert.deepEqual(result, { outcome: "no_post", hasRecord: Object.hasOwn(docs, HIDE_RECORD_PATH) });
    assert.deepEqual(world.calls, HIDE_READS);
    assert.equal(world.serverCalls(), 0);
    assert.deepEqual(world.misuse, []);
  }
  const control = fakeHideWorld({ docs: { [HIDE_POST_PATH]: hidePostData() } });
  assert.equal((await admin.hideInTransaction(control.deps, POST)).outcome, "hidden");
  assert.equal(hideWritesOf(control).length, 2);
});

test("U15 hideInTransaction（断る側: 形が合わない）: 持ち主・公開範囲・控えの持ち主・控えの写真の一覧が壊れていれば、書かずに malformed。対照: 直せば書く", async () => {
  const badPhotoLists = [
    ["一覧でない", "x"],
    ["欄が無い", undefined],
    ["要素が null", [null]],
    ["要素が配列", [[]]],
    ["path が文字列でない", [{ path: 1, state: "moved" }]],
    ["state が知らない語", [{ path: `posts/${UID}/public/aaaa.jpg`, state: "done" }]],
  ];
  const cases = [
    ["持ち主の形", { [HIDE_POST_PATH]: hidePostData({ userId: "a/b" }) }, "投稿の持ち主（userId）の形が合わない"],
    ["持ち主が無い", { [HIDE_POST_PATH]: hidePostData({ userId: undefined }) }, "投稿の持ち主（userId）の形が合わない"],
    ["公開範囲が null", { [HIDE_POST_PATH]: hidePostData({ visibility: null }) }, "投稿の公開範囲（visibility）の形が合わない"],
    ["公開範囲が知らない値", { [HIDE_POST_PATH]: hidePostData({ visibility: "everyone" }) }, "投稿の公開範囲（visibility）の形が合わない"],
    [
      "控えの持ち主が違う",
      { [HIDE_POST_PATH]: hidePostData(), [HIDE_RECORD_PATH]: hideRecordData({ ownerId: "bbbbbbbbbbbbbbbbbbbbbbbbbbbb" }) },
      "投稿の持ち主と、控えの持ち主が違う（値は出さない）",
    ],
    [
      "控えの持ち主の形",
      { [HIDE_POST_PATH]: hidePostData(), [HIDE_RECORD_PATH]: hideRecordData({ ownerId: 7 }) },
      "控えの持ち主（ownerId）の形が合わない",
    ],
    ...badPhotoLists.map(([label, photos]) => [
      `控えの写真の一覧（${label}）`,
      { [HIDE_POST_PATH]: hidePostData(), [HIDE_RECORD_PATH]: hideRecordData({ photos }) },
      "控えの写真の一覧（photos）の形が合わない",
    ]),
    [
      "restoredAt のある控えの写真の一覧",
      { [HIDE_POST_PATH]: hidePostData(), [HIDE_RECORD_PATH]: hideRecordData({ photos: "x", restoredAt: jstMidnightPlus(120) }) },
      "控えの写真の一覧（photos）の形が合わない",
    ],
  ];
  for (const [label, docs, problem] of cases) {
    const world = fakeHideWorld({ docs });
    const result = await admin.hideInTransaction(world.deps, POST);
    assert.equal(result.outcome, "malformed", label);
    assert.ok(result.problems.includes(problem), label);
    assert.deepEqual(world.calls, HIDE_READS, label);
    assert.equal(world.serverCalls(), 0, label);
    assert.deepEqual(world.misuse, [], label);
  }
  // 対照: 形の合う控え（写真の一覧が空も含む）と、公開範囲の欄が無い投稿は書く
  for (const docs of [
    { [HIDE_POST_PATH]: hidePostData(), [HIDE_RECORD_PATH]: hideRecordData({ photos: [] }) },
    { [HIDE_POST_PATH]: hidePostData({ visibility: undefined }) },
  ]) {
    const control = fakeHideWorld({ docs });
    assert.equal((await admin.hideInTransaction(control.deps, POST)).outcome, "hidden");
    assert.ok(hideWritesOf(control).length > 0);
  }
});

test("U15 hideInTransaction（F1・控えの restoredAt が時刻として読めない）: 「戻した後」と読んで書き直さずに malformed。書く口・serverTimestamp は 0 回。対照: 読める restoredAt なら書き直す", async () => {
  for (const [label, restoredAt] of BAD_RESTORED_AT_CASES) {
    const world = fakeHideWorld({ docs: { [HIDE_POST_PATH]: hidePostData(), [HIDE_RECORD_PATH]: hideRecordData({ restoredAt }) } });
    const result = await admin.hideInTransaction(world.deps, POST);
    assert.equal(result.outcome, "malformed", label);
    assert.ok(result.problems.includes(RESTORED_AT_PROBLEM), label);
    assert.deepEqual(world.calls, HIDE_READS, label);
    assert.equal(world.serverCalls(), 0, label);
    assert.deepEqual(world.misuse, [], label);
  }
  const control = fakeHideWorld({
    docs: { [HIDE_POST_PATH]: hidePostData(), [HIDE_RECORD_PATH]: hideRecordData({ restoredAt: jstMidnightPlus(120) }) },
  });
  const controlResult = await admin.hideInTransaction(control.deps, POST);
  assert.equal(controlResult.outcome, "hidden");
  assert.equal(controlResult.record, "rewritten");
});

test("U15 hideInTransaction（失敗・要件 3.2）: 読めない・書く口が失敗・当てる前に失敗のどれも、同じ失敗を投げて、投稿も控えも変わらない", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  const scenes = [
    ["投稿が読めない", { getError: (path) => (path === HIDE_POST_PATH ? failure : undefined) }],
    ["控えが読めない", { getError: (path) => (path === HIDE_RECORD_PATH ? failure : undefined) }],
    ["投稿に書けない", { writeError: (op, path) => (path === HIDE_POST_PATH ? failure : undefined) }],
    ["控えに書けない", { writeError: (op, path) => (path === HIDE_RECORD_PATH ? failure : undefined) }],
    ["当てる前に失敗", { commitError: failure }],
  ];
  for (const [label, hooks] of scenes) {
    const post = hidePostData();
    const world = fakeHideWorld({ docs: { [HIDE_POST_PATH]: post }, hooks });
    await assert.rejects(admin.hideInTransaction(world.deps, POST), (err) => err === failure, label);
    assert.equal(world.store.get(HIDE_POST_PATH), post, label);
    assert.equal(world.store.has(HIDE_RECORD_PATH), false, label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U15 hideInTransaction（作業 5.2a）: 控えの指紋は recordFingerprints の形。知らない項目が 16,000 個あっても、知っている項目とまとめた 1 つだけ", async () => {
  const post = hidePostData({ extraNote: "知らない項目" });
  for (let i = 0; i < 16000; i++) post[`x${String(i).padStart(5, "0")}`] = true;
  const world = fakeHideWorld({ docs: { [HIDE_POST_PATH]: post } });
  const result = await admin.hideInTransaction(world.deps, POST);
  assert.equal(result.record, "created");
  const { fieldHashes } = world.store.get(HIDE_RECORD_PATH);
  assert.deepEqual(fieldHashes, coreRecordFingerprints(post));
  assert.ok(Object.hasOwn(fieldHashes, OTHER_FIELDS_KEY));
  assert.equal(Object.hasOwn(fieldHashes, "extraNote"), false);
  assert.ok(Object.keys(fieldHashes).length <= 26, "控えの指紋が、項目の数だけ増えた");
  assert.deepEqual(world.misuse, []);
});

test("U15 hideInTransaction（要件 8.5）: 控えにも答えにも、写真の URL・鍵・キャプション・表示名・位置が入らない（目印で見る）", async () => {
  const encoded = encodeURIComponent(`posts/${UID}/public/aaaa.jpg`);
  const post = markerPostData({
    images: [
      {
        url: `https://firebasestorage.googleapis.com/v0/b/${HIDE_BUCKET}/o/${encoded}?alt=media&token=${MARKER_TOKEN}`,
        thumbnail: MARKERS.thumbnailUrl,
        width: 1,
        height: 1,
        order: 0,
      },
    ],
    displayName: MARKERS.displayName,
  });
  const world = fakeHideWorld({ docs: { [HIDE_POST_PATH]: post } });
  const result = await admin.hideInTransaction(world.deps, POST);
  const record = world.store.get(HIDE_RECORD_PATH);
  // 空振りでないこと: URL から置き場所を 1 つ集め、キャプションと位置は指紋の項目としてだけ入る
  assert.deepEqual(record.photos, [{ path: `posts/${UID}/public/aaaa.jpg`, state: "planned" }]);
  assert.ok(Object.hasOwn(record.fieldHashes, "caption") && Object.hasOwn(record.fieldHashes, "location"));
  assert.deepEqual(result.skipped, ["images[0].thumbnail"]);
  assert.deepEqual(findMarkers([JSON.stringify(record), JSON.stringify(result)]), []);
});

// MARK: - U15 の後半 hide（作業 5.3・design.md「post-admin」の「hide の仕上げの細部」）
//
// 偽の世界は、隠すトランザクション（fakeHideWorld）と写真（fakePhotoWorld）をそのまま組み合わせ、数え直しの口
// （posts の where … count() と、users・publicProfiles の update）を足す。どの偽物の既定も変えない。
// ⚠️ 偽物と種はどれも関数の宣言にする（上の U21_SCENES から呼ばれるため）。

/**
 * hide の偽の世界。
 *   - docs: fakeHideWorld と同じ表（posts・moderationRecords に加えて、users・publicProfiles も置ける）
 *   - photos: fakePhotoWorld に最初に置く写真。photoHooks は fakePhotoWorld の hooks
 *   - hooks: fakeHideWorld の hooks（どのトランザクションにも効く）に加えて、txError(n)（n 回目のトランザクションを
 *     始めずに投げる）・countError(filters)・updateError(path)（数え直しの口）
 *   - 数え直しは、隠すトランザクションと同じ表を読んで書く（隠した後の公開範囲で数えるため）。数えるのは posts/ の文書だけ。
 *     トランザクションの外の update は users・publicProfiles だけに許す（ほかは fakeHideWorld のとおり misuse に残して投げる）
 *   - log: 口の呼ばれた順（"tx"・"stat <path>"・"copy <元>→<先>"・"remove <path>"・"count"・"update <path>"）
 * @param {{ docs?: Object, photos?: Object[], hooks?: Object, photoHooks?: Object }} [options]
 */
function fakeHideCommandWorld({ docs = {}, photos = [], hooks = {}, photoHooks = {} } = {}) {
  const hideWorld = fakeHideWorld({ docs, hooks });
  const photoWorld = fakePhotoWorld(photos, photoHooks);
  const { store, misuse } = hideWorld;
  const log = [];
  let txCount = 0;
  const refuse =
    (name) =>
    (..._args) => {
      misuse.push(name);
      throw new Error(`偽の世界: ${name} は hide では呼ばない口`);
    };
  const countQuery = (filters) => ({
    where: (field, operator, value) => countQuery([...filters, { field, operator, value }]),
    count: () => ({
      async get() {
        log.push("count");
        const error = hooks.countError ? hooks.countError(filters) : undefined;
        if (error !== undefined) throw error;
        let count = 0;
        for (const [path, data] of store) {
          if (!path.startsWith("posts/")) continue;
          if (filters.every((f) => f.operator === "==" && data[f.field] === f.value)) count += 1;
        }
        return { data: () => ({ count }) };
      },
    }),
    get: refuse("問い合わせの get"),
    orderBy: refuse("orderBy"),
    limit: refuse("limit"),
  });
  const db = {
    collection(collection) {
      const base = hideWorld.deps.db.collection(collection);
      return {
        doc(id) {
          const ref = base.doc(id);
          if (collection !== "users" && collection !== "publicProfiles") return ref;
          return {
            ...ref,
            async update(data) {
              log.push(`update ${ref.path}`);
              const error = hooks.updateError ? hooks.updateError(ref.path) : undefined;
              if (error !== undefined) throw error;
              if (!store.has(ref.path)) throw Object.assign(new Error("偽の世界: 文書が無い"), { code: 5 });
              store.set(ref.path, { ...store.get(ref.path), ...data });
            },
          };
        },
        where: collection === "posts" ? (field, operator, value) => countQuery([{ field, operator, value }]) : refuse("where"),
        get: refuse("問い合わせの get"),
        add: refuse("add"),
      };
    },
    doc: refuse("db.doc"),
    batch: refuse("batch"),
    getAll: refuse("getAll"),
    async runTransaction(fn) {
      txCount += 1;
      log.push("tx");
      const error = hooks.txError ? hooks.txError(txCount) : undefined;
      if (error !== undefined) throw error;
      return hideWorld.deps.db.runTransaction(fn);
    },
  };
  const gateway = {
    async stat(path) {
      log.push(`stat ${path}`);
      return photoWorld.photos.stat(path);
    },
    async list() {
      misuse.push("photos.list");
      throw new Error("偽の世界: hide は list を呼ばない");
    },
    async copy(src, destPath, custom) {
      log.push(`copy ${src.path}→${destPath}`);
      return photoWorld.photos.copy(src, destPath, custom);
    },
    async remove(path, generation) {
      log.push(`remove ${path}`);
      return photoWorld.photos.remove(path, generation);
    },
  };
  return {
    deps: { ...hideWorld.deps, db, photos: gateway },
    store,
    misuse,
    log,
    hideCalls: hideWorld.calls,
    photoWorld,
    serverCalls: hideWorld.serverCalls,
  };
}

/** 元の場所の名前から、運営だけの場所の名前を作る（試験の期待。uid の段を抜いて moderation/{uid}/{postId}/ の下へ） */
function hideHeldPath(path) {
  return `moderation/${UID}/${POST}/${path.replace(`/${UID}/`, "/")}`;
}

/** 同じ持ち主の、もう 1 件の公開の投稿（数え直しの数を、隠す投稿だけで決まらないようにする） */
function hideOtherPostId() {
  return "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
}

/**
 * hide の既定の種。隠す投稿（今の形の写真 3 枚・公開）・同じ持ち主の公開の投稿 1 件・users と publicProfiles の記録
 * （最初の postsCount は、数え直しの答えと違う 40・41）。写真は 3 枚とも元の場所にある。
 * @param {{ post?: Object, record?: Object, records?: boolean }} [options]
 */
function hideCommandSeed({ post = hidePostData(), record, records = true } = {}) {
  const docs = {
    [HIDE_POST_PATH]: post,
    [`posts/${hideOtherPostId()}`]: { userId: UID, visibility: "public" },
  };
  if (record !== undefined) docs[HIDE_RECORD_PATH] = record;
  if (records) {
    docs[`users/${UID}`] = { postsCount: 40, bio: "種の自己紹介" };
    docs[`publicProfiles/${UID}`] = { postsCount: 41, displayName: "種の表示名" };
  }
  return { docs, photos: HIDE_PLANNED.map(({ path }) => appPhoto(path)) };
}

/** 写真 1 枚を「元あり・先なし」から移すときの口の順（読む → 写す → 読み戻す → 元を消す → 読み直す） */
function hideHoldOps(path) {
  const held = hideHeldPath(path);
  return [`stat ${path}`, `stat ${held}`, `copy ${path}→${held}`, `stat ${held}`, `remove ${path}`, `stat ${path}`];
}

/** 読み直しの口の順（元 → 先） */
function hideRecheckOps(path) {
  return [`stat ${path}`, `stat ${hideHeldPath(path)}`];
}

/** 数え直しの口の順 */
function hideRecountOps() {
  return ["count", "count", `update users/${UID}`, `update publicProfiles/${UID}`];
}

/**
 * hide の次に流す 1 行。流し直せば進みうる「まだ」があれば（pending）、続きからの 1 行が先頭に付く。
 * コンソールで見る「まだ」だけなら（consoleOnly）、その案内が先頭に付く
 */
function hideNextLines({ pending = false, consoleOnly = false } = {}) {
  return [
    "次に流す 1 行:",
    ...(pending ? [`  続きから（同じ 1 行をもう一度）: ${showCommand(`hide ${POST}`)}`] : []),
    ...(consoleOnly ? ["  上の「まだ」はコンソールで見る（同じ 1 行を流し直しても進まない）"] : []),
    `  ほかの投稿を見る: ${showCommand(`posts ${POST}`)}`,
    `  今の状態を見る: ${showCommand(`show ${POST}`)}`,
  ];
}

/** 読み直しの行 */
function hideRecheckLine(held, remaining, neither, unreadable = 0) {
  const tail = unreadable > 0 ? `・読み直せなかった ${unreadable} 枚` : "";
  return (
    `読み直した結果（元の場所と運営だけの場所を、もう一度読んだ）: 運営だけの場所にある ${held} 枚・` +
    `元の場所に残っている ${remaining} 枚・どちらにも無い ${neither} 枚${tail}`
  );
}

/** 控えの写真の一覧（置き場所と state の組） */
function hideRecordPhotos(states) {
  return HIDE_PLANNED.map(({ path }, i) => ({ path, state: states[i] }));
}

/** 「まだのこと」の行だけを取り出す（「まだのこと:」の次から、読み直しの行の前まで） */
function hidePendingOf(lines) {
  const start = lines.findIndex((line) => line.startsWith("まだのこと"));
  const end = lines.findIndex((line) => line.startsWith("読み直した結果"));
  return lines.slice(start + 1, end);
}

const [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL] = HIDE_PLANNED.map(({ path }) => path);

test("U15 hide（控えなし・公開・写真 3 枚）: 隠す → 1 枚ずつ移す → 状態を書く → 読み直す → 数え直す の順。決まった行を出して 0", async () => {
  const seed = hideCommandSeed();
  const world = fakeHideCommandWorld(seed);
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    `持ち主（uid）: ${UID}（投稿の文書の持ち主）`,
    "済んだこと:",
    "  - 公開範囲: private にした",
    "  - 控え: 作った",
    "  - 写真: 控えの 3 枚のうち、移した（もう移してあった分を含む） 3 枚・もともと無かった 0 枚",
    "  - 控えの写真ごとの状態: 3 枚分を書いた",
    "  - 投稿数: users は数え直した・publicProfiles は数え直した",
    "まだのこと: 無い",
    hideRecheckLine(3, 0, 0),
    ...hideNextLines(),
  ]);
  // 順番: 隠すトランザクション → 写真（1 枚ずつ、並んだ順）→ 状態を書くトランザクション → 読み直し → 数え直し
  assert.deepEqual(world.log, [
    "tx",
    ...HIDE_PLANNED.flatMap(({ path }) => hideHoldOps(path)),
    "tx",
    ...HIDE_PLANNED.flatMap(({ path }) => hideRecheckOps(path)),
    ...hideRecountOps(),
  ]);
  // 控え: 写真ごとに moved（ほかの項目は、隠すトランザクションが書いたまま）。状態を書くトランザクションは photos だけを update
  const record = world.store.get(HIDE_RECORD_PATH);
  assert.deepEqual(record.photos, hideRecordPhotos(["moved", "moved", "moved"]));
  assert.equal(record.originalVisibility, "public");
  assert.deepEqual(world.hideCalls.slice(4), [
    { op: "get", path: HIDE_RECORD_PATH },
    { op: "update", path: HIDE_RECORD_PATH, data: { photos: hideRecordPhotos(["moved", "moved", "moved"]) } },
  ]);
  // 投稿は visibility だけ・写真は運営だけの場所へ・投稿数は全部 2・公開だけ 1（隠した投稿は公開に数えない）
  assert.deepEqual(world.store.get(HIDE_POST_PATH), { ...seed.docs[HIDE_POST_PATH], visibility: "private" });
  for (const { path } of HIDE_PLANNED) {
    assert.equal(world.photoWorld.store.has(path), false, path);
    assert.equal(world.photoWorld.store.has(hideHeldPath(path)), true, path);
  }
  assert.deepEqual(world.store.get(`users/${UID}`), { postsCount: 2, bio: "種の自己紹介" });
  assert.deepEqual(world.store.get(`publicProfiles/${UID}`), { postsCount: 1, displayName: "種の表示名" });
  // アカウント（getUser・updateUser）と今の時刻（nowMs）には触れない
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（同じ 1 行をもう一度・要件 2.8）: 2 回目は写さず消さず、控えにも投稿にも書かない。数え直しは同じ値。0", async () => {
  const world = fakeHideCommandWorld(hideCommandSeed());
  await admin.cmdHide(world.deps, { postId: POST });
  const record = world.store.get(HIDE_RECORD_PATH);
  const post = world.store.get(HIDE_POST_PATH);
  const logBefore = world.log.length;
  const callsBefore = world.hideCalls.length;
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines.slice(2, 9), [
    "済んだこと:",
    "  - 公開範囲: もう private だった（書いていない）",
    "  - 控え: もうあった（最初の控えは書き換えていない）",
    "  - 写真: 控えの 3 枚のうち、移した（もう移してあった分を含む） 3 枚・もともと無かった 0 枚",
    "  - 控えの写真ごとの状態: 書くものは無かった",
    "  - 投稿数: users は数え直した・publicProfiles は数え直した",
    "まだのこと: 無い",
  ]);
  // 写真は読むだけ（写す・消す 0 回）。トランザクションは読むだけ（書く口 0 回）
  const again = world.log.slice(logBefore);
  assert.deepEqual(
    again.filter((entry) => entry.startsWith("copy") || entry.startsWith("remove")),
    []
  );
  assert.deepEqual(
    world.hideCalls.slice(callsBefore).map(({ op }) => op),
    ["get", "get", "get"]
  );
  assert.equal(world.store.get(HIDE_RECORD_PATH), record);
  assert.equal(world.store.get(HIDE_POST_PATH), post);
  assert.equal(world.store.get(`publicProfiles/${UID}`).postsCount, 1);
  assert.equal(world.serverCalls(), 1);
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（1 枚が失敗しても残りを続ける・済んだ分だけ書く＝利用者の決定②）: 失敗と中身の違いは「まだ」で 1。もう一度流すと続きから", async () => {
  const seed = hideCommandSeed();
  // 元の写真（originals）は、運営だけの場所に中身の違う写真が先にある（conflict）
  seed.photos.push(heldPhoto(hideHeldPath(HIDE_ORIGINAL), { size: 99 }));
  let failCopy = true;
  const failure = Object.assign(new Error("偽の失敗"), { code: 503 });
  const world = fakeHideCommandWorld({
    ...seed,
    photoHooks: {
      copy: (src) => {
        if (failCopy && src.path === HIDE_THUMB) throw failure;
        return undefined;
      },
    },
  });
  const first = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(first.exitCode, 1);
  assert.deepEqual(hidePendingOf(first.lines), [
    `  - ${HIDE_THUMB}: 移す途中で失敗した（503）`,
    `  - ${HIDE_ORIGINAL}: 元の場所と運営だけの場所の両方にあって、中身が違う（触っていない。コンソールで見る）`,
  ]);
  assert.ok(first.lines.includes("  - 写真: 控えの 3 枚のうち、移した（もう移してあった分を含む） 1 枚・もともと無かった 0 枚"));
  assert.ok(first.lines.includes("  - 控えの写真ごとの状態: 1 枚分を書いた"));
  assert.ok(first.lines.includes(hideRecheckLine(2, 2, 0)));
  assert.deepEqual(first.lines.slice(-4), hideNextLines({ pending: true }));
  // 済んだ 1 枚だけ moved。失敗・中身の違う写真は planned のまま。中身の違う写真は、元も先も触らない
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, hideRecordPhotos(["moved", "planned", "planned"]));
  assert.equal(world.photoWorld.store.has(HIDE_ORIGINAL), true);
  assert.equal(world.photoWorld.store.get(hideHeldPath(HIDE_ORIGINAL)).size, 99);
  // 写真が「まだ」でも、数え直しまで流れている
  assert.deepEqual(world.log.slice(-4), hideRecountOps());

  // もう一度（失敗を外す）: 済んだ 1 枚は写さず、失敗した 1 枚だけを移す。中身の違う写真は「まだ」のまま
  failCopy = false;
  const logBefore = world.log.length;
  const second = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(second.exitCode, 1);
  assert.deepEqual(
    world.log.slice(logBefore).filter((entry) => entry.startsWith("copy")),
    [`copy ${HIDE_THUMB}→${hideHeldPath(HIDE_THUMB)}`]
  );
  assert.deepEqual(hidePendingOf(second.lines), [
    `  - ${HIDE_ORIGINAL}: 元の場所と運営だけの場所の両方にあって、中身が違う（触っていない。コンソールで見る）`,
  ]);
  // 残ったのは流し直しても進まない「まだ」だけなので、続きからの 1 行でなく、コンソールの案内を出す
  assert.deepEqual(second.lines.slice(-4), hideNextLines({ consoleOnly: true }));
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, hideRecordPhotos(["moved", "moved", "planned"]));
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（写真の「まだ」の理由）: 置き直された・写した先が違う・消した後も残る、をそれぞれの文で出す。元は消さない", async () => {
  const scenes = [
    ["changed", { copy: (src) => (src.path === HIDE_MAIN ? "changed" : undefined) }, "読んだ後に写真が置き直されたか"],
    [
      "mismatch",
      { stat: (path, n) => (path === hideHeldPath(HIDE_MAIN) && n === 2 ? heldPhoto(path, { size: 1 }) : undefined) },
      "写した先が期待と違った",
    ],
    ["remains", { stat: (path, n) => (path === HIDE_MAIN && n === 2 ? appPhoto(path) : undefined) }, "元を消した後も、元の場所に写真がある"],
  ];
  for (const [reason, photoHooks, words] of scenes) {
    const world = fakeHideCommandWorld({ ...hideCommandSeed(), photoHooks });
    const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
    assert.equal(exitCode, 1, reason);
    const pending = hidePendingOf(lines);
    assert.equal(pending.length, 1, reason);
    assert.ok(pending[0].startsWith(`  - ${HIDE_MAIN}: まだ移せていない（${words}`), reason);
    assert.equal(world.store.get(HIDE_RECORD_PATH).photos[0].state, "planned", reason);
    assert.deepEqual(world.misuse, [], reason);
  }
});

test("U15 hide（利用者の決定①）: 控えが moved の写真が元にも先にも無ければ、控えは書き換えずに「まだ」で 1。対照: planned なら missing と書いて 0", async () => {
  // 控えの 1 枚目が moved。その写真は、元にも先にも無い（ほかの 2 枚は元の場所にある）
  const record = hideRecordData({ originalVisibility: "public", photos: hideRecordPhotos(["moved", "planned", "planned"]) });
  const seed = hideCommandSeed({ post: hidePostData({ visibility: "private" }), record });
  seed.photos = seed.photos.filter((photo) => photo.path !== HIDE_MAIN);
  const world = fakeHideCommandWorld(seed);
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 1);
  assert.deepEqual(hidePendingOf(lines), [
    `  - ${HIDE_MAIN}: 控えでは移したのに、元の場所にも運営だけの場所にも無い（控えは書き換えていない。コンソールで確かめる）`,
  ]);
  assert.ok(lines.includes("  - 写真: 控えの 3 枚のうち、移した（もう移してあった分を含む） 2 枚・もともと無かった 0 枚"));
  assert.ok(lines.includes(hideRecheckLine(2, 0, 1)));
  assert.deepEqual(lines.slice(-4), hideNextLines({ consoleOnly: true }));
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, hideRecordPhotos(["moved", "moved", "moved"]));

  // 対照: 同じ写真が planned なら、もともと無かった（missing）と書いて済み
  const control = fakeHideCommandWorld({
    ...seed,
    docs: { ...seed.docs, [HIDE_RECORD_PATH]: { ...record, photos: hideRecordPhotos(["planned", "planned", "planned"]) } },
  });
  const result = await admin.cmdHide(control.deps, { postId: POST });
  assert.equal(result.exitCode, 0);
  assert.ok(result.lines.includes("  - 写真: 控えの 3 枚のうち、移した（もう移してあった分を含む） 2 枚・もともと無かった 1 枚"));
  assert.ok(result.lines.includes("  - 控えの写真ごとの状態: 3 枚分を書いた"));
  assert.deepEqual(control.store.get(HIDE_RECORD_PATH).photos, hideRecordPhotos(["missing", "moved", "moved"]));
  assert.deepEqual([...world.misuse, ...control.misuse], []);
});

test("U15 hide（state の進め方）: missing の写真が運営だけの場所にあれば moved に進める。moved・missing のままのものは書かない", async () => {
  const record = hideRecordData({ originalVisibility: "public", photos: hideRecordPhotos(["missing", "missing", "moved"]) });
  const seed = hideCommandSeed({ post: hidePostData({ visibility: "private" }), record });
  // 1 枚目は先にある（missing → moved）・2 枚目は元にも先にも無い（missing のまま）・3 枚目は先にある（moved のまま）
  seed.photos = [heldPhoto(hideHeldPath(HIDE_MAIN)), heldPhoto(hideHeldPath(HIDE_ORIGINAL))];
  const world = fakeHideCommandWorld(seed);
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 0);
  assert.ok(lines.includes("  - 控えの写真ごとの状態: 1 枚分を書いた"));
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, hideRecordPhotos(["moved", "missing", "moved"]));
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（形が合わない写真・要件 4.4）: 動かさず消さずに、件数と位置を出して 1。ほかの写真は移す", async () => {
  const post = hidePostData({
    images: [
      { storagePath: HIDE_MAIN, thumbnailStoragePath: HIDE_THUMB },
      { storagePath: "posts/cccccccccccccccccccccccccccc/public/cccc.jpg" },
    ],
  });
  const seed = hideCommandSeed({ post });
  seed.photos.push(appPhoto("posts/cccccccccccccccccccccccccccc/public/cccc.jpg"));
  const world = fakeHideCommandWorld(seed);
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 1);
  assert.deepEqual(hidePendingOf(lines), [
    "  - 形が合わない写真: 1 件（位置: images[1].storagePath。道具では動かさない・消さない。コンソールで見る）",
  ]);
  assert.deepEqual(lines.slice(-4), hideNextLines({ consoleOnly: true }));
  // 形の合わない写真には、読みにも行かない（元のまま）
  assert.equal(world.log.some((entry) => entry.includes("cccccccccccccccccccccccccccc")), false);
  assert.equal(world.photoWorld.store.has("posts/cccccccccccccccccccccccccccc/public/cccc.jpg"), true);
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, hideRecordPhotos(["moved", "moved", "moved"]));
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（控えの写真の置き場所の形が合わない要素）: 移さず読まず、置き場所は出さずに何枚目かだけを出して 1。ほかの写真は移す", async () => {
  const strange = "posts/cccccccccccccccccccccccccccc/public/目印でない.jpg";
  const record = hideRecordData({
    originalVisibility: "public",
    photos: [...hideRecordPhotos(["planned", "planned", "planned"]), { path: strange, state: "planned" }],
  });
  const seed = hideCommandSeed({ post: hidePostData({ visibility: "private" }), record });
  const world = fakeHideCommandWorld(seed);
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 1);
  assert.deepEqual(hidePendingOf(lines), ["  - 控えの写真の 4 枚目: 置き場所の形が合わない（動かしていない。コンソールで見る）"]);
  assert.deepEqual(lines.slice(-4), hideNextLines({ consoleOnly: true }));
  assert.equal(
    lines.some((line) => line.includes("cccccccccccccccccccccccccccc")),
    false
  );
  assert.equal(
    world.log.some((entry) => entry.includes("cccccccccccccccccccccccccccc")),
    false
  );
  // 済んだ 3 枚は moved。形の合わない要素はそのまま
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, [
    ...hideRecordPhotos(["moved", "moved", "moved"]),
    { path: strange, state: "planned" },
  ]);
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（要件 4.6）: 出す枚数は読み直しから作る。読み直しで元の場所に写真があれば「まだ」で 1。済みの枚数にも数えない", async () => {
  // 1 枚目の元を、3 回目に読んだとき（読み直し）だけ「ある」と答える（写真の手は moved と答えている）
  const world = fakeHideCommandWorld({
    ...hideCommandSeed(),
    photoHooks: { stat: (path, n) => (path === HIDE_MAIN && n === 3 ? appPhoto(path) : undefined) },
  });
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 1);
  assert.ok(lines.includes("  - 写真: 控えの 3 枚のうち、移した（もう移してあった分を含む） 2 枚・もともと無かった 0 枚"));
  assert.ok(lines.includes(hideRecheckLine(3, 1, 0)));
  assert.deepEqual(hidePendingOf(lines), [
    `  - ${HIDE_MAIN}: 読み直したら、移した直後と違った（元の場所: ある・運営だけの場所: ある）`,
  ]);
  // 読み直しの食い違いは、流し直せば進みうる
  assert.deepEqual(lines.slice(-4), hideNextLines({ pending: true }));
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（要件 5.6）: 読み直せなかった写真は 0 と数えず、読み直せなかった枚数と種類を出して 1", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 403 });
  const world = fakeHideCommandWorld({
    ...hideCommandSeed(),
    photoHooks: {
      stat: (path, n) => {
        if (path === hideHeldPath(HIDE_THUMB) && n === 3) throw failure;
        return undefined;
      },
    },
  });
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 1);
  assert.ok(lines.includes(hideRecheckLine(2, 0, 0, 1)));
  assert.ok(lines.includes("  - 写真: 控えの 3 枚のうち、移した（もう移してあった分を含む） 2 枚・もともと無かった 0 枚"));
  assert.deepEqual(hidePendingOf(lines), [`  - ${HIDE_THUMB}: 読み直せなかった（403）`]);
  assert.deepEqual(lines.slice(-4), hideNextLines({ pending: true }));
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（控えの state）: 書くトランザクションが失敗・隠した後に控えが変わった、のどちらも「まだ」で 1。読み直しと数え直しは続ける", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 10 });
  const failing = fakeHideCommandWorld({ ...hideCommandSeed(), hooks: { txError: (n) => (n === 2 ? failure : undefined) } });
  const first = await admin.cmdHide(failing.deps, { postId: POST });
  assert.equal(first.exitCode, 1);
  assert.deepEqual(hidePendingOf(first.lines), ["  - 控えの写真ごとの状態: 書けなかった（10）"]);
  assert.deepEqual(first.lines.slice(-4), hideNextLines({ pending: true }));
  assert.deepEqual(failing.store.get(HIDE_RECORD_PATH).photos, HIDE_PLANNED);
  assert.deepEqual(failing.log.slice(-4), hideRecountOps());

  // 写真を移している間に、控えに restoredAt が付いた（ほかの手が戻した）: 控えに書かない
  let changed = false;
  const world = fakeHideCommandWorld({
    ...hideCommandSeed(),
    photoHooks: {
      stat: (path, n) => {
        if (!changed && path === HIDE_ORIGINAL && n === 2) {
          changed = true;
          world.store.set(HIDE_RECORD_PATH, { ...world.store.get(HIDE_RECORD_PATH), restoredAt: 1 });
        }
        return undefined;
      },
    },
  });
  const second = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(second.exitCode, 1);
  assert.deepEqual(hidePendingOf(second.lines), [
    `  - 控えの写真ごとの状態: 書かなかった（隠した後に控えが変わっていた。${showCommand(`show ${POST}`)} で確かめる）`,
  ]);
  assert.deepEqual(second.lines.slice(-4), hideNextLines({ pending: true }));
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, HIDE_PLANNED);
  assert.deepEqual([...failing.misuse, ...world.misuse], []);
});

test("U15 hide（数え直し・要件 11.4）: 失敗は「まだ」で 1。記録が無いのは失敗にせず、作らずに 0", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 4 });
  const failing = fakeHideCommandWorld({ ...hideCommandSeed(), hooks: { countError: () => failure } });
  const first = await admin.cmdHide(failing.deps, { postId: POST });
  assert.equal(first.exitCode, 1);
  assert.deepEqual(hidePendingOf(first.lines), ["  - 投稿数: 数え直せなかった（4）"]);
  assert.deepEqual(first.lines.slice(-4), hideNextLines({ pending: true }));
  assert.equal(failing.store.get(`users/${UID}`).postsCount, 40);

  const world = fakeHideCommandWorld(hideCommandSeed({ records: false }));
  const second = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(second.exitCode, 0);
  assert.ok(
    second.lines.includes(
      "  - 投稿数: users は記録が無いので数えない（作らない）・publicProfiles は記録が無いので数えない（作らない）"
    )
  );
  assert.equal(world.store.has(`users/${UID}`), false);
  assert.equal(world.store.has(`publicProfiles/${UID}`), false);
  assert.deepEqual([...failing.misuse, ...world.misuse], []);
});

test("U15 hide（古い形の写真・欄が無い古い投稿）: 古い形（3 段）も運営だけの場所へ移し、元の公開範囲は absent と控えて 0", async () => {
  const legacy = [`posts/${UID}/aaab.jpg`, `thumbnails/${UID}/aaab.jpg`];
  const post = hidePostData({ images: [{ storagePath: legacy[0], thumbnailStoragePath: legacy[1] }] });
  delete post.visibility;
  delete post.originalImages;
  const seed = hideCommandSeed({ post });
  seed.photos = legacy.map((path) => appPhoto(path));
  const world = fakeHideCommandWorld(seed);
  const { exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 0);
  for (const path of legacy) {
    assert.equal(world.photoWorld.store.has(path), false, path);
    assert.equal(world.photoWorld.store.has(hideHeldPath(path)), true, path);
  }
  assert.equal(hideHeldPath(legacy[0]), `moderation/${UID}/${POST}/posts/aaab.jpg`);
  assert.equal(world.store.get(HIDE_RECORD_PATH).originalVisibility, "absent");
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（restoredAt のある控え＝戻した後・後始末の前）: 書き直して、元の場所に戻っていた写真を移し直す。運営だけの場所に残った写しを確かめて元を消し、0", async () => {
  const record = hideRecordData({
    originalVisibility: "public",
    photos: hideRecordPhotos(["moved", "moved", "moved"]),
    restoredAt: new HandmadeTimestamp(MIDNIGHT_JST_SECONDS + 120, 0),
  });
  const seed = hideCommandSeed({ record });
  // 戻した後なので、元の場所に写真があり、運営だけの場所にも写しが残っている（後始末の前）
  seed.photos.push(...HIDE_PLANNED.map(({ path }) => heldPhoto(hideHeldPath(path))));
  const world = fakeHideCommandWorld(seed);
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 0, lines.join("\n"));
  assert.deepEqual(lines.slice(2, 10), [
    "済んだこと:",
    "  - 公開範囲: private にした",
    "  - 控え: 戻した後だったので、新しく隠すものとして書き直した",
    "  - 写真: 控えの 3 枚のうち、移した（もう移してあった分を含む） 3 枚・もともと無かった 0 枚",
    "  - 控えの写真ごとの状態: 3 枚分を書いた",
    "  - 投稿数: users は数え直した・publicProfiles は数え直した",
    "まだのこと: 無い",
    hideRecheckLine(3, 0, 0),
  ]);
  // 残っていた写しを確かめて元を消すだけ（写さない）
  assert.deepEqual(
    world.log.filter((entry) => entry.startsWith("copy")),
    []
  );
  for (const { path } of HIDE_PLANNED) assert.equal(world.photoWorld.store.has(path), false, path);
  const rewritten = world.store.get(HIDE_RECORD_PATH);
  assert.equal(Object.hasOwn(rewritten, "restoredAt"), false);
  assert.deepEqual(rewritten.photos, hideRecordPhotos(["moved", "moved", "moved"]));
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（F4・restore が写真を元の場所へ戻した後、公開範囲のトランザクションの前で止まった控え）: 元の場所の写真を消して運営だけの場所を残し、控えの state は変えずに 0", async () => {
  // restoredAt なし・state は moved・投稿はまだ private。写真は元の場所（鍵は前の名前へ戻った形）と運営だけの場所の両方に同じ中身
  const record = hideRecordData({ originalVisibility: "public", photos: hideRecordPhotos(["moved", "moved", "moved"]) });
  const seed = hideCommandSeed({ post: hidePostData({ visibility: "private" }), record });
  seed.photos.push(...HIDE_PLANNED.map(({ path }) => heldPhoto(hideHeldPath(path))));
  const world = fakeHideCommandWorld(seed);
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 0, lines.join("\n"));
  for (const { path } of HIDE_PLANNED) {
    assert.equal(world.photoWorld.store.has(path), false, path);
    assert.equal(world.photoWorld.store.has(hideHeldPath(path)), true, hideHeldPath(path));
  }
  const after = world.store.get(HIDE_RECORD_PATH);
  assert.equal(Object.hasOwn(after, "restoredAt"), false);
  assert.deepEqual(after.photos, hideRecordPhotos(["moved", "moved", "moved"]));
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（控えあり・写真が増えた）: 控えに無い写真を足した枚数を出し、足した写真も移して 0", async () => {
  const record = hideRecordData({ originalVisibility: "public", photos: [{ path: HIDE_MAIN, state: "moved" }] });
  const seed = hideCommandSeed({ post: hidePostData({ visibility: "private" }), record });
  seed.photos = [heldPhoto(hideHeldPath(HIDE_MAIN)), appPhoto(HIDE_THUMB), appPhoto(HIDE_ORIGINAL)];
  const world = fakeHideCommandWorld(seed);
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 0, lines.join("\n"));
  assert.deepEqual(lines.slice(3, 8), [
    "  - 公開範囲: もう private だった（書いていない）",
    "  - 控え: もうあった（最初の控えは書き換えていない）・控えに無い写真を 2 枚足した",
    "  - 写真: 控えの 3 枚のうち、移した（もう移してあった分を含む） 3 枚・もともと無かった 0 枚",
    "  - 控えの写真ごとの状態: 2 枚分を書いた",
    "  - 投稿数: users は数え直した・publicProfiles は数え直した",
  ]);
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, hideRecordPhotos(["moved", "moved", "moved"]));
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（写真 0 枚の投稿）: 写真には触れず、状態も書かず（トランザクションも始めない）、数え直して 0", async () => {
  const post = hidePostData({ images: [] });
  delete post.originalImages;
  const world = fakeHideCommandWorld({ ...hideCommandSeed({ post }), photos: [] });
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines.slice(2), [
    "済んだこと:",
    "  - 公開範囲: private にした",
    "  - 控え: 作った",
    "  - 写真: 控えに写真が無い（移すものは無い）",
    "  - 控えの写真ごとの状態: 書くものは無かった",
    "  - 投稿数: users は数え直した・publicProfiles は数え直した",
    "まだのこと: 無い",
    hideRecheckLine(0, 0, 0),
    ...hideNextLines(),
  ]);
  assert.deepEqual(world.log, ["tx", ...hideRecountOps()]);
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（断る側: 投稿が無い・要件 2.5）: 写真にも数え直しにも触れずに 1。控えが残っていれば delete の 1 行。対照は 1 本目の試験", async () => {
  for (const withRecord of [false, true]) {
    const docs = withRecord ? { [HIDE_RECORD_PATH]: hideRecordData() } : {};
    const world = fakeHideCommandWorld({ docs, photos: HIDE_PLANNED.map(({ path }) => appPhoto(path)) });
    const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
    assert.equal(exitCode, 1);
    assert.deepEqual(lines, [
      `投稿 ID: ${POST}`,
      "投稿の文書が無いので、何も隠さない（隠すのは、投稿の文書がある投稿だけ）",
      withRecord ? `  消す（控えと運営だけの場所が残っている）: ${showCommand(`delete ${POST}`)}` : "  投稿 ID を確かめる",
    ]);
    assert.deepEqual(world.log, ["tx"]);
    assert.deepEqual(world.photoWorld.calls, []);
    assert.deepEqual(world.misuse, []);
  }
});

test("U15 hide（断る側: 形が合わない）: 写真にも数え直しにも触れずに、問題と 6 章を出して 1", async () => {
  const world = fakeHideCommandWorld(hideCommandSeed({ post: hidePostData({ userId: "a/b" }) }));
  const { lines, exitCode } = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(exitCode, 1);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    "⚠️ 投稿の持ち主（userId）の形が合わない",
    "隠さない。手順書の 6 章（コンソールで行うとき）で、文書を確かめる",
  ]);
  assert.deepEqual(world.log, ["tx"]);
  assert.deepEqual(world.photoWorld.calls, []);
  assert.deepEqual(world.misuse, []);
});

test("U15 hide（隠すトランザクションの失敗・Error Handling）: main が種類だけを出して 1。写真にも数え直しにも進まない", async (t) => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  const world = fakeHideCommandWorld({ ...hideCommandSeed(), hooks: { getError: () => failure } });
  const { exitCode, out, err } = await runMain(t, ["hide", POST], { env: {}, loadDeps: () => world.deps });
  assert.equal(exitCode, 1);
  assert.deepEqual(err, ["❌ 失敗しました: 14"]);
  assert.equal(out.length, 1, "接続先の行のほかに、何か出た");
  assert.deepEqual(world.log, ["tx"]);
  assert.deepEqual(world.photoWorld.calls, []);
  assert.equal(world.store.has(HIDE_RECORD_PATH), false);
  assert.deepEqual(world.misuse, []);
});

test("U15 hide: コマンドの表の hide は cmdHide・takedown は cmdTakedown", () => {
  assert.equal(admin.COMMANDS.hide, admin.cmdHide);
  assert.equal(admin.COMMANDS.takedown, admin.cmdTakedown);
});

/**
 * U21 の hide の場面の世界。投稿・写真の属性・users・publicProfiles に目印を入れる。
 *   - hide: 目印入りの投稿（目印のファイル名の写真 1 枚・別のバケットの URL の写真）を隠す。写真の鍵と属性も目印入り
 *   - hideErrors: 写真を写す・状態を書く・数え直す、がどれも目印入りのエラーで失敗する
 *   - hideOwner: 投稿の持ち主の欄が目印の文字
 *   - hideTxError: 隠すトランザクションが、目印入りのエラーで失敗する
 *   - hideNoPost: 投稿の文書が無く、目印入りの控えだけがある（作業 9.1 の断る道）
 *   - hideClean: 別のバケットの URL を外した投稿（形が合わない写真が無く、隠し終えて 0。作業 9.1 の「済んだ」）
 * @param {"hide"|"hideErrors"|"hideOwner"|"hideTxError"|"hideNoPost"|"hideClean"} kind
 */
function markerHideWorld(kind) {
  const markedPath = `posts/${UID}/public/目印の空.jpg`;
  const plainPath = `posts/${UID}/public/aaaa.jpg`;
  const post = markerPostData({
    images: [
      kind === "hideClean"
        ? { storagePath: markedPath, width: 1, height: 1, order: 0 }
        : { storagePath: markedPath, url: MARKERS.photoUrl, thumbnail: MARKERS.thumbnailUrl, width: 1, height: 1, order: 0 },
      { storagePath: plainPath, width: 1, height: 1, order: 1 },
    ],
    ...(kind === "hideOwner" ? { userId: MARKERS.displayName } : {}),
  });
  const docs = {
    [`posts/${POST}`]: post,
    [`users/${UID}`]: markerUserData(),
    [`publicProfiles/${UID}`]: { displayName: MARKERS.displayName, photoURL: MARKERS.profilePhotoUrl, postsCount: 1 },
  };
  if (kind === "hideNoPost") {
    delete docs[`posts/${POST}`];
    docs[HIDE_RECORD_PATH] = hideRecordData({ photos: [{ path: markedPath, state: "moved" }, { path: MARKERS.photoUrl, state: "moved" }], note: MARKERS.bio });
  }
  const photos = [
    appPhoto(markedPath, {
      custom: { firebaseStorageDownloadTokens: MARKERS.token, note: MARKERS.caption },
      headers: { contentType: "image/jpeg", contentDisposition: `inline; filename="${MARKERS.landmark}.jpg"` },
    }),
    appPhoto(plainPath, { custom: { firebaseStorageDownloadTokens: MARKERS.token } }),
  ];
  const hooks = {};
  const photoHooks = {};
  if (kind === "hideErrors") {
    // 目印のファイル名の写真は写すときに、ふつうの写真は読み直すときに失敗する。状態を書く・数え直すも失敗する
    photoHooks.copy = (src) => {
      if (src.path === markedPath) throw markerError();
      return undefined;
    };
    photoHooks.stat = (path, n) => {
      if (path === plainPath && n === 3) throw markerError();
      return undefined;
    };
    hooks.txError = (n) => (n === 2 ? markerError() : undefined);
    hooks.countError = () => markerError();
  }
  if (kind === "hideTxError") hooks.getError = () => markerError();
  const world = fakeHideCommandWorld({ docs, photos, hooks, photoHooks });
  return { deps: world.deps, reads: () => world.hideCalls.length };
}

// MARK: - U15・U16 takedown（作業 5.4・design.md「post-admin」の「takedown の細部」・要件 2.1, 2.3〜2.8, 5.4, 11.8）
//
// 偽の世界は、hide の世界（fakeHideCommandWorld）を包み、Auth（getUser・updateUser）と通報の問い合わせを足したもの。
// hide の世界の既定は変えない。口の呼ばれた順は、hide の世界と同じ log の 1 本の列で見る。
// ⚠️ 偽物と種はどれも関数の宣言にする（上の U21_SCENES から呼ばれるため）。

/**
 * takedown の偽の世界。
 *   - docs・photos・hooks・photoHooks: fakeHideCommandWorld と同じ（hooks の名前も同じ意味）
 *   - account: { user } か { error }（getUser の答え）。updateUser を受けると、user を書き換える
 *   - reports: showReport の形の配列（reports where … の答え。等式で本当に絞る）
 *   - authHooks: updateUserError()（updateUser を、書き換えずに投げる値）・reportsError()（通報の問い合わせを投げる値）
 *   - nowMs は showNowMs を返し、呼ばれた回数を nowCalls() に残す
 *   - log に足すもの: "getUser <uid>"・"updateUser <uid> <渡した中身の JSON>"・"now"（nowMs）・"reports <項目> <演算子> <値>"
 * @param {{ docs?: Object, photos?: Object[], hooks?: Object, photoHooks?: Object, account?: Object,
 *   reports?: Object[], authHooks?: Object }} [options]
 */
function fakeTakedownWorld({
  docs = {},
  photos = [],
  hooks = {},
  photoHooks = {},
  account = { user: { uid: UID, disabled: false } },
  reports = [showReport()],
  authHooks = {},
} = {}) {
  const world = fakeHideCommandWorld({ docs, photos, hooks, photoHooks });
  const { log, misuse } = world;
  let current = account;
  let nowCalls = 0;
  const refuse =
    (name) =>
    (..._args) => {
      misuse.push(name);
      throw new Error(`偽の世界: ${name} は takedown では呼ばない口`);
    };
  const auth = {
    async getUser(uid) {
      log.push(`getUser ${uid}`);
      if (Object.hasOwn(current, "error")) throw current.error;
      return current.user;
    },
    async updateUser(uid, props) {
      log.push(`updateUser ${uid} ${JSON.stringify(props)}`);
      const error = authHooks.updateUserError ? authHooks.updateUserError() : undefined;
      if (error !== undefined) throw error;
      current = { user: { ...current.user, ...props } };
      return { ...current.user };
    },
  };
  const baseDb = world.deps.db;
  const db = {
    ...baseDb,
    collection(name) {
      if (name !== "reports") return baseDb.collection(name);
      return {
        where(field, operator, value) {
          return {
            async get() {
              log.push(`reports ${field} ${operator} ${value}`);
              const error = authHooks.reportsError ? authHooks.reportsError() : undefined;
              if (error !== undefined) throw error;
              const hits = reports.filter((report) => operator === "==" && report.data[field] === value);
              return { docs: hits.map((report, i) => ({ id: `report-${i}`, data: () => report.data })) };
            },
            where: refuse("通報の問い合わせの where（2 つ目）"),
            orderBy: refuse("通報の問い合わせの orderBy"),
            limit: refuse("通報の問い合わせの limit"),
          };
        },
        doc: refuse("reports の doc"),
        get: refuse("reports の全件の get"),
        add: refuse("reports の add"),
      };
    },
  };
  const deps = {
    ...world.deps,
    db,
    auth,
    nowMs: () => {
      nowCalls += 1;
      log.push("now");
      return showNowMs();
    },
  };
  return { ...world, deps, nowCalls: () => nowCalls, account: () => current };
}

/** 止める手の口の順（読む → 止める） */
function takedownStopOps() {
  return [`getUser ${UID}`, `updateUser ${UID} {"disabled":true}`];
}

/** 通報の問い合わせの口 */
function takedownReportsOp() {
  return `reports postId == ${POST}`;
}

/**
 * takedown の次に流す 1 行。
 *   - pending: 流し直せば進みうる「まだ」がある（続きからの takedown の 1 行が先頭に付く）
 *   - consoleOnly: コンソールで見る「まだ」だけ
 *   - stop: 止める手の答え（changed・unchanged・missing）。null は止められなかった（1 時間後の行の代わりに posts の 1 行）
 *   - later: 1 時間後の時刻の表示
 */
function takedownNextLines({ pending = false, consoleOnly = false, stop = "changed", later } = {}) {
  return [
    "次に流す 1 行:",
    ...(pending ? [`  続きから（同じ 1 行をもう一度）: ${showCommand(`takedown ${POST}`)}`] : []),
    ...(consoleOnly ? ["  上の「まだ」はコンソールで見る（同じ 1 行を流し直しても進まない）"] : []),
    ...(stop === null
      ? [`  ほかの投稿を見る: ${showCommand(`posts ${POST}`)}`]
      : stopNextLines(UID, { withUnstop: stop !== "missing", ...(later !== undefined ? { later } : {}) })),
    `  今の状態を見る: ${showCommand(`show ${POST}`)}`,
  ];
}

/** 口の記録のうち、書く口（updateUser・写す・消す）だけ */
function takedownWritesOf(entries) {
  return entries.filter((entry) => entry.startsWith("updateUser") || entry.startsWith("copy") || entry.startsWith("remove"));
}

test("U15 takedown（偽物）: 既定の世界は、アカウントを読んで書き換え、通報を等式で絞って答える。ほかの口は misuse に残して投げる", async () => {
  const world = fakeTakedownWorld({
    reports: [showReport(), showReport({ postId: "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee" })],
  });
  assert.equal((await world.deps.auth.getUser(UID)).disabled, false);
  await world.deps.auth.updateUser(UID, { disabled: true });
  assert.equal((await world.deps.auth.getUser(UID)).disabled, true);
  const snap = await world.deps.db.collection("reports").where("postId", "==", POST).get();
  assert.equal(snap.docs.length, 1);
  assert.equal(world.deps.nowMs(), showNowMs());
  assert.deepEqual(world.misuse, []);
  assert.throws(() => world.deps.db.collection("reports").doc("x"));
  assert.deepEqual(world.misuse, ["reports の doc"]);
});

test("U15 takedown（控えなし・公開・使えるアカウント・要件 2.1, 2.3）: 隠す → 止める → 写真 → 状態 → 読み直し → 数え直し → 通報 の順。決まった行を出して 0", async () => {
  const seed = hideCommandSeed();
  const world = fakeTakedownWorld(seed);
  const { lines, exitCode } = await admin.cmdTakedown(world.deps, { postId: POST });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines, [
    `投稿 ID: ${POST}`,
    `持ち主（uid）: ${UID}（投稿の文書の持ち主）`,
    "済んだこと:",
    "  - 公開範囲: private にした",
    "  - 控え: 作った",
    "  - アカウント: 止めた",
    "  - 写真: 控えの 3 枚のうち、移した（もう移してあった分を含む） 3 枚・もともと無かった 0 枚",
    "  - 控えの写真ごとの状態: 3 枚分を書いた",
    "  - 投稿数: users は数え直した・publicProfiles は数え直した",
    "まだのこと: 無い",
    hideRecheckLine(3, 0, 0),
    ...takedownNextLines(),
  ]);
  // 順番: 隠すトランザクション → 止める → 今の時刻（1 時間後は止めた直後から）→ 写真（1 枚ずつ）
  //   → 状態を書くトランザクション → 読み直し → 数え直し → 通報（最後）
  assert.deepEqual(world.log, [
    "tx",
    ...takedownStopOps(),
    "now",
    ...HIDE_PLANNED.flatMap(({ path }) => hideHoldOps(path)),
    "tx",
    ...HIDE_PLANNED.flatMap(({ path }) => hideRecheckOps(path)),
    ...hideRecountOps(),
    takedownReportsOp(),
  ]);
  // 止めたのは投稿の文書の持ち主・投稿は visibility だけ・控えは moved・今の時刻は止めた後に 1 回だけ
  assert.equal(world.account().user.disabled, true);
  assert.deepEqual(world.store.get(HIDE_POST_PATH), { ...seed.docs[HIDE_POST_PATH], visibility: "private" });
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, hideRecordPhotos(["moved", "moved", "moved"]));
  assert.equal(world.nowCalls(), 1);
  assert.deepEqual(world.misuse, []);
});

test("U15 takedown（同じ 1 行をもう一度・要件 2.8）: 2 回目は updateUser・写す・消す・トランザクションの書く口がどれも 0 回で 0。1 時間後は、その回の今から", async () => {
  const world = fakeTakedownWorld(hideCommandSeed());
  await admin.cmdTakedown(world.deps, { postId: POST });
  const record = world.store.get(HIDE_RECORD_PATH);
  const post = world.store.get(HIDE_POST_PATH);
  const logBefore = world.log.length;
  const callsBefore = world.hideCalls.length;
  // 2 回目は 30 分後に流す
  const second = await admin.cmdTakedown({ ...world.deps, nowMs: () => showNowMs() + 30 * 60 * 1000 }, { postId: POST });
  assert.equal(second.exitCode, 0);
  assert.deepEqual(second.lines, [
    `投稿 ID: ${POST}`,
    `持ち主（uid）: ${UID}（投稿の文書の持ち主）`,
    "済んだこと:",
    "  - 公開範囲: もう private だった（書いていない）",
    "  - 控え: もうあった（最初の控えは書き換えていない）",
    "  - アカウント: もう止めてあった（書いていない）",
    "  - 写真: 控えの 3 枚のうち、移した（もう移してあった分を含む） 3 枚・もともと無かった 0 枚",
    "  - 控えの写真ごとの状態: 書くものは無かった",
    "  - 投稿数: users は数え直した・publicProfiles は数え直した",
    "まだのこと: 無い",
    hideRecheckLine(3, 0, 0),
    ...takedownNextLines({ stop: "unchanged", later: "2026-12-19 04:30（日本時間）" }),
  ]);
  assert.deepEqual(takedownWritesOf(world.log.slice(logBefore)), []);
  assert.deepEqual(
    world.hideCalls.slice(callsBefore).map(({ op }) => op),
    ["get", "get", "get"]
  );
  assert.equal(world.store.get(HIDE_RECORD_PATH), record);
  assert.equal(world.store.get(HIDE_POST_PATH), post);
  assert.deepEqual(world.misuse, []);
});

test("U15 takedown（断る側・投稿が無い・要件 2.5, 11.8）: 控えの持ち主や通報に書かれた投稿者で止めず、止める・写真・数え直し・通報が 0 回で 1（対照: 投稿があれば updateUser 1 回・0）", async () => {
  // 落ち先を種に入れる: 生きた持ち主の控え・持ち主を書いた通報・使えるアカウント・元の場所の写真（どれかへ落ちれば口が呼ばれる）
  const seed = hideCommandSeed({ record: hideRecordData() });
  delete seed.docs[HIDE_POST_PATH];
  const world = fakeTakedownWorld(seed);
  const refused = await admin.cmdTakedown(world.deps, { postId: POST });
  assert.equal(refused.exitCode, 1);
  assert.deepEqual(refused.lines, [
    `投稿 ID: ${POST}`,
    "投稿の文書が無いので、何も隠さず、何も止めない（隠すのも止めるのも、投稿の文書の持ち主だけから決める）",
    `  消す（控えと運営だけの場所が残っている）: ${showCommand(`delete ${POST}`)}`,
  ]);
  assert.deepEqual(world.log, ["tx"]);
  assert.deepEqual(
    world.hideCalls.map(({ op }) => op),
    ["get", "get"]
  );
  assert.equal(world.account().user.disabled, false);
  assert.equal(world.nowCalls(), 0);
  assert.deepEqual(world.misuse, []);

  // 控えも無ければ、投稿 ID を確かめる
  const bareSeed = hideCommandSeed();
  delete bareSeed.docs[HIDE_POST_PATH];
  const bare = fakeTakedownWorld(bareSeed);
  const nothing = await admin.cmdTakedown(bare.deps, { postId: POST });
  assert.equal(nothing.exitCode, 1);
  assert.deepEqual(nothing.lines.slice(2), ["  投稿 ID を確かめる"]);
  assert.deepEqual(bare.log, ["tx"]);
  assert.deepEqual(bare.misuse, []);

  // 対照: 投稿があれば止める（updateUser 1 回・0）
  const control = fakeTakedownWorld(hideCommandSeed());
  const done = await admin.cmdTakedown(control.deps, { postId: POST });
  assert.equal(done.exitCode, 0);
  assert.deepEqual(
    control.log.filter((entry) => entry.startsWith("updateUser")),
    [takedownStopOps()[1]]
  );
  assert.deepEqual(control.misuse, []);
});

test("U15 takedown（断る側・形・Error Handling）: 持ち主の形・公開範囲の形・控えの持ち主が違う・控えの写真の一覧の形、のどれも止めず移さずに 6 章を案内して 1", async () => {
  const cases = [
    ["投稿の持ち主の形", { post: hidePostData({ userId: "名前の形" }) }, "⚠️ 投稿の持ち主（userId）の形が合わない"],
    // stop は公開範囲の形では断らないが、takedown は隠せないので止めない（要件 2.3）
    ["公開範囲の形", { post: hidePostData({ visibility: "secret" }) }, "⚠️ 投稿の公開範囲（visibility）の形が合わない"],
    [
      "控えの持ち主が違う",
      { record: hideRecordData({ ownerId: "dddddddddddddddddddddddddddd" }) },
      "⚠️ 投稿の持ち主と、控えの持ち主が違う（値は出さない）",
    ],
    ["控えの写真の一覧の形", { record: hideRecordData({ photos: "一覧でない" }) }, "⚠️ 控えの写真の一覧（photos）の形が合わない"],
  ];
  for (const [label, seedOptions, problem] of cases) {
    const world = fakeTakedownWorld(hideCommandSeed(seedOptions));
    const { lines, exitCode } = await admin.cmdTakedown(world.deps, { postId: POST });
    assert.equal(exitCode, 1, label);
    assert.deepEqual(
      lines,
      [`投稿 ID: ${POST}`, problem, "隠さない・止めない。手順書の 6 章（コンソールで行うとき）で、文書を確かめる"],
      label
    );
    assert.deepEqual(world.log, ["tx"], label);
    assert.deepEqual(
      world.hideCalls.map(({ op }) => op),
      ["get", "get"],
      label
    );
    assert.equal(world.account().user.disabled, false, label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U15 takedown（F1・控えの restoredAt が時刻として読めない）: 止めず移さずに ⚠️ 問題の語と 6 章を案内して 1", async () => {
  for (const [label, restoredAt] of BAD_RESTORED_AT_CASES) {
    const world = fakeTakedownWorld(hideCommandSeed({ record: hideRecordData({ restoredAt }) }));
    const { lines, exitCode } = await admin.cmdTakedown(world.deps, { postId: POST });
    assert.equal(exitCode, 1, label);
    assert.deepEqual(
      lines,
      [`投稿 ID: ${POST}`, `⚠️ ${RESTORED_AT_PROBLEM}`, "隠さない・止めない。手順書の 6 章（コンソールで行うとき）で、文書を確かめる"],
      label
    );
    assert.deepEqual(world.log, ["tx"], label);
    assert.deepEqual(
      world.hideCalls.map(({ op }) => op),
      ["get", "get"],
      label
    );
    assert.equal(world.account().user.disabled, false, label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U15 takedown（隠すトランザクションの失敗・要件 2.3）: main が種類だけを出して 1。止める・写真・数え直し・通報へ進まない", async (t) => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  /** [説明, hooks] 読む口の失敗と、書き込みを確定する所の失敗 */
  const cases = [
    ["読む口の失敗", { getError: () => failure }],
    ["確定する所の失敗", { commitError: failure }],
  ];
  for (const [label, hooks] of cases) {
    const world = fakeTakedownWorld({ ...hideCommandSeed(), hooks });
    const { exitCode, out, err } = await runMain(t, ["takedown", POST], { env: {}, loadDeps: () => world.deps });
    assert.equal(exitCode, 1, label);
    assert.deepEqual(err, ["❌ 失敗しました: 14"], label);
    assert.equal(out.length, 1, `${label}: 接続先の行のほかに、何か出た`);
    assert.deepEqual(world.log, ["tx"], label);
    assert.equal(world.account().user.disabled, false, label);
    assert.equal(world.store.has(HIDE_RECORD_PATH), false, label);
    assert.equal(world.nowCalls(), 0, label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U15 takedown（アカウントが無い・Error Handling）: 止める必要が無いと出して、写真と数え直しを続けて 0。unstop の 1 行は出さない", async () => {
  const world = fakeTakedownWorld({ ...hideCommandSeed(), account: missingAccount() });
  const { lines, exitCode } = await admin.cmdTakedown(world.deps, { postId: POST });
  assert.equal(exitCode, 0);
  assert.ok(lines.includes("  - アカウント: もう無いので、止める必要が無い（書いていない）"));
  assert.ok(lines.includes("まだのこと: 無い"));
  const next = takedownNextLines({ stop: "missing" });
  assert.deepEqual(lines.slice(-next.length), next);
  assert.deepEqual(
    world.log.filter((entry) => entry.startsWith("updateUser")),
    []
  );
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, hideRecordPhotos(["moved", "moved", "moved"]));
  assert.deepEqual(world.misuse, []);
});

test("U15 takedown（アカウントが読めない・要件 2.7）: 「無い」と読まず「まだ」に入れ、写真は移して 1。1 時間後の行は出さず、続きから takedown（利用者の決定）", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: "auth/internal-error" });
  const world = fakeTakedownWorld({ ...hideCommandSeed(), account: { error: failure } });
  const { lines, exitCode } = await admin.cmdTakedown(world.deps, { postId: POST });
  assert.equal(exitCode, 1);
  assert.deepEqual(hidePendingOf(lines), ["  - アカウント: 止められなかった（auth/internal-error）"]);
  // 「済んだこと」には、アカウントの行を出さない（止める必要が無い、と読める行も出さない）
  const doneLines = lines.slice(lines.indexOf("済んだこと:") + 1, lines.findIndex((line) => line.startsWith("まだのこと")));
  assert.equal(
    doneLines.some((line) => line.startsWith("  - アカウント")),
    false
  );
  const next = takedownNextLines({ pending: true, stop: null });
  assert.deepEqual(lines.slice(-next.length), next);
  // 止める手の失敗で、残りを止めない（写真は移した・数え直した）
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, hideRecordPhotos(["moved", "moved", "moved"]));
  assert.deepEqual(world.log.slice(-5), [...hideRecountOps(), takedownReportsOp()]);
  assert.equal(world.nowCalls(), 0);
  assert.deepEqual(world.misuse, []);
});

test("U15 takedown（止める書き込みの失敗 → もう一度・要件 2.7, 2.8）: 1 回目は写真を移して 1。2 回目は updateUser だけを 1 回、写す・消す・トランザクションの書く口は 0 回で 0", async () => {
  let failUpdate = true;
  const failure = Object.assign(new Error("偽の失敗"), { code: "auth/internal-error" });
  const world = fakeTakedownWorld({
    ...hideCommandSeed(),
    authHooks: { updateUserError: () => (failUpdate ? failure : undefined) },
  });
  const first = await admin.cmdTakedown(world.deps, { postId: POST });
  assert.equal(first.exitCode, 1);
  assert.deepEqual(hidePendingOf(first.lines), ["  - アカウント: 止められなかった（auth/internal-error）"]);
  assert.equal(world.account().user.disabled, false);
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, hideRecordPhotos(["moved", "moved", "moved"]));

  failUpdate = false;
  const logBefore = world.log.length;
  const callsBefore = world.hideCalls.length;
  const second = await admin.cmdTakedown(world.deps, { postId: POST });
  assert.equal(second.exitCode, 0);
  assert.ok(second.lines.includes("  - アカウント: 止めた"));
  assert.deepEqual(takedownWritesOf(world.log.slice(logBefore)), [takedownStopOps()[1]]);
  assert.deepEqual(
    world.hideCalls.slice(callsBefore).map(({ op }) => op),
    ["get", "get", "get"]
  );
  assert.equal(world.account().user.disabled, true);
  assert.deepEqual(world.misuse, []);
});

test("U15 takedown（写真の失敗 → もう一度・要件 2.7, 2.8）: 1 回目は止めて「まだ」で 1・続きから takedown。2 回目は updateUser 0 回で、失敗した 1 枚だけを移して 0", async () => {
  let failCopy = true;
  const failure = Object.assign(new Error("偽の失敗"), { code: 503 });
  const world = fakeTakedownWorld({
    ...hideCommandSeed(),
    photoHooks: {
      copy: (src) => {
        if (failCopy && src.path === HIDE_THUMB) throw failure;
        return undefined;
      },
    },
  });
  const first = await admin.cmdTakedown(world.deps, { postId: POST });
  assert.equal(first.exitCode, 1);
  assert.deepEqual(hidePendingOf(first.lines), [`  - ${HIDE_THUMB}: 移す途中で失敗した（503）`]);
  assert.ok(first.lines.includes("  - アカウント: 止めた"));
  const next = takedownNextLines({ pending: true });
  assert.deepEqual(first.lines.slice(-next.length), next);

  failCopy = false;
  const logBefore = world.log.length;
  const second = await admin.cmdTakedown(world.deps, { postId: POST });
  assert.equal(second.exitCode, 0);
  assert.ok(second.lines.includes("  - アカウント: もう止めてあった（書いていない）"));
  assert.deepEqual(takedownWritesOf(world.log.slice(logBefore)), [
    `copy ${HIDE_THUMB}→${hideHeldPath(HIDE_THUMB)}`,
    `remove ${HIDE_THUMB}`,
  ]);
  assert.deepEqual(world.misuse, []);
});

test("U15 takedown（形が合わない写真・要件 4.4）: 止めて、ほかの写真は移し、コンソールで見る「まだ」だけなら続きからの 1 行を出さずに 1", async () => {
  const strange = "posts/cccccccccccccccccccccccccccc/public/cccc.jpg";
  const post = hidePostData({ images: [{ storagePath: HIDE_MAIN, thumbnailStoragePath: HIDE_THUMB }, { storagePath: strange }] });
  const seed = hideCommandSeed({ post });
  seed.photos.push(appPhoto(strange));
  const world = fakeTakedownWorld(seed);
  const { lines, exitCode } = await admin.cmdTakedown(world.deps, { postId: POST });
  assert.equal(exitCode, 1);
  assert.deepEqual(hidePendingOf(lines), [
    "  - 形が合わない写真: 1 件（位置: images[1].storagePath。道具では動かさない・消さない。コンソールで見る）",
  ]);
  assert.ok(lines.includes("  - アカウント: 止めた"));
  const next = takedownNextLines({ consoleOnly: true });
  assert.deepEqual(lines.slice(-next.length), next);
  assert.equal(world.photoWorld.store.has(strange), true);
  assert.deepEqual(world.misuse, []);
});

test("U15 takedown（通報に書かれた投稿者の食い違い・要件 2.4, 2.6）: 違う通報の件数だけを最後に出し（値は出さない）、止めるのは投稿の文書の持ち主。0", async () => {
  const other = "dddddddddddddddddddddddddddd";
  const world = fakeTakedownWorld({
    ...hideCommandSeed(),
    // 1 件目に違う投稿者を置く（通報の値を相手に使えば、getUser がその値で呼ばれる）
    reports: [showReport({ reportedUserId: other }), showReport(), showReport({ reportedUserId: other })],
  });
  const { lines, exitCode } = await admin.cmdTakedown(world.deps, { postId: POST });
  assert.equal(exitCode, 0);
  const nextAt = lines.indexOf("次に流す 1 行:");
  assert.deepEqual(lines.slice(nextAt - 2, nextAt), [
    hideRecheckLine(3, 0, 0),
    "⚠️ 通報に書かれた投稿者が、持ち主と違う通報: 2 件（値は出さない。相手にしたのは投稿の文書の持ち主だけ）",
  ]);
  assert.equal(
    lines.some((line) => line.includes(other)),
    false
  );
  assert.deepEqual(
    world.log.filter((entry) => entry.startsWith("getUser") || entry.startsWith("updateUser")),
    takedownStopOps()
  );
  assert.equal(world.log.at(-1), takedownReportsOp());
  assert.deepEqual(world.misuse, []);
});

test("U15 takedown（通報が読めない・利用者の決定）: 止めた行・写真・1 時間後の行は残し、確かめられなかったことと種類を「まだ」に入れて 1・続きから takedown（main も行を捨てない）", async (t) => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  const world = fakeTakedownWorld({ ...hideCommandSeed(), authHooks: { reportsError: () => failure } });
  const { exitCode, out, err } = await runMain(t, ["takedown", POST], { env: {}, loadDeps: () => world.deps });
  assert.equal(exitCode, 1);
  assert.deepEqual(err, []);
  const lines = out.slice(1);
  assert.deepEqual(hidePendingOf(lines), ["  - 通報に書かれた投稿者との食い違いを、確かめられなかった（14）"]);
  assert.ok(lines.includes("  - アカウント: 止めた"));
  const next = takedownNextLines({ pending: true });
  assert.deepEqual(lines.slice(-next.length), next);
  assert.equal(world.account().user.disabled, true);
  assert.deepEqual(world.misuse, []);
});

/**
 * U21 の takedown の場面の世界。hide の場面（markerHideWorld）と同じ目印入りの投稿・写真・users に、
 * 目印入りのアカウント（updateUser の答えも目印入り）と、目印入りの通報（書かれた投稿者は目印のメールアドレス）を足す。
 *   - takedown: 目印入りの投稿を隠して、使える目印入りのアカウントを止める
 *   - takedownErrors: 止める（updateUser）・写す・読み直す・状態を書く・数え直す・通報を読む、がどれも目印入りのエラーで失敗する
 *   - takedownReadError: アカウントが目印入りのエラーで読めない
 *   - takedownOwner: 投稿の持ち主の欄が目印の文字
 *   - takedownTxError: 隠すトランザクションが、目印入りのエラーで失敗する
 *   - takedownNoPost: 投稿の文書が無く、目印入りの控えだけがある（作業 9.1 の断る道）
 *   - takedownClean: 別のバケットの URL を外した投稿（形が合わない写真が無く、止めて隠し終えて 0。作業 9.1 の「済んだ」）
 * @param {"takedown"|"takedownErrors"|"takedownReadError"|"takedownOwner"|"takedownTxError"|"takedownNoPost"|"takedownClean"} kind
 */
function markerTakedownWorld(kind) {
  const markedPath = `posts/${UID}/public/目印の空.jpg`;
  const plainPath = `posts/${UID}/public/aaaa.jpg`;
  const post = markerPostData({
    images: [
      kind === "takedownClean"
        ? { storagePath: markedPath, width: 1, height: 1, order: 0 }
        : { storagePath: markedPath, url: MARKERS.photoUrl, thumbnail: MARKERS.thumbnailUrl, width: 1, height: 1, order: 0 },
      { storagePath: plainPath, width: 1, height: 1, order: 1 },
    ],
    ...(kind === "takedownOwner" ? { userId: MARKERS.displayName } : {}),
  });
  const docs = {
    [`posts/${POST}`]: post,
    [`users/${UID}`]: markerUserData(),
    [`publicProfiles/${UID}`]: { displayName: MARKERS.displayName, photoURL: MARKERS.profilePhotoUrl, postsCount: 1 },
  };
  if (kind === "takedownNoPost") {
    delete docs[`posts/${POST}`];
    docs[HIDE_RECORD_PATH] = hideRecordData({ photos: [{ path: markedPath, state: "moved" }, { path: MARKERS.photoUrl, state: "moved" }], note: MARKERS.bio });
  }
  const photos = [
    appPhoto(markedPath, {
      custom: { firebaseStorageDownloadTokens: MARKERS.token, note: MARKERS.caption },
      headers: { contentType: "image/jpeg", contentDisposition: `inline; filename="${MARKERS.landmark}.jpg"` },
    }),
    appPhoto(plainPath, { custom: { firebaseStorageDownloadTokens: MARKERS.token } }),
  ];
  const reports = [
    showReport({ reason: MARKERS.caption, reportedUserId: MARKERS.email, detail: MARKERS.landmark }),
    showReport({ reason: "spam" }),
  ];
  let account = { user: markerAuthUser() };
  const hooks = {};
  const photoHooks = {};
  const authHooks = {};
  if (kind === "takedownErrors") {
    // 目印のファイル名の写真は写すときに、ふつうの写真は読み直すときに失敗する（hide の場面と同じ）
    photoHooks.copy = (src) => {
      if (src.path === markedPath) throw markerError();
      return undefined;
    };
    photoHooks.stat = (path, n) => {
      if (path === plainPath && n === 3) throw markerError();
      return undefined;
    };
    hooks.txError = (n) => (n === 2 ? markerError() : undefined);
    hooks.countError = () => markerError();
    authHooks.updateUserError = () => markerError();
    authHooks.reportsError = () => markerError();
  }
  if (kind === "takedownReadError") account = { error: markerError() };
  if (kind === "takedownTxError") hooks.getError = () => markerError();
  const world = fakeTakedownWorld({ docs, photos, hooks, photoHooks, account, reports, authHooks });
  return { deps: world.deps, reads: () => world.hideCalls.length };
}

// MARK: - U17 restore の断る側（作業 6.1・design.md「restore」の流れ・要件 3.6, 3.7, 7.5, 11.8）
//
// restore はまだ COMMANDS につながない（つなぐのは 6.2・2026-12-25 利用者の決定）。判定の checkRestorable と、
// 断る行の restoreRefusalLines を直に見る。偽の世界は show と同じ fakeShowWorld（書く口・写真の口・updateUser を拒む）。
// ⚠️ 6.2・6.3 で期待が変わらないよう、答えの語と、狙った行の有無だけを見る（出す行を全文一致で固定しない）。
// ⚠️ 偽物と種はどれも関数の宣言にする。

/** 隠している投稿（公開範囲は private・知らない項目 1 つつき＝知らない項目の対照に使う） */
function restorePost(overrides = {}) {
  return showPost({ visibility: "private", caption: "戻す試験の種", likesCount: 2, extraNote: "知らない項目の種", ...overrides });
}

/** restorePost() のときの指紋を持つ控え（結果なし・戻していない） */
function restoreRecord(overrides = {}) {
  return showRecord({ fieldHashes: coreRecordFingerprints(restorePost()), ...overrides });
}

/** restore の判定の世界。投稿・控え（null なら置かない）と通報を置く */
function restoreWorld({ post = restorePost(), record = restoreRecord(), reports = [showReport()], hooks = {} } = {}) {
  const docs = {};
  if (post !== null) docs[`posts/${POST}`] = post;
  if (record !== null) docs[`moderationRecords/${POST}`] = record;
  return fakeShowWorld({ docs, reports, hooks });
}

/** 判定が読む口の順（投稿 → 控え → 通報） */
function restoreReads() {
  return [...postsDocReads(), reportsQueryRead()];
}

/**
 * 判定の答えを、答えの語と、渡した項目だけで確かめる（6.2・6.3 が答えに項目を足しても、この試験の期待は変わらない）。
 * @param {Object} actual checkRestorable の答え
 * @param {{ outcome: string }} expected 答えの語と、見たい項目
 * @param {string} [label]
 */
function assertGate(actual, expected, label) {
  for (const [key, value] of Object.entries(expected)) {
    assert.deepEqual(actual[key], value, `${label ?? ""} ${key}`);
  }
}

/** 判定が進むときの答え（答えの語と相手） */
function restoreProceed() {
  return { outcome: "proceed", ownerId: UID };
}

test("U17 restore の判定（控えが無い）: 通報に保全中があっても読まずに no_record。0 で「戻すものは無い」", async () => {
  const world = restoreWorld({ record: null, reports: [showReviewedReport("hold", jstMidnightPlus(90))] });
  const gate = await admin.checkRestorable(world.deps, POST);
  assertGate(gate, { outcome: "no_record" });
  assert.deepEqual(world.reads, postsDocReads());
  const refused = admin.restoreRefusalLines(POST, gate);
  assert.equal(refused.exitCode, 0);
  assert.ok(refused.lines[0].startsWith("控えが無いので、戻すものは無い"), refused.lines.join("\n"));
  assert.deepEqual(world.misuse, []);
});

test("U17 restore の判定（断る側・保全中・要件 3.7, 11.8）: 通報の最後の結果が hold なら held で 1。対照: 後から no_violation・violation を書けば進む", async () => {
  const held = restoreWorld({ reports: [showReviewedReport("hold", jstMidnightPlus(90))] });
  const gate = await admin.checkRestorable(held.deps, POST);
  assertGate(gate, { outcome: "held", broken: false });
  assert.deepEqual(held.reads, restoreReads());
  const refused = admin.restoreRefusalLines(POST, gate);
  assert.equal(refused.exitCode, 1);
  assert.ok(refused.lines.includes("  保全中は、戻す・消すを流さない（手順書の 3 章）"), refused.lines.join("\n"));
  assert.deepEqual(held.misuse, []);
  for (const result of ["no_violation", "violation"]) {
    const later = restoreWorld({
      reports: [showReviewedReport("hold", jstMidnightPlus(90)), showReviewedReport(result, jstMidnightPlus(120))],
    });
    assertGate(await admin.checkRestorable(later.deps, POST), restoreProceed(), result);
    assert.equal(admin.restoreRefusalLines(POST, restoreProceed()), null, result);
    assert.deepEqual(later.misuse, [], result);
  }
});

test("U17 restore の判定（断る側・保全中（通報なし）・要件 7.5, 11.8）: 控えだけに hold があれば held で 1。対照: 控えに結果が無ければ進む", async () => {
  const held = restoreWorld({ reports: [], record: restoreRecord({ reviewResult: "hold", reviewedAt: jstMidnightPlus(90) }) });
  assertGate(await admin.checkRestorable(held.deps, POST), { outcome: "held", broken: false });
  assert.deepEqual(held.misuse, []);
  const plain = restoreWorld({ reports: [] });
  assertGate(await admin.checkRestorable(plain.deps, POST), restoreProceed());
  assert.deepEqual(plain.misuse, []);
});

test("U17 restore の判定（断る側・壊れた値と食い違い）: 結果の形が合わない・同じ時刻で食い違う記録があれば、保全中として扱って 1", async () => {
  const cases = [
    ["控えの結果が知らない語", { record: restoreRecord({ reviewResult: "maybe", reviewedAt: jstMidnightPlus(90) }) }],
    ["控えの結果に時刻が無い", { record: restoreRecord({ reviewResult: "violation" }) }],
    [
      "同じ時刻で食い違う通報",
      { reports: [showReviewedReport("violation", jstMidnightPlus(90)), showReviewedReport("no_violation", jstMidnightPlus(90))] },
    ],
  ];
  for (const [label, options] of cases) {
    const world = restoreWorld(options);
    const gate = await admin.checkRestorable(world.deps, POST);
    assertGate(gate, { outcome: "held", broken: true }, label);
    const refused = admin.restoreRefusalLines(POST, gate);
    assert.equal(refused.exitCode, 1, label);
    assert.ok(refused.lines[0].includes("食い違う"), label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore の判定（断る側・中身が変わった・要件 3.6, 11.8）: 違う項目の名前だけを出して 1（上書きしない）。対照: いいね・コメントの数だけなら進む", async () => {
  const { visibility: _visibility, ...withoutVisibility } = restorePost();
  /** [説明, 今の投稿, 違う名前, 知らない項目に違いがあるか] */
  const changed = [
    ["キャプション", restorePost({ caption: "書き換えた" }), ["caption"], false],
    ["写真", restorePost({ images: [] }), ["images"], false],
    ["知らない項目", restorePost({ extraNote: "書き換えた知らない項目" }), [], true],
    ["公開範囲が public", restorePost({ visibility: "public" }), ["visibility"], false],
    ["公開範囲の欄が無い", withoutVisibility, ["visibility"], false],
  ];
  for (const [label, post, names, othersDiffer] of changed) {
    const world = restoreWorld({ post });
    const gate = await admin.checkRestorable(world.deps, POST);
    assertGate(gate, { outcome: "changed", names, othersDiffer }, label);
    const refused = admin.restoreRefusalLines(POST, gate);
    assert.equal(refused.exitCode, 1, label);
    assert.ok(refused.lines.includes("投稿の中身が、隠したときと違うので、戻さない（上書きしない）"), label);
    // 知らない項目の名前（extraNote）は出さない
    assert.equal(
      refused.lines.some((line) => line.includes("extraNote")),
      false,
      label
    );
    assert.deepEqual(world.misuse, [], label);
  }
  // 出す行の形: 知っている名前・知らない項目・公開範囲が private でなければ hide の 1 行
  assert.ok(
    admin.restoreRefusalLines(POST, { outcome: "changed", names: ["caption"], othersDiffer: true }).lines.includes(
      "  違う項目: caption・知らない項目（名前は出さない）"
    )
  );
  assert.ok(
    admin
      .restoreRefusalLines(POST, { outcome: "changed", names: ["visibility"], othersDiffer: false })
      .lines.includes(`  隠し直す: ${showCommand(`hide ${POST}`)}`)
  );
  // 対照: 数だけの違い・何も変えていない
  for (const [label, post] of [
    ["いいねの数", restorePost({ likesCount: 99 })],
    ["コメントの数", restorePost({ commentsCount: 5 })],
    ["変えていない", restorePost()],
  ]) {
    const world = restoreWorld({ post });
    assertGate(await admin.checkRestorable(world.deps, POST), restoreProceed(), label);
    assert.deepEqual(world.reads, restoreReads(), label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore の判定（断る側・投稿が無い・要件 3.6）: 隠した後に消された投稿は post_missing で 1。delete の 1 行を添える", async () => {
  const world = restoreWorld({ post: null });
  const gate = await admin.checkRestorable(world.deps, POST);
  assertGate(gate, { outcome: "post_missing", ownerId: UID });
  const refused = admin.restoreRefusalLines(POST, gate);
  assert.equal(refused.exitCode, 1);
  assert.ok(refused.lines.includes(`  消す（控えと運営だけの場所が残っている）: ${showCommand(`delete ${POST}`)}`));
  assert.deepEqual(world.misuse, []);
});

test("U17 restore の判定（断る側・形）: 持ち主の形・持ち主が違う・公開範囲の形・控えの写真の一覧や指紋の形が合わなければ malformed で 6 章へ", async () => {
  const cases = [
    ["投稿の持ち主の形", { post: restorePost({ userId: "名前の形" }) }, "投稿の持ち主（userId）の形が合わない"],
    ["持ち主が違う", { record: restoreRecord({ ownerId: "dddddddddddddddddddddddddddd" }) }, "投稿の持ち主と、控えの持ち主が違う（値は出さない）"],
    ["公開範囲の形", { post: restorePost({ visibility: "secret" }) }, "投稿の公開範囲（visibility）の形が合わない"],
    ["控えの写真の一覧", { record: restoreRecord({ photos: "一覧でない" }) }, "控えの写真の一覧（photos）の形が合わない"],
    ["控えの指紋が配列", { record: restoreRecord({ fieldHashes: [] }) }, "控えの指紋（fieldHashes）の形が合わない"],
    ["控えの指紋の値が数", { record: restoreRecord({ fieldHashes: { caption: 1 } }) }, "控えの指紋（fieldHashes）の形が合わない"],
  ];
  for (const [label, options, problem] of cases) {
    const world = restoreWorld(options);
    const gate = await admin.checkRestorable(world.deps, POST);
    assert.equal(gate.outcome, "malformed", label);
    assert.ok(gate.problems.includes(problem), label);
    const refused = admin.restoreRefusalLines(POST, gate);
    assert.equal(refused.exitCode, 1, label);
    assert.equal(refused.lines.at(-1), "戻さない。手順書の 6 章（コンソールで行うとき）で、文書を確かめる", label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore の判定（戻した後）: restoredAt があれば、中身が変わっていても cleanup（後始末へ）。保全中なら restoredAt があっても held", async () => {
  const restoredAt = jstMidnightPlus(100);
  const cleanup = restoreWorld({ post: restorePost({ caption: "戻した後に書き換えた" }), record: restoreRecord({ restoredAt }) });
  const gate = await admin.checkRestorable(cleanup.deps, POST);
  assertGate(gate, { outcome: "cleanup", ownerId: UID });
  assert.equal(admin.restoreRefusalLines(POST, gate), null);
  const held = restoreWorld({ record: restoreRecord({ restoredAt }), reports: [showReviewedReport("hold", jstMidnightPlus(90))] });
  assertGate(await admin.checkRestorable(held.deps, POST), { outcome: "held", broken: false });
  assert.deepEqual([...cleanup.misuse, ...held.misuse], []);
});

test("U17 restore（F1・控えの restoredAt が時刻として読めない）: 後始末へ進まずに malformed で 6 章。判定だけ読んで、書く口・写す口・消す口に触れずに 1（運営だけの場所の写真も控えも残る）", async () => {
  for (const [label, restoredAt] of BAD_RESTORED_AT_CASES) {
    const gateWorld = restoreWorld({ record: restoreRecord({ restoredAt }) });
    const gate = await admin.checkRestorable(gateWorld.deps, POST);
    assert.equal(gate.outcome, "malformed", label);
    assert.ok(gate.problems.includes(RESTORED_AT_PROBLEM), label);
    assert.deepEqual(gateWorld.misuse, [], label);

    const seed = restoreCommandSeed({ record: { restoredAt } });
    const world = fakeRestoreWorld(seed);
    const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
    assert.equal(exitCode, 1, `${label}\n${lines.join("\n")}`);
    assert.ok(lines.includes(`⚠️ ${RESTORED_AT_PROBLEM}`), `${label}\n${lines.join("\n")}`);
    assert.equal(lines.at(-1), "戻さない。手順書の 6 章（コンソールで行うとき）で、文書を確かめる", label);
    assert.deepEqual(world.log, restoreGateOps(), label);
    assert.deepEqual(restoreWritesOf(world), [], label);
    assert.equal(world.store.get(HIDE_RECORD_PATH).restoredAt, restoredAt, label);
    for (const path of [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL]) {
      assert.equal(world.photoWorld.store.has(hideHeldPath(path)), true, `${label} ${path}`);
    }
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore の判定（読めない）: 文書・通報の読み込みの失敗は、同じ失敗を投げる（0 件・「無い」と読み替えない）", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  const docFail = restoreWorld({ hooks: { getError: (path) => (path === `moderationRecords/${POST}` ? failure : undefined) } });
  await assert.rejects(admin.checkRestorable(docFail.deps, POST), (err) => err === failure);
  assert.deepEqual(docFail.reads, postsDocReads());
  // 通報が保全中の世界で、通報だけが読めない（0 件と読めば進んでしまう）
  const queryFail = restoreWorld({
    reports: [showReviewedReport("hold", jstMidnightPlus(90))],
    hooks: { queryError: (collection) => (collection === "reports" ? failure : undefined) },
  });
  await assert.rejects(admin.checkRestorable(queryFail.deps, POST), (err) => err === failure);
  assert.deepEqual([...docFail.misuse, ...queryFail.misuse], []);
});

test("U17 restore の判定（出してはいけないもの・要件 8.5）: 目印入りの投稿を書き換えても、答えと行に目印が出ない", async () => {
  const before = markerPostData({ visibility: "private" });
  const now = markerPostData({ visibility: "private", caption: MARKERS.bio, [MARKERS.landmark]: MARKERS.city });
  const world = restoreWorld({
    post: now,
    record: showRecord({ fieldHashes: coreRecordFingerprints(before) }),
    reports: [showReport({ reason: MARKERS.caption, reportedUserId: MARKERS.email })],
  });
  const gate = await admin.checkRestorable(world.deps, POST);
  // 空振りでないこと: キャプションと、目印の名前の知らない項目の違いを見つけている
  assertGate(gate, { outcome: "changed", names: ["caption"], othersDiffer: true });
  const refused = admin.restoreRefusalLines(POST, gate);
  assert.deepEqual(findMarkers([JSON.stringify(gate), ...refused.lines]), []);
  assert.deepEqual(world.misuse, []);
});

// MARK: - U17 restore（作業 6.2・design.md「restore」の流れと「戻す側の細部」・要件 2.8, 3.4, 3.5, 3.8, 4.7, 11.4）
//
// 写真を元の場所へ戻す → 公開範囲と restoredAt のトランザクション → 後始末（先を消す → 一覧 → 数え直す → 控えを消す → 読み直す）。
// 偽の世界は hide の偽物（fakeHideCommandWorld）の上に、判定が読む口（トランザクションの外の文書の get・作成と更新の時刻つきの通報）と、
// 一覧の口（photos.list）と、欄を消す口（deleteField）を足したもの。Auth と nowMs は、呼べば misuse に残して投げる。
// ⚠️ 6.3 で期待が変わらないよう、出す行は狙った行の有無で見る（全文一致にしない）。世界の中身・書く口・口の順はそのまま見る。
// ⚠️ 偽物と種はどれも関数の宣言にする（上の U21_SCENES から呼ばれるため）。

/**
 * restore の偽の世界。
 *   - docs・photos・hooks・photoHooks: fakeHideCommandWorld と同じ（hooks.txError(n) は n 回目のトランザクションを始めずに投げる）
 *   - reports: [{ data, createTime, updateTime }]（showReport の形）。where の等式で絞り、時刻つきで答える
 *     （時刻を返さないと、結果のある通報が 1 件も数えられず、保全中を素通しするため）
 *   - restoreHooks: getError(path, n)（トランザクションの外の文書の get。n はその置き場所を読んだ回数）・
 *     reportsError()・listError(n)（n 回目の一覧）
 *   - log に、fakeHideCommandWorld の口に加えて "get <path>"・"reports <field> <op> <value>"・"list <prefix>" を残す
 * @param {{ docs?: Object, photos?: Object[], reports?: Object[], hooks?: Object, photoHooks?: Object, restoreHooks?: Object }} [options]
 */
function fakeRestoreWorld({ docs = {}, photos = [], reports = [], hooks = {}, photoHooks = {}, restoreHooks = {} } = {}) {
  const world = fakeHideCommandWorld({ docs, photos, hooks, photoHooks });
  const { store, log, misuse } = world;
  const getCount = new Map();
  let listCount = 0;
  const refuse =
    (name) =>
    (..._args) => {
      misuse.push(name);
      throw new Error(`偽の世界: ${name} は restore では呼ばない口`);
    };
  const baseDb = world.deps.db;
  const reportsCollection = {
    where(field, operator, value) {
      return {
        async get() {
          log.push(`reports ${field} ${operator} ${value}`);
          const error = restoreHooks.reportsError ? restoreHooks.reportsError() : undefined;
          if (error !== undefined) throw error;
          const hits = reports.filter((report) => operator === "==" && report.data[field] === value);
          return {
            docs: hits.map((report, i) => ({
              id: `report-${i}`,
              data: () => report.data,
              createTime: report.createTime,
              updateTime: report.updateTime,
            })),
          };
        },
        where: refuse("通報の問い合わせの where（2 つ目）"),
        orderBy: refuse("通報の問い合わせの orderBy"),
        limit: refuse("通報の問い合わせの limit"),
      };
    },
    doc: refuse("reports の doc"),
    get: refuse("reports の全件の get"),
    add: refuse("reports の add"),
  };
  const db = {
    ...baseDb,
    collection(name) {
      if (name === "reports") return reportsCollection;
      const base = baseDb.collection(name);
      if (name !== "posts" && name !== "moderationRecords") return base;
      return {
        ...base,
        doc(id) {
          const ref = base.doc(id);
          return {
            ...ref,
            // 判定と読み直しの、トランザクションの外の読み（書く口は fakeHideWorld のまま拒む）
            async get() {
              const n = (getCount.get(ref.path) ?? 0) + 1;
              getCount.set(ref.path, n);
              log.push(`get ${ref.path}`);
              const error = restoreHooks.getError ? restoreHooks.getError(ref.path, n) : undefined;
              if (error !== undefined) throw error;
              const exists = store.has(ref.path);
              return { exists, data: () => (exists ? store.get(ref.path) : undefined) };
            },
          };
        },
      };
    },
  };
  const photosGateway = {
    ...world.deps.photos,
    async *list(prefix) {
      listCount += 1;
      log.push(`list ${prefix}`);
      if (typeof prefix !== "string" || !prefix.endsWith("/")) {
        misuse.push("末尾が / でない一覧");
        throw new Error("偽の世界: 一覧の接頭辞は、末尾を / にする");
      }
      const error = restoreHooks.listError ? restoreHooks.listError(listCount) : undefined;
      if (error !== undefined) throw error;
      for (const path of [...world.photoWorld.store.keys()].sort()) {
        if (path.startsWith(prefix)) yield path;
      }
    },
  };
  const deps = { ...world.deps, db, photos: photosGateway, deleteField: () => FAKE_DELETE_FIELD };
  return { ...world, deps };
}

/** 隠す前の投稿（hide の種と同じ写真 3 枚＝本体・サムネイル・元の写真）。元の公開範囲が absent なら欄が無い */
function restoreBeforePost(original = "public") {
  const post = hidePostData();
  return original === admin.ORIGINAL_VISIBILITY_ABSENT ? omitKey(post, "visibility") : { ...post, visibility: original };
}

/**
 * 隠した後の世界の種。投稿は private（ほかは隠す前と同じ）・控えは隠す前の指紋と元の公開範囲・写真は運営だけの場所（鍵は別名）。
 * 同じ持ち主の公開の投稿 1 件と、users・publicProfiles の記録（最初の postsCount は 40・41）。通報は結果なしの 1 件。
 * @param {{ original?: string, states?: string[], record?: Object, held?: string[], originals?: string[] }} [options]
 *   states: 控えの写真ごとの state（HIDE_PLANNED の順）。held: 運営だけの場所に置く写真（元の場所の名前で）。
 *   originals: 元の場所に置く写真（アプリが置いた形＝鍵は前の名前）
 * @returns {{ before: Object, docs: Object, photos: Object[], reports: Object[] }}
 */
function restoreCommandSeed({
  original = "public",
  states = ["moved", "moved", "moved"],
  record = {},
  held = [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL],
  originals = [],
} = {}) {
  const before = restoreBeforePost(original);
  const docs = {
    [HIDE_POST_PATH]: { ...before, visibility: "private" },
    [HIDE_RECORD_PATH]: {
      postId: POST,
      ownerId: UID,
      originalVisibility: original,
      hiddenAt: new HandmadeTimestamp(MIDNIGHT_JST_SECONDS, 0),
      fieldHashes: coreRecordFingerprints(before),
      photos: hideRecordPhotos(states),
      skippedCount: 0,
      ...record,
    },
    [`posts/${hideOtherPostId()}`]: { userId: UID, visibility: "public" },
    [`users/${UID}`]: { postsCount: 40, bio: "種の自己紹介" },
    [`publicProfiles/${UID}`]: { postsCount: 41, displayName: "種の表示名" },
  };
  const photos = [...held.map((path) => heldPhoto(hideHeldPath(path))), ...originals.map((path) => appPhoto(path))];
  return { before, docs, photos, reports: [showReport()] };
}

/** トランザクションの書く口の呼び出しだけ（op・置き場所・中身。コマンドの偽の世界では hideCalls に残る） */
function restoreWritesOf(world) {
  return world.hideCalls.filter((call) => call.op !== "get");
}

/** 判定が読む口の順（投稿 → 控え → 通報） */
function restoreGateOps() {
  return [`get ${HIDE_POST_PATH}`, `get ${HIDE_RECORD_PATH}`, `reports postId == ${POST}`];
}

/** 写真 1 枚を「元なし・先あり」から戻すときの口の順（読む → 写す → 読み戻す） */
function restorePhotoOps(path) {
  const held = hideHeldPath(path);
  return [`stat ${path}`, `stat ${held}`, `copy ${held}→${path}`, `stat ${path}`];
}

/** 運営だけの場所の一覧の口 */
function restoreListOp() {
  return `list moderation/${UID}/${POST}/`;
}

/** 後始末の口の順（先を 1 枚ずつ読んで消す → 一覧 → 数え直す → 控えを消すトランザクション → 一覧と控えを読み直す） */
function restoreCleanupOps(paths = [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL]) {
  return [
    ...paths.flatMap((path) => [`stat ${hideHeldPath(path)}`, `remove ${hideHeldPath(path)}`]),
    restoreListOp(),
    ...hideRecountOps(),
    "tx",
    restoreListOp(),
    `get ${HIDE_RECORD_PATH}`,
  ];
}

/** 「まだのこと:」の後の箇条（「  - 」で始まる行）だけ */
function restorePendingOf(lines) {
  const start = lines.findIndex((line) => line.startsWith("まだのこと"));
  const rest = lines.slice(start + 1);
  const end = rest.findIndex((line) => !line.startsWith("  - "));
  return end === -1 ? rest : rest.slice(0, end);
}

/** 次に流す 1 行の、決まった行 */
function restoreAgainLine() {
  return `  続きから（同じ 1 行をもう一度）: ${showCommand(`restore ${POST}`)}`;
}
function restoreUnstopLine() {
  return `  アカウントを戻すとき（restore はアカウントを変えない）: ${showCommand(`unstop --uid ${UID}`)}`;
}
function restoreConsoleLine() {
  return "  上の「まだ」はコンソールで見る（同じ 1 行を流し直しても進まない）";
}

/** 済んだ後の世界の中身を確かめる（投稿は隠す前と全部同じ・控えは無い・写真は元の場所で鍵は前の名前と値・運営だけの場所は空） */
function assertRestoredWorld(world, before, label = "") {
  assert.deepEqual(world.store.get(HIDE_POST_PATH), before, label);
  assert.equal(world.store.has(HIDE_RECORD_PATH), false, label);
  for (const path of [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL]) {
    assert.deepEqual(world.photoWorld.store.get(path).custom, RESTORED_CUSTOM, `${label} ${path}`);
  }
  assert.deepEqual(
    [...world.photoWorld.store.keys()].filter((path) => path.startsWith("moderation/")),
    [],
    label
  );
}

test("U17 restore（偽物の陽性対照）: 通報は時刻つき・一覧は末尾が / のときだけ・トランザクションで消せて欄も消せる。Auth・nowMs・外の書く口は misuse に残して投げる", async () => {
  const seed = restoreCommandSeed();
  const world = fakeRestoreWorld({ ...seed, reports: [showReviewedReport("hold", jstMidnightPlus(90))] });
  const { db, auth, photos, nowMs, deleteField } = world.deps;
  const reports = await db.collection("reports").where("postId", "==", POST).get();
  assert.deepEqual(reports.docs[0].updateTime, jstMidnightPlus(90));
  assert.deepEqual(await (async () => {
    const names = [];
    for await (const name of photos.list(`moderation/${UID}/${POST}/`)) names.push(name);
    return names;
  })(), [HIDE_MAIN, HIDE_ORIGINAL, HIDE_THUMB].map(hideHeldPath).sort());
  await db.runTransaction(async (tx) => {
    await tx.get(db.collection("posts").doc(POST));
    tx.update(db.collection("posts").doc(POST), { visibility: deleteField() });
    tx.delete(db.collection("moderationRecords").doc(POST));
  });
  assert.equal(Object.hasOwn(world.store.get(HIDE_POST_PATH), "visibility"), false);
  assert.equal(world.store.has(HIDE_RECORD_PATH), false);
  assert.deepEqual(world.misuse, []);
  // 偽の Auth は呼んだ場で投げる（async で包んで、拒まれたことを見る）
  await assert.rejects(async () => auth.getUser(UID));
  await assert.rejects(async () => auth.updateUser(UID, { disabled: false }));
  nowMs();
  assert.throws(() => db.collection("posts").doc(POST).update({ visibility: "public" }));
  await assert.rejects(async () => {
    for await (const _name of photos.list(`moderation/${UID}/${POST}`)) break;
  });
  assert.deepEqual(world.misuse, [
    "getUser",
    "updateUser",
    "nowMs",
    "update（トランザクションの外）",
    "末尾が / でない一覧",
  ]);
});

test("U17 restore: コマンドの表の restore は cmdRestore", () => {
  assert.equal(admin.COMMANDS.restore, admin.cmdRestore);
});

test("U17 restore（通す・元は public・写真 3 枚・要件 3.4, 3.5, 4.7, 11.4）: 写真を戻す → 公開範囲と restoredAt → 先を消す → 一覧 → 数え直す → 控えを消す → 読み直す の順で 0", async () => {
  const seed = restoreCommandSeed();
  const world = fakeRestoreWorld(seed);
  const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(exitCode, 0, lines.join("\n"));
  assert.deepEqual(world.log, [
    ...restoreGateOps(),
    ...[HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL].flatMap(restorePhotoOps),
    "tx",
    ...restoreCleanupOps(),
  ]);
  // トランザクションの書く口: 投稿は visibility だけ・控えは restoredAt だけ → 最後に控えを消す
  assert.deepEqual(restoreWritesOf(world), [
    { op: "update", path: HIDE_POST_PATH, data: { visibility: "public" } },
    { op: "update", path: HIDE_RECORD_PATH, data: { restoredAt: HIDE_SERVER_TIME } },
    { op: "delete", path: HIDE_RECORD_PATH, data: undefined },
  ]);
  assert.equal(world.serverCalls(), 1);
  assertRestoredWorld(world, seed.before);
  // 投稿数: 全部 2・公開だけ 2（戻した投稿を公開に数える＝数え直しが戻した後に流れた）
  assert.deepEqual(world.store.get(`users/${UID}`), { postsCount: 2, bio: "種の自己紹介" });
  assert.deepEqual(world.store.get(`publicProfiles/${UID}`), { postsCount: 2, displayName: "種の表示名" });
  for (const line of [
    "まだのこと: 無い",
    "  - 写真: 控えの 3 枚のうち、元の場所にそろった 3 枚・もともと無かった 0 枚",
    "  - 公開範囲: public に戻した",
    "  - 運営だけの場所: 控えの 3 枚のうち、消した 3 枚・もう無かった 0 枚",
    "  - 控え: 消した",
    "読み直した結果（運営だけの場所と控えを、もう一度読んだ）: 運営だけの場所に残っている 0 件・控え: 無い",
    restoreUnstopLine(),
    `  今の状態を見る: ${showCommand(`show ${POST}`)}`,
  ]) {
    assert.ok(lines.includes(line), `${line}\n---\n${lines.join("\n")}`);
  }
  assert.equal(lines.includes(restoreAgainLine()), false);
  assert.deepEqual(world.misuse, []);
});

test("U17 restore（元の公開範囲ごと・作業 5.2 の決定）: followers はその値・private は投稿に書かない・absent は欄を消して、どれも隠す前と全部同じで 0", async () => {
  /** [元の公開範囲, 投稿への書き込み（無ければ null）, 出す行, 公開だけの投稿数] */
  const cases = [
    ["followers", { visibility: "followers" }, "  - 公開範囲: followers に戻した", 1],
    ["private", null, "  - 公開範囲: 隠す前も private だったので、投稿には書いていない", 1],
    [admin.ORIGINAL_VISIBILITY_ABSENT, { visibility: FAKE_DELETE_FIELD }, "  - 公開範囲: 欄を消した（隠す前は欄が無かった。アプリは public と読む）", 1],
  ];
  for (const [original, postWrite, line, publicCount] of cases) {
    const seed = restoreCommandSeed({ original });
    const world = fakeRestoreWorld(seed);
    const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
    assert.equal(exitCode, 0, `${original}\n${lines.join("\n")}`);
    assert.deepEqual(
      restoreWritesOf(world),
      [
        ...(postWrite === null ? [] : [{ op: "update", path: HIDE_POST_PATH, data: postWrite }]),
        { op: "update", path: HIDE_RECORD_PATH, data: { restoredAt: HIDE_SERVER_TIME } },
        { op: "delete", path: HIDE_RECORD_PATH, data: undefined },
      ],
      original
    );
    assertRestoredWorld(world, seed.before, original);
    assert.equal(Object.hasOwn(world.store.get(HIDE_POST_PATH), "visibility"), original !== admin.ORIGINAL_VISIBILITY_ABSENT, original);
    assert.equal(world.store.get(`publicProfiles/${UID}`).postsCount, publicCount, original);
    assert.ok(lines.includes(line), `${original}\n${lines.join("\n")}`);
    assert.deepEqual(world.misuse, [], original);
  }
});

test("U17 restore（写真がそろわない・要件 3.4）: 1 枚が戻せなければ、公開範囲のトランザクションを始めず、先も消さずに 1。同じ 1 行で続きから動いて 0", async () => {
  let failing = true;
  const seed = restoreCommandSeed();
  const world = fakeRestoreWorld({
    ...seed,
    photoHooks: { copy: (src) => (failing && src.path === hideHeldPath(HIDE_THUMB) ? "changed" : undefined) },
  });
  const first = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(first.exitCode, 1);
  assert.equal(world.log.includes("tx"), false);
  assert.deepEqual(restoreWritesOf(world), []);
  assert.equal(world.log.some((entry) => entry.startsWith("remove ")), false);
  // 投稿も控えも、隠したまま
  assert.deepEqual(world.store.get(HIDE_POST_PATH), seed.docs[HIDE_POST_PATH]);
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH), seed.docs[HIDE_RECORD_PATH]);
  // 戻せた写真は元の場所にも先にもある（先は消していない）。戻せなかった写真は先だけ
  for (const path of [HIDE_MAIN, HIDE_ORIGINAL]) {
    assert.equal(world.photoWorld.store.has(path), true, path);
    assert.equal(world.photoWorld.store.has(hideHeldPath(path)), true, path);
  }
  assert.equal(world.photoWorld.store.has(HIDE_THUMB), false);
  assert.equal(world.photoWorld.store.has(hideHeldPath(HIDE_THUMB)), true);
  const pending = restorePendingOf(first.lines);
  assert.ok(pending.includes(`  - ${HIDE_THUMB}: ${"まだ戻せていない（読んだ後に写真が置き直されたか、答えが知らない語だった）"}`), pending.join("\n"));
  assert.ok(pending.includes("  - 公開範囲: 写真がそろっていないので、変えていない（private のまま）"), pending.join("\n"));
  assert.ok(first.lines.includes(restoreAgainLine()));
  // 同じ 1 行をもう一度: 戻してある 2 枚は写さずに確かめるだけ。残りの 1 枚を写して、公開範囲と後始末まで
  failing = false;
  const from = world.log.length;
  const second = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(second.exitCode, 0, second.lines.join("\n"));
  assert.deepEqual(
    world.log.slice(from).filter((entry) => entry.startsWith("copy ")),
    [`copy ${hideHeldPath(HIDE_THUMB)}→${HIDE_THUMB}`]
  );
  assertRestoredWorld(world, seed.before);
  assert.deepEqual(world.misuse, []);
});

test("U17 restore（写す口が投げた・要件 3.4）: 1 枚目の写しが失敗しても、残りの写真を試して種類だけを出し、公開範囲は変えずに 1", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  const seed = restoreCommandSeed();
  const world = fakeRestoreWorld({
    ...seed,
    photoHooks: {
      copy: (src) => {
        if (src.path === hideHeldPath(HIDE_MAIN)) throw failure;
        return undefined;
      },
    },
  });
  const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(exitCode, 1);
  assert.ok(restorePendingOf(lines).includes(`  - ${HIDE_MAIN}: 戻す途中で失敗した（14）`), lines.join("\n"));
  assert.ok(lines.includes(restoreAgainLine()));
  // 2 枚目・3 枚目は戻した（元の場所にある）・1 枚目は先だけ
  for (const path of [HIDE_THUMB, HIDE_ORIGINAL]) assert.equal(world.photoWorld.store.has(path), true, path);
  assert.equal(world.photoWorld.store.has(HIDE_MAIN), false);
  assert.equal(world.log.includes("tx"), false);
  assert.equal(world.store.get(HIDE_POST_PATH).visibility, "private");
  assert.deepEqual(world.misuse, []);
});

test("U17 restore（両方に無い写真・2026-12-25 利用者の決定）: 控えが planned なら hide → restore の 2 行・moved ならコンソールの手で 1（公開範囲は変えない）。対照: 控えが missing なら飛ばして 0", async () => {
  const held = [HIDE_MAIN, HIDE_ORIGINAL];
  // 控えが planned（隠す途中で止まっていた）
  const planned = fakeRestoreWorld(restoreCommandSeed({ states: ["moved", "planned", "moved"], held }));
  const first = await admin.cmdRestore(planned.deps, { postId: POST, accept: null });
  assert.equal(first.exitCode, 1);
  assert.ok(
    restorePendingOf(first.lines).includes(
      `  - ${HIDE_THUMB}: 元の場所にも運営だけの場所にも無い（隠す途中で止まっていた見込み。下の hide → restore の 2 行で進む）`
    ),
    first.lines.join("\n")
  );
  assert.ok(first.lines.includes(`  まず隠し直して、もともと無かった写真を控えに書く: ${showCommand(`hide ${POST}`)}`));
  assert.ok(first.lines.includes(`  その後に戻す: ${showCommand(`restore ${POST}`)}`));
  assert.equal(planned.log.includes("tx"), false);
  assert.equal(planned.store.get(HIDE_POST_PATH).visibility, "private");
  // 控えが moved（移したのに無い＝hide でも進まない）
  const moved = fakeRestoreWorld(restoreCommandSeed({ held }));
  const second = await admin.cmdRestore(moved.deps, { postId: POST, accept: null });
  assert.equal(second.exitCode, 1);
  assert.ok(
    restorePendingOf(second.lines).includes(
      `  - ${HIDE_THUMB}: 控えでは移したのに、元の場所にも運営だけの場所にも無い（戻していない。手順書の 4 章（戻す）で、コンソールで確かめて控えを直す手を見る）`
    ),
    second.lines.join("\n")
  );
  assert.ok(second.lines.includes(restoreConsoleLine()));
  assert.equal(second.lines.some((line) => line.includes(` hide ${POST}`) || line === restoreAgainLine()), false);
  assert.equal(moved.log.includes("tx"), false);
  assert.equal(moved.store.get(HIDE_POST_PATH).visibility, "private");
  // 対照: 控えが missing（コンソールで直した後・隠すときに元も先も無かった）は飛ばして戻す
  const seed = restoreCommandSeed({ states: ["moved", "missing", "moved"], held });
  const skipped = fakeRestoreWorld(seed);
  const third = await admin.cmdRestore(skipped.deps, { postId: POST, accept: null });
  assert.equal(third.exitCode, 0, third.lines.join("\n"));
  assert.ok(third.lines.includes("  - 写真: 控えの 3 枚のうち、元の場所にそろった 2 枚・もともと無かった 1 枚"));
  assert.ok(third.lines.includes("  - 運営だけの場所: 控えの 3 枚のうち、消した 2 枚・もう無かった 1 枚"));
  assert.deepEqual(skipped.store.get(HIDE_POST_PATH), seed.before);
  assert.equal(skipped.store.has(HIDE_RECORD_PATH), false);
  assert.deepEqual([...planned.misuse, ...moved.misuse, ...skipped.misuse], []);
});

test("U17 restore（案内した 2 行で進む）: 控えが planned で両方に無い写真は、出した hide → restore の 2 行で、控えに missing を書いてから戻して 0", async () => {
  const seed = restoreCommandSeed({ states: ["moved", "planned", "moved"], held: [HIDE_MAIN, HIDE_ORIGINAL] });
  const world = fakeRestoreWorld(seed);
  const first = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(first.exitCode, 1);
  assert.ok(first.lines.includes(`  まず隠し直して、もともと無かった写真を控えに書く: ${showCommand(`hide ${POST}`)}`));
  // 1 行目: hide（戻してあった 2 枚をまた移し、両方に無い写真を missing と書く）
  const hidden = await admin.cmdHide(world.deps, { postId: POST });
  assert.equal(hidden.exitCode, 0, hidden.lines.join("\n"));
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH).photos, hideRecordPhotos(["moved", "missing", "moved"]));
  // 2 行目: restore（missing の写真を飛ばして戻す）
  const second = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(second.exitCode, 0, second.lines.join("\n"));
  assert.deepEqual(world.store.get(HIDE_POST_PATH), seed.before);
  assert.equal(world.store.has(HIDE_RECORD_PATH), false);
  for (const path of [HIDE_MAIN, HIDE_ORIGINAL]) {
    assert.deepEqual(world.photoWorld.store.get(path).custom, RESTORED_CUSTOM, path);
  }
  assert.deepEqual(
    [...world.photoWorld.store.keys()].filter((path) => path.startsWith("moderation/") || path === HIDE_THUMB),
    []
  );
  assert.deepEqual(world.misuse, []);
});

test("U17 restore（中身が違う写真）: 元の場所と運営だけの場所の両方にあって中身が違えば、その写真に触れずにコンソールで 1（公開範囲は変えない）", async () => {
  const seed = restoreCommandSeed({ originals: [] });
  seed.photos.push(appPhoto(HIDE_THUMB, { size: 99 }));
  const world = fakeRestoreWorld(seed);
  const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(exitCode, 1);
  assert.ok(
    restorePendingOf(lines).includes(`  - ${HIDE_THUMB}: 元の場所と運営だけの場所の両方にあって、中身が違う（触っていない。コンソールで見る）`),
    lines.join("\n")
  );
  assert.ok(lines.includes(restoreConsoleLine()));
  assert.equal(world.log.some((entry) => entry.endsWith(`→${HIDE_THUMB}`) || entry.startsWith("remove ")), false);
  assert.equal(world.log.includes("tx"), false);
  assert.equal(world.photoWorld.store.get(HIDE_THUMB).size, 99);
  assert.equal(world.store.get(HIDE_POST_PATH).visibility, "private");
  assert.deepEqual(world.misuse, []);
});

test("U17 restore（書く直前に比べ直す・要件 3.6）: 判定の後に投稿が書き換えられたら、トランザクションの中の値で比べて書かずに 1。控えが消されていても書かない", async () => {
  /** [説明, 判定の後に世界を変える手, 出す行の後半] */
  const cases = [
    [
      "キャプション",
      (world) => world.store.set(HIDE_POST_PATH, { ...world.store.get(HIDE_POST_PATH), caption: "判定の後に書き換えた" }),
      "違う項目: caption",
    ],
    ["控え", (world) => world.store.delete(HIDE_RECORD_PATH), "控えか投稿が変わっていた"],
    [
      "控えの元の公開範囲",
      (world) => world.store.set(HIDE_RECORD_PATH, { ...world.store.get(HIDE_RECORD_PATH), originalVisibility: "secret" }),
      "控えか投稿が変わっていた",
    ],
  ];
  for (const [label, change, tail] of cases) {
    let world;
    let changed = false;
    const seed = restoreCommandSeed();
    world = fakeRestoreWorld({
      ...seed,
      // 1 枚目を写すとき（判定の後・公開範囲のトランザクションの前）に、世界を変える
      photoHooks: {
        copy: () => {
          if (!changed) {
            changed = true;
            change(world);
          }
          return undefined;
        },
      },
    });
    const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
    assert.equal(exitCode, 1, label);
    assert.deepEqual(restoreWritesOf(world), [], label);
    assert.equal(world.log.filter((entry) => entry === "tx").length, 1, label);
    assert.ok(
      restorePendingOf(lines).includes(
        `  - 公開範囲: 書く直前に比べ直したら、判定のときと違ったので、変えていない（写真は元の場所にそろっている）。${tail}`
      ),
      `${label}\n${lines.join("\n")}`
    );
    assert.ok(lines.includes(restoreAgainLine()), label);
    // 後始末へ進んでいない（先は残っている）
    assert.equal(world.log.some((entry) => entry.startsWith("remove ") || entry.startsWith("list ")), false, label);
    assert.equal(world.store.get(HIDE_POST_PATH).visibility, "private", label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore（公開範囲のトランザクションの失敗）: 投げずに「まだ」で 1（写真は元の場所にそろったまま・先は消さない）。同じ 1 行で続きから 0", async () => {
  let failing = true;
  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  const seed = restoreCommandSeed();
  const world = fakeRestoreWorld({ ...seed, hooks: { txError: () => (failing ? failure : undefined) } });
  const first = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(first.exitCode, 1);
  assert.ok(
    restorePendingOf(first.lines).includes("  - 公開範囲: 戻せなかった（14。写真は元の場所にそろっている）"),
    first.lines.join("\n")
  );
  assert.ok(first.lines.includes(restoreAgainLine()));
  assert.deepEqual(restoreWritesOf(world), []);
  assert.equal(world.log.some((entry) => entry.startsWith("remove ")), false);
  assert.deepEqual(world.store.get(HIDE_POST_PATH), seed.docs[HIDE_POST_PATH]);
  for (const path of [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL]) {
    assert.equal(world.photoWorld.store.has(path), true, path);
    assert.equal(world.photoWorld.store.has(hideHeldPath(path)), true, path);
  }
  failing = false;
  const second = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(second.exitCode, 0, second.lines.join("\n"));
  assertRestoredWorld(world, seed.before);
  assert.deepEqual(world.misuse, []);
});

test("U17 restore（戻した後の後始末だけ）: restoredAt があれば、写真は写さず公開範囲にも書かずに、先を消して控えを消し 0。投稿者が戻した後に投稿を変えた・消したときも同じ", async () => {
  const restoredAt = jstMidnightPlus(100);
  const all = [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL];
  const changedPost = (seed) => {
    seed.docs[HIDE_POST_PATH] = { ...seed.before, caption: "戻した後に書き換えた" };
  };
  const deletedPost = (seed) => {
    delete seed.docs[HIDE_POST_PATH];
  };
  for (const [label, edit] of [
    ["戻した後に書き換えた", changedPost],
    ["戻した後に消した", deletedPost],
  ]) {
    const seed = restoreCommandSeed({ record: { restoredAt }, originals: all });
    edit(seed);
    const postBefore = seed.docs[HIDE_POST_PATH];
    const world = fakeRestoreWorld(seed);
    const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
    assert.equal(exitCode, 0, `${label}\n${lines.join("\n")}`);
    assert.deepEqual(world.log, [...restoreGateOps(), ...restoreCleanupOps()], label);
    assert.deepEqual(restoreWritesOf(world), [{ op: "delete", path: HIDE_RECORD_PATH, data: undefined }], label);
    assert.equal(world.store.get(HIDE_POST_PATH), postBefore, label);
    assert.equal(world.store.has(HIDE_RECORD_PATH), false, label);
    for (const path of all) {
      assert.deepEqual(world.photoWorld.store.get(path), appPhoto(path), `${label} ${path}`);
      assert.equal(world.photoWorld.store.has(hideHeldPath(path)), false, `${label} ${path}`);
    }
    assert.ok(lines.includes("  - 公開範囲: もう戻してあった（戻した後の後始末の続き）"), label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore（後始末の途中の失敗・要件 2.8, 4.7）: 先を消せない・一覧が読めない・数え直せないときは、控えを残して 1。同じ 1 行で続きから 0", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  const thumbHeld = hideHeldPath(HIDE_THUMB);
  /** [説明, 世界の口を差し替える物（failing の間だけ効く）, 「まだ」に出る行] */
  const cases = [
    [
      "先を消せない",
      (state) => ({ photoHooks: { remove: (path) => (state.failing && path === thumbHeld ? "changed" : undefined) } }),
      `  - ${thumbHeld}: まだ消せていない（読んだ後に置き直されたか、答えが知らない語だった）`,
    ],
    [
      "先を消す途中で失敗",
      (state) => ({
        photoHooks: {
          remove: (path) => {
            if (state.failing && path === thumbHeld) throw failure;
            return undefined;
          },
        },
      }),
      `  - ${thumbHeld}: 消す途中で失敗した（14）`,
    ],
    [
      "一覧が読めない",
      // 後始末の 1 回目の一覧だけ（読み直しの一覧は読める）
      (state) => ({ restoreHooks: { listError: (n) => (state.failing && n === 1 ? failure : undefined) } }),
      "  - 運営だけの場所の一覧: 読めなかった（14）",
    ],
    [
      "数え直せない",
      (state) => ({ hooks: { countError: () => (state.failing ? failure : undefined) } }),
      "  - 投稿数: 数え直せなかった（14）",
    ],
  ];
  for (const [label, makeHooks, line] of cases) {
    const state = { failing: true };
    const seed = restoreCommandSeed({ record: { restoredAt: jstMidnightPlus(100) }, originals: [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL] });
    seed.docs[HIDE_POST_PATH] = seed.before;
    const world = fakeRestoreWorld({ ...seed, ...makeHooks(state) });
    const first = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
    assert.equal(first.exitCode, 1, label);
    assert.ok(restorePendingOf(first.lines).includes(line), `${label}\n${first.lines.join("\n")}`);
    assert.ok(first.lines.includes(restoreAgainLine()), label);
    // 控えは残す（消すトランザクションを始めていない）
    assert.deepEqual(restoreWritesOf(world), [], label);
    assert.equal(world.store.get(HIDE_RECORD_PATH).restoredAt, seed.docs[HIDE_RECORD_PATH].restoredAt, label);
    assert.ok(
      first.lines.some((text) => text.startsWith("読み直した結果") && text.endsWith("控え: ある（「まだ」が済むまで消さない）")),
      `${label}\n${first.lines.join("\n")}`
    );
    state.failing = false;
    const second = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
    assert.equal(second.exitCode, 0, `${label}\n${second.lines.join("\n")}`);
    assertRestoredWorld(world, seed.before, label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore（控えに無い物・2026-12-25 利用者の決定）: 運営だけの場所に控えに無い物が残れば、消さずに控えを残してコンソールで 1。対照: 無ければ控えを消して 0（上の通す試験）", async () => {
  const stray = `moderation/${UID}/${POST}/posts/public/stray.jpg`;
  const seed = restoreCommandSeed({ record: { restoredAt: jstMidnightPlus(100) }, originals: [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL] });
  seed.docs[HIDE_POST_PATH] = seed.before;
  seed.photos.push(heldPhoto(stray));
  const world = fakeRestoreWorld(seed);
  const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(exitCode, 1);
  assert.ok(
    restorePendingOf(lines).includes("  - 運営だけの場所に、控えに無い物が 1 件残っている（道具では消さない。控えは残した。コンソールで見る）"),
    lines.join("\n")
  );
  assert.ok(lines.includes(restoreConsoleLine()));
  assert.equal(lines.includes(restoreAgainLine()), false);
  // 控えの写真の先は消した・控えに無い物は残っている・控えも残っている
  assert.deepEqual(
    [...world.photoWorld.store.keys()].filter((path) => path.startsWith("moderation/")),
    [stray]
  );
  assert.equal(world.store.has(HIDE_RECORD_PATH), true);
  assert.deepEqual(restoreWritesOf(world), []);
  // 置き場所の名前は出さない（件数だけ）
  assert.equal(lines.some((line) => line.includes("stray")), false);
  assert.deepEqual(world.misuse, []);
});

test("U17 restore（控えを消す直前に読み直す）: 後始末の間に控えが書き直された（restoredAt が無くなった）ら、控えを消さずに 1", async () => {
  let world;
  let rewritten = false;
  const seed = restoreCommandSeed({ record: { restoredAt: jstMidnightPlus(100) }, originals: [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL] });
  seed.docs[HIDE_POST_PATH] = seed.before;
  world = fakeRestoreWorld({
    ...seed,
    // 数え直しのとき（控えを消す前）に、hide が書き直したのに見立てて restoredAt を外す
    hooks: {
      countError: () => {
        if (!rewritten) {
          rewritten = true;
          world.store.set(HIDE_RECORD_PATH, omitKey(world.store.get(HIDE_RECORD_PATH), "restoredAt"));
        }
        return undefined;
      },
    },
  });
  const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(exitCode, 1);
  assert.ok(
    restorePendingOf(lines).includes(
      `  - 控え: 消さなかった（後始末の間に控えが変わっていた。${showCommand(`show ${POST}`)} で確かめる）`
    ),
    lines.join("\n")
  );
  assert.equal(world.store.has(HIDE_RECORD_PATH), true);
  assert.deepEqual(restoreWritesOf(world), []);
  assert.deepEqual(world.misuse, []);
});

test("U17 restore（F1・控えを消す直前に読み直す）: 判定の後・控えを消すトランザクションの前に restoredAt が読めない値に書き換えられたら、控えを消さずに 1", async () => {
  for (const [label, restoredAt] of BAD_RESTORED_AT_CASES) {
    let world;
    let broken = false;
    // 判定は読める restoredAt で通し（cleanup）、数え直しのとき（控えを消す前）に読めない値へ書き換える
    const seed = restoreCommandSeed({ record: { restoredAt: jstMidnightPlus(100) }, originals: [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL] });
    seed.docs[HIDE_POST_PATH] = seed.before;
    world = fakeRestoreWorld({
      ...seed,
      hooks: {
        countError: () => {
          if (!broken) {
            broken = true;
            world.store.set(HIDE_RECORD_PATH, { ...world.store.get(HIDE_RECORD_PATH), restoredAt });
          }
          return undefined;
        },
      },
    });
    const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
    assert.ok(broken, `${label}: 書き換える所まで進まなかった（空振り）`);
    assert.equal(exitCode, 1, `${label}\n${lines.join("\n")}`);
    assert.ok(
      restorePendingOf(lines).includes(
        `  - 控え: 消さなかった（後始末の間に控えが変わっていた。${showCommand(`show ${POST}`)} で確かめる）`
      ),
      `${label}\n${lines.join("\n")}`
    );
    assert.equal(world.store.has(HIDE_RECORD_PATH), true, label);
    assert.equal(world.store.get(HIDE_RECORD_PATH).restoredAt, restoredAt, label);
    assert.deepEqual(restoreWritesOf(world), [], label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore（断る側・コマンドの段・要件 3.6, 3.7, 7.5, 11.8）: 保全中（通報・控えだけ）・中身が違う・元の公開範囲の形は、判定だけ読んで（中身が違うときは合言葉のために写真を読むだけで）書く口・写す口・消す口に触れずに 1。対照は通す試験", async () => {
  // 4 つ目は、判定の後に読む口（作業 6.3: 中身が違うときは、合言葉のために運営だけの場所の写真を読む。
  // design.md の「期待を変える試験」の表・2026-12-25 利用者が承認）
  const acceptReads = [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL].map((path) => `stat ${hideHeldPath(path)}`);
  const cases = [
    ["保全中（通報）", (seed) => ({ ...seed, reports: [showReviewedReport("hold", jstMidnightPlus(90))] }), "  保全中は、戻す・消すを流さない（手順書の 3 章）", []],
    [
      "保全中（控えだけ）",
      (seed) => {
        Object.assign(seed.docs[HIDE_RECORD_PATH], { reviewResult: "hold", reviewedAt: jstMidnightPlus(90) });
        return { ...seed, reports: [] };
      },
      "  保全中は、戻す・消すを流さない（手順書の 3 章）",
      [],
    ],
    [
      "中身が違う",
      (seed) => {
        seed.docs[HIDE_POST_PATH] = { ...seed.docs[HIDE_POST_PATH], caption: "隠した後に書き換えた" };
        return seed;
      },
      "  違う項目: caption",
      acceptReads,
    ],
    [
      "元の公開範囲の形",
      (seed) => {
        seed.docs[HIDE_RECORD_PATH].originalVisibility = "secret";
        return seed;
      },
      "⚠️ 控えの元の公開範囲（originalVisibility）の形が合わない",
      [],
    ],
  ];
  for (const [label, edit, line, afterGate] of cases) {
    const world = fakeRestoreWorld(edit(restoreCommandSeed()));
    const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
    assert.equal(exitCode, 1, label);
    assert.ok(lines.includes(line), `${label}\n${lines.join("\n")}`);
    // 判定の読む口と、中身が違うときの写真を読む口だけ（写す・消す・トランザクション・一覧・数え直しに 1 回も触れない）
    assert.deepEqual(world.log, [...restoreGateOps(), ...afterGate], label);
    assert.deepEqual(restoreWritesOf(world), [], label);
    assert.deepEqual(world.misuse, [], label);
  }
  // 控えが無ければ「戻すものは無い」で 0（通報は読まない）
  const seed = restoreCommandSeed();
  delete seed.docs[HIDE_RECORD_PATH];
  const none = fakeRestoreWorld(seed);
  const result = await admin.cmdRestore(none.deps, { postId: POST, accept: null });
  assert.equal(result.exitCode, 0);
  assert.ok(result.lines.some((line) => line.startsWith("控えが無いので、戻すものは無い")));
  assert.deepEqual(none.log, [`get ${HIDE_POST_PATH}`, `get ${HIDE_RECORD_PATH}`]);
  assert.deepEqual(none.misuse, []);
});

test("U17 restore の判定（作業 6.2・元の公開範囲の形・2026-12-25 利用者の決定）: 控えの originalVisibility が 4 つの語でなければ malformed。対照: 4 つの語は進み、控えの写真の一覧を添える", async () => {
  for (const [label, value] of [
    ["知らない語", "secret"],
    ["null", null],
    ["欄が無い", undefined],
    ["数", 1],
  ]) {
    const record = value === undefined ? omitKey(restoreRecord(), "originalVisibility") : restoreRecord({ originalVisibility: value });
    const world = restoreWorld({ record });
    const gate = await admin.checkRestorable(world.deps, POST);
    assert.equal(gate.outcome, "malformed", label);
    assert.ok(gate.problems.includes("控えの元の公開範囲（originalVisibility）の形が合わない"), label);
    assert.deepEqual(world.misuse, [], label);
  }
  for (const value of ["public", "followers", "private", admin.ORIGINAL_VISIBILITY_ABSENT]) {
    const world = restoreWorld({ record: restoreRecord({ originalVisibility: value }) });
    assertGate(
      await admin.checkRestorable(world.deps, POST),
      { ...restoreProceed(), photos: restoreRecord().photos.map(({ path, state }) => ({ path, state })) },
      value
    );
  }
  // 戻した後も、控えの写真の一覧を添える
  const cleanup = restoreWorld({ record: restoreRecord({ restoredAt: jstMidnightPlus(100) }) });
  assertGate(await admin.checkRestorable(cleanup.deps, POST), {
    outcome: "cleanup",
    photos: restoreRecord().photos.map(({ path, state }) => ({ path, state })),
  });
});

test("U17 restore（--accept・2026-12-25 利用者の決定）: 合わない合言葉では、書く口・写す口・消す口を 1 回も呼ばずに 1（main を通しても同じ）", async (t) => {
  const seed = restoreCommandSeed();
  const direct = fakeRestoreWorld(seed);
  const result = await admin.cmdRestore(direct.deps, { postId: POST, accept: WORD });
  assert.equal(result.exitCode, 1);
  const viaMain = fakeRestoreWorld(restoreCommandSeed());
  const { exitCode } = await runMain(t, ["restore", POST, "--accept", WORD], { env: {}, loadDeps: () => viaMain.deps });
  assert.equal(exitCode, 1);
  for (const world of [direct, viaMain]) {
    assert.deepEqual(restoreWritesOf(world), []);
    assert.deepEqual(takedownWritesOf(world.log), []);
    assert.deepEqual(world.store.get(HIDE_POST_PATH), seed.docs[HIDE_POST_PATH]);
    assert.deepEqual(world.store.get(HIDE_RECORD_PATH), seed.docs[HIDE_RECORD_PATH]);
    assert.deepEqual(world.misuse, []);
  }
});

// MARK: - U17 restore --accept（作業 6.3・design.md「restore」の「--accept の細部」・判断 A・要件 3.4, 3.6, 3.7, 4.7）
//
// 中身が違うときに出す合言葉は、出力の 1 行から取り出して次の回に渡す（試験の中で合言葉を作り直さない）。
// ⚠️ 出す行は狙った行の有無で見る（全文一致にしない）。世界の中身・書く口・口の順はそのまま見る。
// ⚠️ 偽物と種はどれも関数の宣言にする（上の U21_SCENES から呼ばれるため）。

/** --accept の 1 行の頭（この後に合言葉が続く） */
function acceptLineHead() {
  return `  今の中身のまま戻す: ${showCommand(`restore ${POST} --accept `)}`;
}

/**
 * 出力から、--accept の 1 行の合言葉を取り出す（無ければ null）。
 * @param {string[]} lines
 * @returns {string|null}
 */
function acceptWordOf(lines) {
  const line = lines.find((text) => text.startsWith(acceptLineHead()));
  return line === undefined ? null : line.slice(acceptLineHead().length);
}

/**
 * 隠した後に投稿だけが書き換えられた世界の種（restoreCommandSeed の上で、投稿にキャプションの書き換えと overrides を足す）。
 * @param {Object} [overrides] 投稿に重ねる項目
 * @param {Object} [options] restoreCommandSeed の options
 */
function acceptSeed(overrides = {}, options = {}) {
  const seed = restoreCommandSeed(options);
  seed.docs[HIDE_POST_PATH] = { ...seed.docs[HIDE_POST_PATH], caption: "隠した後に書き換えた", ...overrides };
  return seed;
}

/** 合言葉のために写真を読む口（運営だけの場所 → 無ければ元の場所）。既定は控えの 3 枚（どれも運営だけの場所にある） */
function acceptStatOps(paths = [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL]) {
  return paths.map((path) => `stat ${hideHeldPath(path)}`);
}

/** 隠した後に足された写真（今の形・公開範囲の段は引数）。運営だけの場所へは移していない */
function acceptAddedPath(segment = "public") {
  return `thumbnails/${UID}/${segment}/bbbb.jpg`;
}

/** 「--accept でも戻さない」の頭の行 */
const ACCEPT_REFUSED = "--accept でも戻さない（何も書いていない）";

test("U17 restore --accept（通す・対照「合えば戻る」・判断 A）: 中身が違うと合言葉と 1 行を出して書かずに 1。その合言葉で、今の中身のまま戻して 0", async () => {
  const seed = acceptSeed();
  const expected = { ...seed.docs[HIDE_POST_PATH], visibility: "public" };
  const world = fakeRestoreWorld(seed);
  const first = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(first.exitCode, 1);
  assert.ok(first.lines.includes("  違う項目: caption"), first.lines.join("\n"));
  const word = acceptWordOf(first.lines);
  assert.match(word ?? "", /^[0-9a-f]{8}$/, first.lines.join("\n"));
  assert.ok(first.lines.includes(`  合言葉: ${word}（中身か写真が変わると、合言葉も変わる）`), first.lines.join("\n"));
  // 断る回は、判定と、合言葉のために写真を読むだけ
  assert.deepEqual(world.log, [...restoreGateOps(), ...acceptStatOps()]);
  assert.deepEqual(restoreWritesOf(world), []);

  // 合言葉の回: 判定 → 合言葉 → 写真 3 枚を戻す → 公開範囲と restoredAt → 後始末
  const start = world.log.length;
  const second = await admin.cmdRestore(world.deps, { postId: POST, accept: word });
  assert.equal(second.exitCode, 0, second.lines.join("\n"));
  assert.deepEqual(world.log.slice(start), [
    ...restoreGateOps(),
    ...acceptStatOps(),
    ...[HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL].flatMap(restorePhotoOps),
    "tx",
    ...restoreCleanupOps(),
  ]);
  assert.deepEqual(restoreWritesOf(world), [
    { op: "update", path: HIDE_POST_PATH, data: { visibility: "public" } },
    { op: "update", path: HIDE_RECORD_PATH, data: { restoredAt: HIDE_SERVER_TIME } },
    { op: "delete", path: HIDE_RECORD_PATH, data: undefined },
  ]);
  // 投稿は今の中身のまま（キャプションは書き換えた後の値）・公開範囲だけが元に戻る。控えと運営だけの場所は空
  assertRestoredWorld(world, expected);
  for (const line of ["今の中身のまま戻す（--accept の合言葉が合った・判断 A）", "まだのこと: 無い", restoreUnstopLine()]) {
    assert.ok(second.lines.includes(line), `${line}\n---\n${second.lines.join("\n")}`);
  }
  assert.deepEqual(world.misuse, []);
});

test("U17 restore --accept（断る・合言葉が違う・要件 3.6, 11.8）: 書く口・写す口・消す口を 1 回も呼ばずに 1。新しい合言葉を出す（main を通しても 1）", async (t) => {
  const seed = acceptSeed();
  const world = fakeRestoreWorld(seed);
  const plain = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  const word = acceptWordOf(plain.lines);
  assert.notEqual(word, WORD);
  const start = world.log.length;
  const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: WORD });
  assert.equal(exitCode, 1);
  assert.ok(lines.some((line) => line.startsWith("渡された合言葉が、今の中身と写真に合わないので、戻さない（何も書いていない")), lines.join("\n"));
  // 今の合言葉を出し直す（同じ世界なので、--accept なしの回と同じ値）
  assert.equal(acceptWordOf(lines), word);
  assert.deepEqual(world.log.slice(start), [...restoreGateOps(), ...acceptStatOps()]);
  assert.deepEqual(restoreWritesOf(world), []);
  assert.deepEqual(takedownWritesOf(world.log), []);
  assert.deepEqual(world.store.get(HIDE_POST_PATH), seed.docs[HIDE_POST_PATH]);
  assert.deepEqual(world.store.get(HIDE_RECORD_PATH), seed.docs[HIDE_RECORD_PATH]);
  const viaMain = fakeRestoreWorld(acceptSeed());
  const result = await runMain(t, ["restore", POST, "--accept", WORD], { env: {}, loadDeps: () => viaMain.deps });
  assert.equal(result.exitCode, 1);
  assert.deepEqual(restoreWritesOf(viaMain), []);
  assert.deepEqual([...world.misuse, ...viaMain.misuse], []);
});

test("U17 restore --accept（断る・保全中・要件 3.7, 7.5, 11.8）: 合言葉が合っても、通報か控えに保全中があれば、写真も読まずに held で 1", async () => {
  const fresh = fakeRestoreWorld(acceptSeed());
  const word = acceptWordOf((await admin.cmdRestore(fresh.deps, { postId: POST, accept: null })).lines);
  assert.match(word ?? "", /^[0-9a-f]{8}$/);
  const cases = [
    ["通報", (seed) => ({ ...seed, reports: [showReviewedReport("hold", jstMidnightPlus(90))] })],
    [
      "控えだけ",
      (seed) => {
        Object.assign(seed.docs[HIDE_RECORD_PATH], { reviewResult: "hold", reviewedAt: jstMidnightPlus(90) });
        return { ...seed, reports: [] };
      },
    ],
  ];
  for (const [label, edit] of cases) {
    const world = fakeRestoreWorld(edit(acceptSeed()));
    const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: word });
    assert.equal(exitCode, 1, label);
    assert.ok(lines.includes("  保全中は、戻す・消すを流さない（手順書の 3 章）"), `${label}\n${lines.join("\n")}`);
    assert.deepEqual(world.log, restoreGateOps(), label);
    assert.deepEqual(restoreWritesOf(world), [], label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore --accept（使われなくなった写真・足された写真）: 戻すのは今の文書が使う控えの写真だけ。使われなくなった写真は先に枚数を見せ、後始末で運営だけの場所から消す。足された写真は動かさない", async () => {
  const added = acceptAddedPath("public");
  // 今の文書: 本体は控えの写真のまま・サムネイルは隠した後に足した写真・元の写真の欄は無い
  const seed = acceptSeed({ images: [{ storagePath: HIDE_MAIN, thumbnailStoragePath: added }] });
  delete seed.docs[HIDE_POST_PATH].originalImages;
  seed.photos.push(appPhoto(added));
  const expected = { ...seed.docs[HIDE_POST_PATH], visibility: "public" };
  const world = fakeRestoreWorld(seed);
  const first = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.equal(first.exitCode, 1);
  assert.ok(
    first.lines.some(
      (line) => line.includes("控えから元の場所へ戻す 1 枚") && line.includes("隠した後に足された 1 枚") && line.includes("使われなくなった 2 枚")
    ),
    first.lines.join("\n")
  );
  // 合言葉の対象: 控えの 3 枚（運営だけの場所）と、足された写真（運営だけの場所に無いので元の場所）
  assert.deepEqual(world.log, [...restoreGateOps(), ...acceptStatOps([HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL, added]), `stat ${added}`]);
  const word = acceptWordOf(first.lines);

  const start = world.log.length;
  const second = await admin.cmdRestore(world.deps, { postId: POST, accept: word });
  assert.equal(second.exitCode, 0, second.lines.join("\n"));
  // 戻すのは本体だけ・後始末は控えの 3 枚の先を消す
  assert.deepEqual(world.log.slice(start), [
    ...restoreGateOps(),
    ...acceptStatOps([HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL, added]),
    `stat ${added}`,
    ...restorePhotoOps(HIDE_MAIN),
    "tx",
    ...restoreCleanupOps(),
  ]);
  assert.deepEqual(world.store.get(HIDE_POST_PATH), expected);
  assert.equal(world.store.has(HIDE_RECORD_PATH), false);
  assert.deepEqual(world.photoWorld.store.get(HIDE_MAIN).custom, RESTORED_CUSTOM);
  // 使われなくなった 2 枚は、元の場所にも運営だけの場所にも無い
  for (const path of [HIDE_THUMB, HIDE_ORIGINAL]) assert.equal(world.photoWorld.store.has(path), false, path);
  assert.deepEqual([...world.photoWorld.store.keys()].filter((path) => path.startsWith("moderation/")), []);
  // 足された写真は、置いたときのまま
  assert.deepEqual(world.photoWorld.store.get(added), appPhoto(added));
  assert.ok(second.lines.some((line) => line.includes("使われなくなった 2 枚は戻していない")), second.lines.join("\n"));
  assert.deepEqual(world.misuse, []);
});

test("U17 restore --accept（断る・写真の置き場所の公開範囲・2026-12-25 利用者の決定）: 今の文書の写真の段が戻す公開範囲と違えば、写真も読まずに合言葉を出さずに 1。対照: 段が合う・古い形は出す", async () => {
  const privateAdded = acceptAddedPath("private");
  const withPrivate = () => ({ images: [...hidePostData().images, { storagePath: privateAdded }] });
  /** [説明, 種を作る手（毎回作り直す）] */
  const refused = [
    ["元は public・足された写真が private", () => acceptSeed(withPrivate())],
    ["元は欄なし（public と比べる）・足された写真が private", () => acceptSeed(withPrivate(), { original: admin.ORIGINAL_VISIBILITY_ABSENT })],
    [
      "hide をもう一度流して控えに入った写真も比べる",
      () => {
        const seed = acceptSeed(withPrivate());
        seed.docs[HIDE_RECORD_PATH].photos.push({ path: privateAdded, state: "moved" });
        seed.photos.push(heldPhoto(hideHeldPath(privateAdded)));
        return seed;
      },
    ],
  ];
  for (const [label, makeSeed] of refused) {
    for (const accept of [null, WORD]) {
      const world = fakeRestoreWorld(makeSeed());
      const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept });
      assert.equal(exitCode, 1, label);
      assert.ok(lines.some((line) => line.includes("の置き場所の公開範囲が、戻す公開範囲（public）と違う")), `${label}\n${lines.join("\n")}`);
      assert.equal(acceptWordOf(lines), null, label);
      assert.equal(lines.includes(ACCEPT_REFUSED), accept !== null, label);
      assert.deepEqual(world.log, restoreGateOps(), label);
      assert.deepEqual(restoreWritesOf(world), [], label);
      assert.deepEqual(world.misuse, [], label);
    }
  }
  // 対照: 段が戻す公開範囲と同じ・古い形（段が無い）は比べから外す
  const offered = [
    [
      "元は欄なし・足された写真が public",
      acceptSeed({ images: [...hidePostData().images, { storagePath: acceptAddedPath("public") }] }, { original: admin.ORIGINAL_VISIBILITY_ABSENT }),
    ],
    ["古い形の写真", acceptSeed({ images: [...hidePostData().images, { storagePath: `posts/${UID}/bbbb.jpg` }] })],
  ];
  for (const [label, seed] of offered) {
    const world = fakeRestoreWorld(seed);
    const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
    assert.equal(exitCode, 1, label);
    assert.match(acceptWordOf(lines) ?? "", /^[0-9a-f]{8}$/, `${label}\n${lines.join("\n")}`);
    assert.deepEqual(restoreWritesOf(world), [], label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore --accept（断る・公開範囲が private でない・形が合わない写真の参照・2026-12-25 利用者の決定）: 写真も読まずに合言葉を出さずに 1。--accept でも同じ", async () => {
  /** [説明, 種を作る手（毎回作り直す）, 出す行の一部] */
  const cases = [
    ["公開範囲が public", () => acceptSeed({ visibility: "public" }), "公開範囲が private でない"],
    [
      "別の人の写真の参照",
      () => acceptSeed({ images: [...hidePostData().images, { storagePath: "posts/dddddddddddddddddddddddddddd/public/x.jpg" }] }),
      "形が合わない写真の参照が 1 件",
    ],
  ];
  for (const [label, makeSeed, part] of cases) {
    for (const accept of [null, WORD]) {
      const world = fakeRestoreWorld(makeSeed());
      const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept });
      assert.equal(exitCode, 1, label);
      assert.ok(lines.some((line) => line.includes(part)), `${label}\n${lines.join("\n")}`);
      assert.equal(acceptWordOf(lines), null, label);
      assert.equal(lines.includes(ACCEPT_REFUSED), accept !== null, label);
      assert.deepEqual(world.log, restoreGateOps(), label);
      assert.deepEqual(restoreWritesOf(world), [], label);
      assert.deepEqual(world.misuse, [], label);
    }
  }
  // 公開範囲が public なら、先に隠し直す 1 行も出す（6.1 のまま）
  const world = fakeRestoreWorld(acceptSeed({ visibility: "public" }));
  const { lines } = await admin.cmdRestore(world.deps, { postId: POST, accept: null });
  assert.ok(lines.includes(`  隠し直す: ${showCommand(`hide ${POST}`)}`), lines.join("\n"));
});

test("U17 restore --accept（要らない）: 中身が控えのときと同じ・戻した後に --accept が来たら、合言葉は使わずに判定だけ読んで 1。--accept なしの 1 行を出す", async () => {
  const cases = [
    ["中身が同じ", restoreCommandSeed(), "--accept は要らない（投稿の中身が、隠したときと同じ）"],
    ["戻した後", restoreCommandSeed({ record: { restoredAt: jstMidnightPlus(100) } }), "--accept は要らない（公開範囲はもう戻してあり、残りは後始末だけ）"],
  ];
  for (const [label, seed, head] of cases) {
    const world = fakeRestoreWorld(seed);
    const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: WORD });
    assert.equal(exitCode, 1, label);
    assert.ok(lines.some((line) => line.startsWith(head)), `${label}\n${lines.join("\n")}`);
    assert.ok(lines.includes(`  --accept なしで流す: ${showCommand(`restore ${POST}`)}`), label);
    assert.deepEqual(world.log, restoreGateOps(), label);
    assert.deepEqual(restoreWritesOf(world), [], label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore --accept（途中で止まったら同じ 1 行で続きから・要件 2.8）: 写真がそろわなければ、同じ合言葉の 1 行を出して 1。写真を戻しても合言葉は変わらず、その 1 行で 0", async () => {
  let failing = true;
  const seed = acceptSeed();
  const expected = { ...seed.docs[HIDE_POST_PATH], visibility: "public" };
  const world = fakeRestoreWorld({
    ...seed,
    photoHooks: { copy: (src) => (failing && src.path === hideHeldPath(HIDE_THUMB) ? "changed" : undefined) },
  });
  const word = acceptWordOf((await admin.cmdRestore(world.deps, { postId: POST, accept: null })).lines);
  const first = await admin.cmdRestore(world.deps, { postId: POST, accept: word });
  assert.equal(first.exitCode, 1, first.lines.join("\n"));
  assert.ok(first.lines.includes(`  続きから（同じ 1 行をもう一度）: ${showCommand(`restore ${POST} --accept ${word}`)}`), first.lines.join("\n"));
  assert.equal(world.store.get(HIDE_POST_PATH).visibility, "private");
  assert.equal(world.store.get(HIDE_RECORD_PATH).restoredAt, undefined);
  // 本体と元の写真はもう元の場所にあるが、合言葉は変わらない
  assert.equal(world.photoWorld.store.has(HIDE_MAIN), true);
  assert.equal(acceptWordOf((await admin.cmdRestore(world.deps, { postId: POST, accept: null })).lines), word);
  failing = false;
  const second = await admin.cmdRestore(world.deps, { postId: POST, accept: word });
  assert.equal(second.exitCode, 0, second.lines.join("\n"));
  assertRestoredWorld(world, expected);
  assert.deepEqual(world.misuse, []);
});

test("U17 restore --accept（書く直前に比べ直す・要件 3.6）: 合言葉の後に投稿か控えの写真の一覧が変わったら、トランザクションの中で比べて書かずに 1", async () => {
  /** [説明, 合言葉の後に世界を変える手, 出す行の後半] */
  const cases = [
    [
      "キャプション",
      (world) => world.store.set(HIDE_POST_PATH, { ...world.store.get(HIDE_POST_PATH), caption: "合言葉の後に書き換えた" }),
      "違う項目: caption",
    ],
    [
      "控えの写真の一覧",
      (world) => {
        const record = world.store.get(HIDE_RECORD_PATH);
        world.store.set(HIDE_RECORD_PATH, { ...record, photos: [...record.photos, { path: acceptAddedPath(), state: "planned" }] });
      },
      "控えか投稿が変わっていた",
    ],
    [
      "控えの元の公開範囲（形は合う別の語）",
      (world) => world.store.set(HIDE_RECORD_PATH, { ...world.store.get(HIDE_RECORD_PATH), originalVisibility: "followers" }),
      "控えか投稿が変わっていた",
    ],
  ];
  for (const [label, change, tail] of cases) {
    let world;
    let changed = false;
    let armed = false;
    world = fakeRestoreWorld({
      ...acceptSeed(),
      // 合言葉の回の 1 枚目を写すとき（判定と合言葉の後・公開範囲のトランザクションの前）に、世界を変える
      photoHooks: {
        copy: () => {
          if (armed && !changed) {
            changed = true;
            change(world);
          }
          return undefined;
        },
      },
    });
    const word = acceptWordOf((await admin.cmdRestore(world.deps, { postId: POST, accept: null })).lines);
    armed = true;
    const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: word });
    assert.equal(exitCode, 1, label);
    assert.equal(changed, true, label);
    assert.deepEqual(restoreWritesOf(world), [], label);
    assert.ok(
      restorePendingOf(lines).includes(
        `  - 公開範囲: 書く直前に比べ直したら、判定のときと違ったので、変えていない（写真は元の場所にそろっている）。${tail}`
      ),
      `${label}\n${lines.join("\n")}`
    );
    assert.equal(world.store.get(HIDE_POST_PATH).visibility, "private", label);
    assert.equal(world.log.some((entry) => entry.startsWith("remove ") || entry.startsWith("list ")), false, label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore --accept（合言葉は対象で変わる・U7 の道具の側）: 写真の世代が変われば別の合言葉（前の合言葉では書かずに 1）。いいねの数だけなら同じ合言葉", async () => {
  const base = fakeRestoreWorld(acceptSeed());
  const word = acceptWordOf((await admin.cmdRestore(base.deps, { postId: POST, accept: null })).lines);
  // 対照: いいねの数だけが違う
  const likes = fakeRestoreWorld(acceptSeed({ likesCount: 99 }));
  assert.equal(acceptWordOf((await admin.cmdRestore(likes.deps, { postId: POST, accept: null })).lines), word);
  // 合言葉を出した後に、運営だけの場所の写真が置き直された（世代が変わった）
  base.photoWorld.store.set(hideHeldPath(HIDE_MAIN), heldPhoto(hideHeldPath(HIDE_MAIN), { generation: "502" }));
  const { lines, exitCode } = await admin.cmdRestore(base.deps, { postId: POST, accept: word });
  assert.equal(exitCode, 1);
  const fresh = acceptWordOf(lines);
  assert.match(fresh ?? "", /^[0-9a-f]{8}$/, lines.join("\n"));
  assert.notEqual(fresh, word);
  assert.deepEqual(restoreWritesOf(base), []);
  assert.deepEqual(takedownWritesOf(base.log), []);
  assert.deepEqual([...base.misuse, ...likes.misuse], []);
});

test("U17 restore --accept（合言葉は今の中身で変わる・要件 3.6）: 合言葉を出した後に投稿か足された写真が変われば、前の合言葉では書かずに 1。出し直す合言葉は前と違う", async () => {
  const added = acceptAddedPath("public");
  /** [説明, 合言葉を出した後に世界を変える手] */
  const cases = [
    [
      "キャプションをもう一度書き換えた",
      (world) => world.store.set(HIDE_POST_PATH, { ...world.store.get(HIDE_POST_PATH), caption: "合言葉の後にもう一度書き換えた" }),
    ],
    ["足された写真を同じ置き場所に置き直した", (world) => world.photoWorld.store.set(added, appPhoto(added, { generation: "222" }))],
  ];
  for (const [label, change] of cases) {
    const seed = acceptSeed({ images: [...hidePostData().images, { storagePath: added }] });
    seed.photos.push(appPhoto(added));
    const world = fakeRestoreWorld(seed);
    const word = acceptWordOf((await admin.cmdRestore(world.deps, { postId: POST, accept: null })).lines);
    assert.match(word ?? "", /^[0-9a-f]{8}$/, label);
    change(world);
    const before = world.store.get(HIDE_POST_PATH);
    const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept: word });
    assert.equal(exitCode, 1, `${label}\n${lines.join("\n")}`);
    assert.ok(lines.some((line) => line.startsWith("渡された合言葉が、今の中身と写真に合わないので、戻さない")), `${label}\n${lines.join("\n")}`);
    const fresh = acceptWordOf(lines);
    assert.match(fresh ?? "", /^[0-9a-f]{8}$/, label);
    assert.notEqual(fresh, word, label);
    assert.deepEqual(restoreWritesOf(world), [], label);
    assert.deepEqual(takedownWritesOf(world.log), [], label);
    assert.deepEqual(world.store.get(HIDE_POST_PATH), before, label);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U17 restore --accept（合言葉を作れない）: 写真を読めなければ、種類だけを出して書かずに 1（「無い」と読み替えて合言葉を出さない）", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: 14 });
  for (const accept of [null, WORD]) {
    const world = fakeRestoreWorld({
      ...acceptSeed(),
      photoHooks: {
        stat: (path) => {
          if (path === hideHeldPath(HIDE_THUMB)) throw failure;
          return undefined;
        },
      },
    });
    const { lines, exitCode } = await admin.cmdRestore(world.deps, { postId: POST, accept });
    assert.equal(exitCode, 1);
    assert.ok(lines.some((line) => line.startsWith("今の中身のまま戻す（--accept）の合言葉: 作れなかった（写真を読めなかった・")), lines.join("\n"));
    assert.equal(acceptWordOf(lines), null);
    assert.equal(lines.some((line) => line.includes("偽の失敗")), false);
    assert.deepEqual(restoreWritesOf(world), []);
    assert.deepEqual(takedownWritesOf(world.log), []);
    assert.deepEqual(world.misuse, []);
  }
});

test("U21 restore --accept（合言葉が合う・目印入り）: 今の中身のまま戻した回の出力にも、目印が 1 度も出ない", async (t) => {
  const { deps } = markerRestoreWorld("restoreAcceptOffer");
  // 合言葉を出す回は cmdRestore で（出す行は main がそのまま console.log に渡す）。合言葉の回は main を通す
  const offer = await admin.cmdRestore(deps, { postId: POST, accept: null });
  assert.equal(offer.exitCode, 1);
  const word = acceptWordOf(offer.lines);
  assert.match(word ?? "", /^[0-9a-f]{8}$/, offer.lines.join("\n"));
  const { out, err, other, exitCode } = await runMain(t, ["restore", POST, "--accept", word], { env: {}, loadDeps: () => deps });
  assert.equal(exitCode, 0, [...out, ...err].join("\n"));
  // 空振りでないこと: 今の中身のまま戻した回である
  assert.ok(out.includes("今の中身のまま戻す（--accept の合言葉が合った・判断 A）"), out.join("\n"));
  assert.deepEqual(findMarkers([...offer.lines, ...out, ...err, ...other]), []);
});

/**
 * U21 の restore の場面の世界。目印入りの投稿（ファイル名に目印の写真を含む）・控え（知らない項目に目印）・
 * 写真の属性（鍵と属性に目印）・通報（書かれた投稿者は目印のメールアドレス）・users を置く。
 *   - restore: 隠した後の世界をそのまま戻す（後始末まで通る）
 *   - restorePhotoErrors: 控えに目印の置き場所（URL）の写真があり、目印のファイル名の写真は写す・ふつうの写真は読むときに失敗する
 *   - restoreTxError: 公開範囲のトランザクションが目印入りのエラーで失敗する
 *   - restoreCleanupErrors: 戻した後の後始末で、消す・一覧・数え直すが目印入りのエラーで失敗する
 *   - restoreFinalErrors: 戻した後の後始末で、控えを消すトランザクションと、読み直しの一覧が目印入りのエラーで失敗する
 *   - restoreOwner: 投稿の持ち主の欄が目印の文字
 *   - restoreReadError: 判定で投稿を読むときに、目印入りのエラーで失敗する
 *   - restoreAcceptOffer: 隠した後に中身が変わった（キャプションが目印・本体は控えの目印の写真・2 枚目は隠した後に足された
 *     目印のファイル名の写真・控えのふつうの写真は使われなくなった）。合言葉を出す回と、合言葉で戻す回に使う（作業 6.3）
 *   作業 9.1 の断る道（どれも目印入りの記録を読んでから断る）:
 *   - restoreHeld: 通報の最後の結果が保全中／restoreHeldRecord: 控えだけに保全中
 *   - restorePostMissing: 隠した後に投稿の文書が消された
 *   - restoreAcceptPrivatePath・restoreAcceptPublic・restoreAcceptForeign: restoreAcceptOffer と同じ中身の変化に、
 *     足された写真の段が private・公開範囲が public・別の人の目印のファイル名の写真の参照、を足したもの（合言葉を出さずに断る）
 *   - restoreHeldBroken: 通報の結果の値が目印の文字（壊れた結果を保全中として扱って断る）
 *   - restoreChangedAtWrite: 写真を写すときに投稿が変わる（書く直前の比べ直しで断る）
 *   - restoreRecordRewritten: 戻した後の後始末の間に控えが書き直される（控えを消さずに 1）
 * @param {"restore"|"restorePhotoErrors"|"restoreTxError"|"restoreCleanupErrors"|"restoreFinalErrors"|"restoreOwner"|"restoreReadError"|"restoreAcceptOffer"|"restoreHeld"|"restoreHeldRecord"|"restorePostMissing"|"restoreAcceptPrivatePath"|"restoreAcceptPublic"|"restoreAcceptForeign"|"restoreHeldBroken"|"restoreChangedAtWrite"|"restoreRecordRewritten"} kind
 */
function markerRestoreWorld(kind) {
  const markedPath = `posts/${UID}/public/目印の空.jpg`;
  const plainPath = `posts/${UID}/public/aaaa.jpg`;
  const addedMarkedPath = `posts/${UID}/${kind === "restoreAcceptPrivatePath" ? "private" : "public"}/目印の新しい空.jpg`;
  /** 中身が変わった投稿の種類（作業 6.3 の合言葉を出す回と、作業 9.1 の --accept の断る道） */
  const offerKind = ["restoreAcceptOffer", "restoreAcceptPrivatePath", "restoreAcceptPublic", "restoreAcceptForeign"].includes(kind);
  const before = markerPostData({
    images: [
      { storagePath: markedPath, url: MARKERS.photoUrl, thumbnail: MARKERS.thumbnailUrl, width: 1, height: 1, order: 0 },
      { storagePath: plainPath, width: 1, height: 1, order: 1 },
    ],
  });
  const restored = kind === "restoreCleanupErrors" || kind === "restoreFinalErrors" || kind === "restoreRecordRewritten";
  const post = { ...before, visibility: restored ? "public" : "private" };
  if (kind === "restoreOwner") post.userId = MARKERS.displayName;
  if (offerKind) {
    post.caption = MARKERS.bio;
    post.images = [
      { storagePath: markedPath, width: 1, height: 1, order: 0 },
      { storagePath: addedMarkedPath, width: 1, height: 1, order: 1 },
    ];
  }
  if (kind === "restoreAcceptPublic") post.visibility = "public";
  if (kind === "restoreAcceptForeign") {
    post.images.push({ storagePath: `posts/dddddddddddddddddddddddddddd/public/${MARKERS.caption}.jpg`, width: 1, height: 1, order: 2 });
  }
  const recordPhotos = [
    { path: markedPath, state: "moved" },
    { path: plainPath, state: "moved" },
  ];
  if (kind === "restorePhotoErrors") recordPhotos.push({ path: MARKERS.photoUrl, state: "moved" });
  const docs = {
    [`posts/${POST}`]: post,
    [`moderationRecords/${POST}`]: {
      postId: POST,
      ownerId: UID,
      originalVisibility: "public",
      hiddenAt: new HandmadeTimestamp(MIDNIGHT_JST_SECONDS, 0),
      fieldHashes: coreRecordFingerprints(before),
      photos: recordPhotos,
      skippedCount: 1,
      note: MARKERS.bio,
      ...(restored ? { restoredAt: jstMidnightPlus(100) } : {}),
    },
    [`users/${UID}`]: markerUserData(),
    [`publicProfiles/${UID}`]: { displayName: MARKERS.displayName, photoURL: MARKERS.profilePhotoUrl, postsCount: 1 },
  };
  const markedHeaders = { contentType: "image/jpeg", contentDisposition: `inline; filename="${MARKERS.landmark}.jpg"` };
  const photos = [
    heldPhoto(hideHeldPath(markedPath), { custom: { heldDownloadTokens: MARKERS.token, note: MARKERS.caption }, headers: markedHeaders }),
    heldPhoto(hideHeldPath(plainPath), { custom: { heldDownloadTokens: MARKERS.token } }),
  ];
  if (restored) {
    photos.push(
      appPhoto(markedPath, { custom: { firebaseStorageDownloadTokens: MARKERS.token, note: MARKERS.caption }, headers: markedHeaders }),
      appPhoto(plainPath, { custom: { firebaseStorageDownloadTokens: MARKERS.token } })
    );
  }
  if (offerKind) {
    photos.push(
      appPhoto(addedMarkedPath, { custom: { firebaseStorageDownloadTokens: MARKERS.token, note: MARKERS.caption }, headers: markedHeaders })
    );
  }
  const reports = [
    showReport({ reason: MARKERS.caption, reportedUserId: MARKERS.email, detail: MARKERS.landmark }),
    showReport({ reason: "spam" }),
  ];
  if (kind === "restoreHeld") reports.push(showReviewedReport("hold", jstMidnightPlus(90)));
  // 壊れた結果（値そのものが目印の文字）は、保全中として扱って断る
  if (kind === "restoreHeldBroken") {
    reports.push(showReport({ reviewResult: MARKERS.caption, reviewedAt: jstMidnightPlus(90) }, jstMidnightPlus(0), jstMidnightPlus(90)));
  }
  if (kind === "restoreHeldRecord") Object.assign(docs[`moderationRecords/${POST}`], { reviewResult: "hold", reviewedAt: jstMidnightPlus(90) });
  if (kind === "restorePostMissing") delete docs[`posts/${POST}`];
  const hooks = {};
  const photoHooks = {};
  const restoreHooks = {};
  if (kind === "restorePhotoErrors") {
    photoHooks.copy = (src) => {
      if (src.path === hideHeldPath(markedPath)) throw markerError();
      return undefined;
    };
    photoHooks.stat = (path) => {
      if (path === plainPath) throw markerError();
      return undefined;
    };
  }
  if (kind === "restoreTxError") hooks.txError = () => markerError();
  if (kind === "restoreCleanupErrors") {
    photoHooks.remove = (path) => {
      if (path === hideHeldPath(markedPath)) throw markerError();
      return undefined;
    };
    restoreHooks.listError = (n) => (n === 1 ? markerError() : undefined);
    hooks.countError = () => markerError();
  }
  if (kind === "restoreFinalErrors") {
    hooks.txError = () => markerError();
    restoreHooks.listError = (n) => (n === 2 ? markerError() : undefined);
  }
  if (kind === "restoreReadError") restoreHooks.getError = (path) => (path === `posts/${POST}` ? markerError() : undefined);
  // 作業 9.1 の断る道: 1 枚目を写すとき（判定の後・公開範囲のトランザクションの前）に、キャプションを目印にし、
  // 名前が目印の知らない項目を足す（書く直前の比べ直しで断る）
  if (kind === "restoreChangedAtWrite") {
    let edited = false;
    photoHooks.copy = () => {
      if (!edited) {
        edited = true;
        world.store.set(`posts/${POST}`, { ...world.store.get(`posts/${POST}`), caption: MARKERS.city, [MARKERS.hashtag]: MARKERS.landmark });
      }
      return undefined;
    };
  }
  // 作業 9.1 の断る道: 戻した後の後始末で、数え直すとき（控えを消す前）に、隠し直されたのに見立てて控えを書き直す
  if (kind === "restoreRecordRewritten") {
    let rewritten = false;
    hooks.countError = () => {
      if (!rewritten) {
        rewritten = true;
        world.store.set(`moderationRecords/${POST}`, { ...omitKey(world.store.get(`moderationRecords/${POST}`), "restoredAt"), note: MARKERS.city });
      }
      return undefined;
    };
  }
  const world = fakeRestoreWorld({ docs, photos, reports, hooks, photoHooks, restoreHooks });
  return { deps: world.deps, reads: () => world.log.filter((entry) => entry.startsWith("get ") || entry.startsWith("reports ")).length };
}

// MARK: - U18 delete の 1 回目（作業 8.1・design.md「delete」の「1 回目の細部」・要件 6.1, 6.2, 6.7, 7.5, 11.8）
//
// 消すものの一覧と合言葉を出すだけ（読むだけ）。偽の世界は restore の偽物（fakeRestoreWorld）。トランザクションの外の書く口・
// batch は misuse に残して投げ、トランザクション・写す口・消す口・数え直しは log に残る（呼ばれたかを見る）。
// Auth と nowMs は、呼べば misuse に残して投げる。
// ⚠️ 8.2・8.3 で行が足されるので、出す行は狙った行の有無で見る（全文一致にしない）。
// ⚠️ 合言葉は値で固定せず、性質（同じ対象なら同じ・世代や中身が変われば変わる）で見る。
// ⚠️ 偽物と種はどれも関数の宣言にする（上の U21_SCENES から呼ばれるため）。

/** delete の 1 回目を流す（--confirm なし） */
async function runDelete(world) {
  return admin.cmdDelete(world.deps, { postId: POST, confirm: null, leaveSkipped: false });
}

/** 出力の合言葉（「合言葉: 」の行の頭の 8 文字。行が無ければ null） */
function deleteWordOf(lines) {
  const head = "合言葉: ";
  const line = lines.find((text) => text.startsWith(head));
  return line === undefined ? null : line.slice(head.length, head.length + 8);
}

/** --confirm の 1 行（形が合わない写真が無いとき） */
function deleteConfirmLine(word) {
  return `  消す（文書は戻せない。一覧を見直してから流す）: ${showCommand(`delete ${POST} --confirm ${word}`)}`;
}

/** --leave-skipped つきの 1 行（形が合わない写真があるとき） */
function deleteLeaveSkippedLine(word) {
  return `  形が合わない写真を残すと決めたうえで消す（文書は戻せない）: ${showCommand(`delete ${POST} --confirm ${word} --leave-skipped`)}`;
}

/** 一覧の 6 つの件数の行 */
function deleteCountLines({ posts = 0, thumbnails = 0, originals = 0, held = 0, outside = 0, doc = true, skipped = 0 } = {}) {
  return [
    `  - 写真: ${posts} 枚（元の場所）`,
    `  - サムネイル: ${thumbnails} 枚（元の場所）`,
    `  - 元の写真: ${originals} 枚（元の場所）`,
    `  - 運営だけの場所へ移した写真: ${held} 枚（うち控えの写真に無い物 ${outside} 件）`,
    doc ? "  - 投稿の文書: 1 件" : "  - 投稿の文書: 0 件（もう無い）",
    `  - 形が合わない写真: ${skipped} 件（道具では消さない）`,
  ];
}

/** 狙った行が、どれも出力にある */
function assertHasLines(lines, expected, label = "") {
  for (const line of expected) assert.ok(lines.includes(line), `${label} 無い行: ${line}\n${lines.join("\n")}`);
}

/** 断る行（一覧も合言葉も出さない）と、6 章の案内 */
const DELETE_MALFORMED_TAIL = "消さない（一覧も合言葉も出さない）。手順書の 6 章（コンソールで行うとき）で、文書を確かめる";

/**
 * 読む口（文書の get・通報の問い合わせ・stat・list）のほかに、何も呼んでいない
 * （トランザクション・写す口・消す口・数え直し・トランザクションの外の書く口・Auth・nowMs）
 */
function assertDeleteReadOnly(world, label = "") {
  assert.deepEqual(world.log.filter((entry) => !/^(get|reports|stat|list) /.test(entry)), [], label);
  assert.deepEqual(restoreWritesOf(world), [], label);
  assert.deepEqual(world.misuse, [], label);
}

/**
 * 隠していない投稿の世界（hide の種＝写真 3 枚は元の場所・公開。控えなし。結果の無い通報 1 件）。
 * hooks は fakeRestoreWorld の hooks（トランザクション・数え直しの失敗。作業 8.2 で通せるようにした）
 */
function deleteUnhiddenWorld({ post, photos, reports = [showReport()], hooks = {}, photoHooks = {}, restoreHooks = {} } = {}) {
  const seed = hideCommandSeed(post === undefined ? {} : { post });
  return fakeRestoreWorld({ docs: seed.docs, photos: photos ?? seed.photos, reports, hooks, photoHooks, restoreHooks });
}

/**
 * 隠した後の世界（restore の種＝投稿は private・控えは moved・写真 3 枚は運営だけの場所・結果の無い通報 1 件）。
 * edit は種を受け取って返す（書き換えてよい。種は毎回作り直す）。hooks は deleteUnhiddenWorld と同じ
 */
function deleteHiddenWorld({ seedOptions = {}, edit = (seed) => seed, reports, hooks = {}, photoHooks = {}, restoreHooks = {} } = {}) {
  const seed = edit(restoreCommandSeed(seedOptions));
  return fakeRestoreWorld({ docs: seed.docs, photos: seed.photos, reports: reports ?? seed.reports, hooks, photoHooks, restoreHooks });
}

/** 出力の合言葉だけを取る */
async function deleteWordFor(world) {
  return deleteWordOf((await runDelete(world)).lines);
}

test("U18 delete: コマンドの表の delete は cmdDelete（作業 8.1 でつないだ・2026-12-25 利用者の決定）", () => {
  assert.equal(admin.COMMANDS.delete, admin.cmdDelete);
});

test("U18 delete（1 回目・隠していない投稿・要件 6.1, 6.2）: 種類ごとの件数と合言葉と --confirm の 1 行を出して 0。読む口だけで、控えも作らない", async () => {
  const world = deleteUnhiddenWorld();
  const { lines, exitCode } = await runDelete(world);
  assert.equal(exitCode, 0, lines.join("\n"));
  assertHasLines(lines, [
    `持ち主（uid）: ${UID}`,
    "控え: 無い（消すときは先に、hide と同じ手で控えを作って非公開にする。写真は移さない）",
    ...deleteCountLines({ posts: 1, thumbnails: 1, originals: 1 }),
  ]);
  const word = deleteWordOf(lines);
  assert.match(word ?? "", /^[0-9a-f]{8}$/, lines.join("\n"));
  assertHasLines(lines, [deleteConfirmLine(word), `  今の状態を見る: ${showCommand(`show ${POST}`)}`]);
  assert.equal(lines.some((line) => line.includes("--leave-skipped")), false, lines.join("\n"));
  assert.equal(lines.some((line) => line.startsWith("文書か控えにあるが")), false, lines.join("\n"));
  // 読む口の順: 判定（投稿 → 控え → 通報）→ 元の場所を 1 枚ずつ（文書の順）→ 運営だけの場所の一覧
  assert.deepEqual(world.log, [...restoreGateOps(), `stat ${HIDE_MAIN}`, `stat ${HIDE_THUMB}`, `stat ${HIDE_ORIGINAL}`, restoreListOp()]);
  assertDeleteReadOnly(world);
  assert.equal(world.store.has(HIDE_RECORD_PATH), false);
  assert.deepEqual([...world.photoWorld.store.keys()].sort(), [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL].sort());
});

test("U18 delete（1 回目・隠した後）: 運営だけの場所の写真を数え、元の場所は 0。読むのは元の場所 3 枚 → 一覧 → 一覧の 3 件", async () => {
  const world = deleteHiddenWorld();
  const { lines, exitCode } = await runDelete(world);
  assert.equal(exitCode, 0, lines.join("\n"));
  assertHasLines(lines, ["控え: ある（隠している）", ...deleteCountLines({ held: 3 })]);
  assert.match(deleteWordOf(lines) ?? "", /^[0-9a-f]{8}$/, lines.join("\n"));
  assert.equal(lines.some((line) => line.startsWith("文書か控えにあるが")), false, lines.join("\n"));
  const heldPaths = [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL].map(hideHeldPath).sort();
  assert.deepEqual(world.log, [
    ...restoreGateOps(),
    `stat ${HIDE_MAIN}`,
    `stat ${HIDE_THUMB}`,
    `stat ${HIDE_ORIGINAL}`,
    restoreListOp(),
    ...heldPaths.map((path) => `stat ${path}`),
  ]);
  assertDeleteReadOnly(world);
});

test("U18 delete（1 回目・2026-12-25 の決定）: 運営だけの場所の、控えの写真に無い物も件数を分けて数え、合言葉に入れる", async () => {
  const extra = `moderation/${UID}/${POST}/posts/public/extra.jpg`;
  const withExtra = (generation) =>
    deleteHiddenWorld({ edit: (seed) => ({ ...seed, photos: [...seed.photos, heldPhoto(extra, { generation })] }) });
  const first = await runDelete(withExtra("700"));
  assert.equal(first.exitCode, 0, first.lines.join("\n"));
  assertHasLines(first.lines, deleteCountLines({ held: 4, outside: 1 }));
  const word = deleteWordOf(first.lines);
  assert.equal(await deleteWordFor(withExtra("700")), word, "同じ対象なら同じ");
  assert.notEqual(await deleteWordFor(deleteHiddenWorld()), word, "控えの写真に無い物も合言葉に入る");
  assert.notEqual(await deleteWordFor(withExtra("701")), word, "その物の世代が変われば変わる");
});

test("U18 delete（1 回目・文書が無く控えだけ・2026-12-25 の決定）: 投稿の文書 0 件で、運営だけの場所の写真を数えて 0。合言葉は文書があるときと違う", async () => {
  const world = deleteHiddenWorld({
    edit: (seed) => {
      delete seed.docs[HIDE_POST_PATH];
      return seed;
    },
  });
  const { lines, exitCode } = await runDelete(world);
  assert.equal(exitCode, 0, lines.join("\n"));
  assertHasLines(lines, ["控え: ある（隠している）", ...deleteCountLines({ held: 3, doc: false })]);
  const word = deleteWordOf(lines);
  assert.match(word ?? "", /^[0-9a-f]{8}$/, lines.join("\n"));
  // 写真は同じでも、文書の指紋が入らない（null）ので、文書があるときと違う
  assert.notEqual(await deleteWordFor(deleteHiddenWorld()), word);
  assertDeleteReadOnly(world);
});

test("U18 delete（1 回目・文書が無く、控えの写真が元の場所に残る＝隠す途中で止まった）: 控えの写真も元の場所の対象に入れて数える", async () => {
  const world = deleteHiddenWorld({
    seedOptions: { states: ["planned", "planned", "planned"], held: [], originals: [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL] },
    edit: (seed) => {
      delete seed.docs[HIDE_POST_PATH];
      return seed;
    },
  });
  const { lines, exitCode } = await runDelete(world);
  assert.equal(exitCode, 0, lines.join("\n"));
  assertHasLines(lines, ["控え: ある（隠している）", ...deleteCountLines({ posts: 1, thumbnails: 1, originals: 1, doc: false })]);
  // 文書が無いので、元の場所の候補は控えの写真だけ（控えの順）
  assert.deepEqual(world.log, [...restoreGateOps(), `stat ${HIDE_MAIN}`, `stat ${HIDE_THUMB}`, `stat ${HIDE_ORIGINAL}`, restoreListOp()]);
  assertDeleteReadOnly(world);
});

test("U18 delete（1 回目・戻した後・2026-12-25 の決定）: 後始末が残っている控えでも一覧を出す。写真は元の場所で数える", async () => {
  const world = deleteHiddenWorld({
    seedOptions: { record: { restoredAt: jstMidnightPlus(100) }, held: [], originals: [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL] },
    edit: (seed) => {
      seed.docs[HIDE_POST_PATH] = { ...seed.docs[HIDE_POST_PATH], visibility: "public" };
      return seed;
    },
  });
  const { lines, exitCode } = await runDelete(world);
  assert.equal(exitCode, 0, lines.join("\n"));
  assertHasLines(lines, ["控え: ある（戻した後・後始末が残っている）", ...deleteCountLines({ posts: 1, thumbnails: 1, originals: 1 })]);
  assert.match(deleteWordOf(lines) ?? "", /^[0-9a-f]{8}$/, lines.join("\n"));
  assertDeleteReadOnly(world);
});

test("U18 delete（1 回目・形が合わない写真・2026-12-25 の決定）: 件数と位置を ⚠️ で出し、--leave-skipped の 1 行だけを出して 0。形が合わない置き場所は読まない", async () => {
  const otherPost = `posts/${OTHER_UID}/public/bbbb.jpg`;
  const otherRecord = `posts/${OTHER_UID}/public/cccc.jpg`;
  const world = deleteHiddenWorld({
    edit: (seed) => {
      const post = seed.docs[HIDE_POST_PATH];
      seed.docs[HIDE_POST_PATH] = { ...post, images: [...post.images, { storagePath: otherPost }] };
      const record = seed.docs[HIDE_RECORD_PATH];
      seed.docs[HIDE_RECORD_PATH] = { ...record, photos: [...record.photos, { path: otherRecord, state: "planned" }] };
      return seed;
    },
  });
  const { lines, exitCode } = await runDelete(world);
  assert.equal(exitCode, 0, lines.join("\n"));
  const word = deleteWordOf(lines);
  assertHasLines(lines, [
    ...deleteCountLines({ held: 3, skipped: 2 }),
    "⚠️ 形が合わない写真: 2 件（位置: images[1].storagePath・控えの写真の 4 枚目）。--confirm だけでは何も消さない",
    deleteLeaveSkippedLine(word),
  ]);
  assert.equal(lines.includes(deleteConfirmLine(word)), false, lines.join("\n"));
  assert.equal(world.log.some((entry) => entry.includes(OTHER_UID)), false, world.log.join("\n"));
  assertDeleteReadOnly(world);
});

test("U18 delete（1 回目・どちらの場所にも無い写真）: 対象に入れず、枚数だけを出す", async () => {
  const world = deleteUnhiddenWorld({ photos: [appPhoto(HIDE_MAIN), appPhoto(HIDE_ORIGINAL)] });
  const { lines, exitCode } = await runDelete(world);
  assert.equal(exitCode, 0, lines.join("\n"));
  assertHasLines(lines, [
    ...deleteCountLines({ posts: 1, originals: 1 }),
    "文書か控えにあるが、元の場所にも運営だけの場所にも無い写真: 1 枚（消すものは無い）",
  ]);
  assertDeleteReadOnly(world);
});

test("U18 delete（1 回目・合言葉・U7 の道具の側）: 同じ対象なら同じ。写真の世代・中身が変われば変わる。いいね・コメントの数と公開範囲だけなら同じ", async () => {
  const base = await deleteWordFor(deleteUnhiddenWorld());
  assert.match(base ?? "", /^[0-9a-f]{8}$/);
  assert.equal(await deleteWordFor(deleteUnhiddenWorld()), base, "同じ対象");
  const photosWith = (generation) =>
    hideCommandSeed().photos.map((photo) => (photo.path === HIDE_THUMB ? { ...photo, generation } : photo));
  assert.notEqual(await deleteWordFor(deleteUnhiddenWorld({ photos: photosWith("112") })), base, "元の場所の写真の世代");
  assert.notEqual(await deleteWordFor(deleteUnhiddenWorld({ post: hidePostData({ caption: "書き換えた" }) })), base, "キャプション");
  assert.equal(
    await deleteWordFor(deleteUnhiddenWorld({ post: hidePostData({ likesCount: 99, commentsCount: 7 }) })),
    base,
    "いいね・コメントの数"
  );
  assert.equal(await deleteWordFor(deleteUnhiddenWorld({ post: hidePostData({ visibility: "private" }) })), base, "公開範囲");
  const hiddenBase = await deleteWordFor(deleteHiddenWorld());
  const heldChanged = deleteHiddenWorld({
    edit: (seed) => ({ ...seed, photos: seed.photos.map((photo, i) => (i === 0 ? { ...photo, generation: "501" } : photo)) }),
  });
  assert.notEqual(await deleteWordFor(heldChanged), hiddenBase, "運営だけの場所の写真の世代");
});

test("U18 delete（1 回目・合言葉の用途・U7 の道具の側）: 隠した後に中身が変わった投稿（対象の写真と指紋が --accept と同じ）でも、delete の合言葉は restore の合言葉と違い、restore --accept に渡すと書く口・写す口・消す口に触れずに 1", async () => {
  // 種は毎回作り直す（世界ごとに別の写し）
  const makeWorld = () => {
    const seed = acceptSeed();
    return fakeRestoreWorld({ docs: seed.docs, photos: seed.photos, reports: seed.reports });
  };
  const offered = await admin.cmdRestore(makeWorld().deps, { postId: POST, accept: null });
  const acceptWord = acceptWordOf(offered.lines);
  assert.match(acceptWord ?? "", /^[0-9a-f]{8}$/, offered.lines.join("\n"));
  const deleteWord = await deleteWordFor(makeWorld());
  assert.match(deleteWord ?? "", /^[0-9a-f]{8}$/);
  assert.notEqual(deleteWord, acceptWord);
  const world = makeWorld();
  const refused = await admin.cmdRestore(world.deps, { postId: POST, accept: deleteWord });
  assert.equal(refused.exitCode, 1, refused.lines.join("\n"));
  assert.ok(
    refused.lines.some((line) => line.startsWith("渡された合言葉が、今の中身と写真に合わないので、戻さない")),
    refused.lines.join("\n")
  );
  assertDeleteReadOnly(world);
});

test("U18 delete（1 回目・合言葉に控えの有無と公開範囲を入れない）: 隠すトランザクションで控えを作り private にした後も、合言葉は同じ（8.2 の手順 2 の前提）", async () => {
  const world = deleteUnhiddenWorld();
  const before = deleteWordOf((await runDelete(world)).lines);
  const hidden = await admin.hideInTransaction(world.deps, POST);
  assert.equal(hidden.outcome, "hidden");
  assert.equal(hidden.record, "created");
  assert.equal(hidden.madePrivate, true);
  const after = await runDelete(world);
  assert.equal(after.exitCode, 0, after.lines.join("\n"));
  assertHasLines(after.lines, ["控え: ある（隠している）", ...deleteCountLines({ posts: 1, thumbnails: 1, originals: 1 })]);
  assert.equal(deleteWordOf(after.lines), before);
});

test("U18 delete（断る側・保全中・要件 6.7, 11.8）: 通報の最後の結果が hold なら、Storage を読まずに一覧も合言葉も出さずに 1。壊れた結果も同じ。対照: 後から no_violation・violation を書けば一覧を出す", async () => {
  const held = deleteHiddenWorld({ reports: [showReviewedReport("hold", jstMidnightPlus(90))] });
  const refused = await runDelete(held);
  assert.equal(refused.exitCode, 1, refused.lines.join("\n"));
  assertHasLines(refused.lines, ["今の結果が保全中なので、消さない（一覧も合言葉も出さない）", "  保全中は、戻す・消すを流さない（手順書の 3 章）"]);
  assert.equal(deleteWordOf(refused.lines), null);
  assert.equal(refused.lines.some((line) => line.includes("--confirm")), false, refused.lines.join("\n"));
  assert.deepEqual(held.log, restoreGateOps());
  assertDeleteReadOnly(held);
  // 同じ時刻で食い違う（壊れた結果）も、保全中として断る
  const broken = deleteHiddenWorld({
    reports: [showReviewedReport("no_violation", jstMidnightPlus(90)), showReviewedReport("violation", jstMidnightPlus(90))],
  });
  const brokenResult = await runDelete(broken);
  assert.equal(brokenResult.exitCode, 1, brokenResult.lines.join("\n"));
  assertHasLines(brokenResult.lines, [
    "今の結果を保全中として扱う（結果が食い違う・形が合わない記録がある）ので、消さない（一覧も合言葉も出さない）",
  ]);
  assert.deepEqual(broken.log, restoreGateOps());
  assertDeleteReadOnly(broken);
  for (const result of ["no_violation", "violation"]) {
    const later = deleteHiddenWorld({
      reports: [showReviewedReport("hold", jstMidnightPlus(90)), showReviewedReport(result, jstMidnightPlus(120))],
    });
    const listed = await runDelete(later);
    assert.equal(listed.exitCode, 0, `${result}\n${listed.lines.join("\n")}`);
    assert.match(deleteWordOf(listed.lines) ?? "", /^[0-9a-f]{8}$/, result);
    assertDeleteReadOnly(later, result);
  }
});

test("U18 delete（断る側・保全中（通報なし）・要件 7.5, 11.8）: 控えだけに hold があれば、Storage を読まずに 1。対照: 控えに結果が無い・no_violation なら一覧を出す", async () => {
  const held = deleteHiddenWorld({ reports: [], seedOptions: { record: { reviewResult: "hold", reviewedAt: jstMidnightPlus(90) } } });
  const refused = await runDelete(held);
  assert.equal(refused.exitCode, 1, refused.lines.join("\n"));
  assertHasLines(refused.lines, ["今の結果が保全中なので、消さない（一覧も合言葉も出さない）"]);
  assert.equal(deleteWordOf(refused.lines), null);
  assert.deepEqual(held.log, restoreGateOps());
  assertDeleteReadOnly(held);
  for (const [label, record] of [
    ["結果なし", {}],
    ["no_violation", { reviewResult: "no_violation", reviewedAt: jstMidnightPlus(90) }],
  ]) {
    const plain = deleteHiddenWorld({ reports: [], seedOptions: { record } });
    const listed = await runDelete(plain);
    assert.equal(listed.exitCode, 0, `${label}\n${listed.lines.join("\n")}`);
    assert.match(deleteWordOf(listed.lines) ?? "", /^[0-9a-f]{8}$/, label);
    assertDeleteReadOnly(plain, label);
  }
});

test("U18 delete（断る側・投稿も控えも無い）: 通報に保全中があっても読まずに「消すものが見つからない」で 1。読むのは文書 2 つだけ", async () => {
  const world = fakeRestoreWorld({ reports: [showReviewedReport("hold", jstMidnightPlus(90))] });
  const { lines, exitCode } = await runDelete(world);
  assert.equal(exitCode, 1, lines.join("\n"));
  assert.ok(lines.some((line) => line.startsWith("投稿の文書も控えも無いので、消すものが見つからない")), lines.join("\n"));
  assert.equal(deleteWordOf(lines), null);
  assert.deepEqual(world.log, [`get ${HIDE_POST_PATH}`, `get ${HIDE_RECORD_PATH}`]);
  assertDeleteReadOnly(world);
});

test("U18 delete（断る側・形の問題）: 持ち主の形・持ち主の食い違い・公開範囲の形・控えの写真の一覧の形が合わなければ、Storage を読まずに 6 章で 1。対照: 公開範囲の欄が無い古い投稿は一覧を出す", async () => {
  const hiddenWith = (mutate) =>
    deleteHiddenWorld({
      edit: (seed) => {
        mutate(seed.docs);
        return seed;
      },
    });
  const cases = [
    ["投稿と控えの持ち主が違う", hiddenWith((docs) => (docs[HIDE_RECORD_PATH].ownerId = OTHER_UID)), "投稿の持ち主と、控えの持ち主が違う（値は出さない）"],
    ["投稿の持ち主の形", hiddenWith((docs) => (docs[HIDE_POST_PATH].userId = "a/b")), "投稿の持ち主（userId）の形が合わない"],
    ["隠した投稿の公開範囲の形", hiddenWith((docs) => (docs[HIDE_POST_PATH].visibility = "secret")), "投稿の公開範囲（visibility）の形が合わない"],
    ["控えの写真の一覧の形", hiddenWith((docs) => (docs[HIDE_RECORD_PATH].photos = "moved")), "控えの写真の一覧（photos）の形が合わない"],
    [
      "文書が無く、控えの持ち主の形",
      hiddenWith((docs) => {
        delete docs[HIDE_POST_PATH];
        docs[HIDE_RECORD_PATH].ownerId = "a/b";
      }),
      "控えの持ち主（ownerId）の形が合わない",
    ],
    ["控えが無く、公開範囲の形（8.2 の隠すトランザクションも断る）", deleteUnhiddenWorld({ post: hidePostData({ visibility: "secret" }) }), "投稿の公開範囲（visibility）の形が合わない"],
  ];
  for (const [label, world, problem] of cases) {
    const { lines, exitCode } = await runDelete(world);
    assert.equal(exitCode, 1, `${label}\n${lines.join("\n")}`);
    assertHasLines(lines, [`⚠️ ${problem}`, DELETE_MALFORMED_TAIL], label);
    assert.equal(deleteWordOf(lines), null, label);
    assert.deepEqual(world.log, restoreGateOps(), label);
    assertDeleteReadOnly(world, label);
  }
  // 対照: 公開範囲の欄が無い古い投稿は、アプリと同じく公開と読むので断らない
  const legacy = deleteUnhiddenWorld({ post: omitKey(hidePostData(), "visibility") });
  const listed = await runDelete(legacy);
  assert.equal(listed.exitCode, 0, listed.lines.join("\n"));
  assert.match(deleteWordOf(listed.lines) ?? "", /^[0-9a-f]{8}$/);
  assertDeleteReadOnly(legacy);
});

test("U18 delete（F1・控えの restoredAt が時刻として読めない・投稿あり）: 1 回目は Storage を読まずに一覧も合言葉も出さずに 6 章で 1。--confirm の 2 回目も手順 1 の判定で断る（トランザクション・写真の口は 0 回）", async () => {
  // 合言葉は restoredAt を含まないので、読める restoredAt の同じ世界で取る
  const word = await deleteWordFor(deleteHiddenWorld({ seedOptions: { record: { restoredAt: jstMidnightPlus(100) } } }));
  assert.match(word ?? "", /^[0-9a-f]{8}$/);
  for (const [label, restoredAt] of BAD_RESTORED_AT_CASES) {
    const first = deleteHiddenWorld({ seedOptions: { record: { restoredAt } } });
    const listed = await runDelete(first);
    assert.equal(listed.exitCode, 1, `${label}\n${listed.lines.join("\n")}`);
    assertHasLines(listed.lines, [`⚠️ ${RESTORED_AT_PROBLEM}`, DELETE_MALFORMED_TAIL], label);
    assert.equal(deleteWordOf(listed.lines), null, label);
    assert.deepEqual(first.log, restoreGateOps(), label);
    assertDeleteReadOnly(first, label);

    const second = deleteHiddenWorld({ seedOptions: { record: { restoredAt } } });
    const confirmed = await runConfirm(second, word);
    assert.equal(confirmed.exitCode, 1, `${label}\n${confirmed.lines.join("\n")}`);
    assertHasLines(confirmed.lines, [`⚠️ ${RESTORED_AT_PROBLEM}`, DELETE_MALFORMED_TAIL], label);
    assert.equal(deleteWordOf(confirmed.lines), null, label);
    assert.deepEqual(second.log, restoreGateOps(), label);
    assertDeleteReadOnly(second, label);
    assert.equal(second.store.get(HIDE_RECORD_PATH).restoredAt, restoredAt, label);
  }
});

test("U18 delete（F1 の対照・投稿の文書が無い）: 控えの restoredAt が読めなくても形の問題にせず、1 回目は一覧と合言葉を出して 0（手順 2 を通らないため）", async () => {
  for (const [label, restoredAt] of BAD_RESTORED_AT_CASES) {
    const world = deleteHiddenWorld({
      seedOptions: { record: { restoredAt } },
      edit: (seed) => {
        delete seed.docs[HIDE_POST_PATH];
        return seed;
      },
    });
    const { lines, exitCode } = await runDelete(world);
    assert.equal(exitCode, 0, `${label}\n${lines.join("\n")}`);
    assert.equal(lines.includes(`⚠️ ${RESTORED_AT_PROBLEM}`), false, label);
    assert.match(deleteWordOf(lines) ?? "", /^[0-9a-f]{8}$/, label);
    assertDeleteReadOnly(world, label);
  }
});

test("U18 delete（F1 の表示・投稿の文書が無い）: 控えの restoredAt が読めなければ、1 回目の一覧の控えの行を「戻した後」と出さず、戻した日時の形が合わないと出す（一覧と合言葉は今どおり）", async () => {
  for (const [label, restoredAt] of BAD_RESTORED_AT_CASES) {
    const world = deleteHiddenWorld({
      seedOptions: { record: { restoredAt } },
      edit: (seed) => {
        delete seed.docs[HIDE_POST_PATH];
        return seed;
      },
    });
    const { lines, exitCode } = await runDelete(world);
    const text = `${label}\n${lines.join("\n")}`;
    assert.equal(exitCode, 0, text);
    assert.ok(lines.includes(`控え: ある（${RESTORED_AT_PROBLEM}。戻した後かは分からない）`), text);
    assert.equal(lines.some((line) => line.includes("戻した後・後始末")), false, text);
    assert.match(deleteWordOf(lines) ?? "", /^[0-9a-f]{8}$/, text);
    assertDeleteReadOnly(world, label);
  }
});

test("U18 delete（読み込みの失敗・要件 5.6 と同じ向き）: 文書・通報・stat・一覧の失敗は 0 件と読まずに投げ、main は種類だけを出して 1（一覧も合言葉も出さない）", async (t) => {
  const failure = () => Object.assign(new Error("偽の失敗"), { code: "storage/unknown" });
  const throwOn = (target) => (path) => {
    if (path === target) throw failure();
    return undefined;
  };
  const cases = [
    ["控えの読み込み", deleteUnhiddenWorld({ restoreHooks: { getError: (path) => (path === HIDE_RECORD_PATH ? failure() : undefined) } })],
    ["通報の問い合わせ", deleteUnhiddenWorld({ restoreHooks: { reportsError: () => failure() } })],
    ["元の場所の stat", deleteUnhiddenWorld({ photoHooks: { stat: throwOn(HIDE_THUMB) } })],
    ["運営だけの場所の一覧", deleteHiddenWorld({ restoreHooks: { listError: () => failure() } })],
    ["運営だけの場所の stat", deleteHiddenWorld({ photoHooks: { stat: throwOn(hideHeldPath(HIDE_THUMB)) } })],
  ];
  for (const [label, world] of cases) {
    await assert.rejects(runDelete(world), (err) => err.code === "storage/unknown", label);
    const { exitCode, out, err } = await runMain(t, ["delete", POST], { env: {}, loadDeps: () => world.deps });
    assert.equal(exitCode, 1, label);
    assert.deepEqual(out, ["🔌 接続先 Firebase プロジェクト: soramoyou-ios"], label);
    assert.deepEqual(err, ["❌ 失敗しました: storage/unknown"], label);
    assertDeleteReadOnly(world, label);
  }
});

test("U21 delete（目印入り）の場面は、空振りでなく一覧と合言葉まで出している（控えの写真に無い物・形が合わない写真を含む）", async () => {
  const { deps } = markerDeleteWorld("delete");
  const { lines, exitCode } = await admin.cmdDelete(deps, { postId: POST, confirm: null, leaveSkipped: false });
  assert.equal(exitCode, 0, lines.join("\n"));
  assertHasLines(lines, deleteCountLines({ held: 3, outside: 1, skipped: 3 }));
  assert.match(deleteWordOf(lines) ?? "", /^[0-9a-f]{8}$/, lines.join("\n"));
});

/**
 * U21 の delete の場面（作業 8.1）。隠した後の目印入りの投稿・控え・通報・写真。
 *   - delete: 写真は運営だけの場所（目印のファイル名の物と、控えの写真に無い目印のファイル名の物を含む）。投稿の写真の URL は
 *     別のバケット（形が合わない写真の位置として出る）・控えの 3 枚目は URL の形（形が合わない写真）
 *   - deleteStatError: 運営だけの場所の、目印のファイル名の写真の stat が、目印入りのエラーで失敗する
 *   - deleteListError: 運営だけの場所の一覧が、目印入りのエラーで失敗する
 *   作業 8.2（2 回目）の場面は、形が合わない写真を置かない（置くと、2 回目は手順 1 で断って消す所まで進まないため）:
 *   - deleteConfirm: 投稿の写真は置き場所だけ・控えの写真は 2 枚。運営だけの場所の 3 件（控えに無い目印のファイル名の物を含む）を消して 0
 *   - deleteConfirmRemoveError: 控えに無い目印のファイル名の物を消す口が、目印入りのエラーで失敗する
 *   - deleteConfirmCountError: 投稿数の数え直しが、目印入りのエラーで失敗する
 *   - deleteConfirmFinalErrors: 控えを消すトランザクション（2 回目の 3 回目のトランザクション）と、最後の読み直しの一覧
 *     （世界の 4 回目の一覧）が、目印入りのエラーで失敗する
 *   - deleteConfirmTxError: 隠すトランザクション（世界の 1 回目のトランザクション）が、目印入りのエラーで失敗する
 *   作業 9.1 の断る道（どれも目印入りの記録を読んでから断る）:
 *   - deleteHeld: 通報の最後の結果が保全中／deleteHeldRecord: 控えだけに保全中／deleteOwner: 投稿の持ち主の欄が目印の文字
 *   - deleteConfirmOwnerMoved: 2 回目の隠すトランザクションの中で、投稿の持ち主が別の人に変わる（手順 2 が形の問題で断る）
 *   - deleteConfirmPostGone: 2 回目の隠すトランザクションの中で、投稿の文書が無くなる（手順 2 が断る）
 *   - deleteConfirmUnhiddenOwnerMoved: 隠していない投稿で、2 回目の隠すトランザクションの中で持ち主が変わる（隠した後に断る）
 *   - deleteConfirmChangedAtDocDelete: 写真を消す間に投稿の中身が変わる（手順 6 が文書を消さずに 1）
 *   - deleteConfirmRecordOwnerMoved: 数え直しの間に控えの持ち主が変わる（控えを消さずに 1）
 * @param {"delete"|"deleteStatError"|"deleteListError"|"deleteConfirm"|"deleteConfirmRemoveError"|"deleteConfirmCountError"
 *   |"deleteConfirmFinalErrors"|"deleteConfirmTxError"|"deleteHeld"|"deleteHeldRecord"|"deleteOwner"|"deleteConfirmOwnerMoved"
 *   |"deleteConfirmPostGone"|"deleteConfirmUnhiddenOwnerMoved"|"deleteConfirmChangedAtDocDelete"|"deleteConfirmRecordOwnerMoved"} kind
 */
function markerDeleteWorld(kind) {
  const markedPath = `posts/${UID}/public/目印の空.jpg`;
  const plainPath = `posts/${UID}/public/aaaa.jpg`;
  const confirmKind = kind.startsWith("deleteConfirm");
  const extraHeld = `moderation/${UID}/${POST}/posts/public/目印の別の空.jpg`;
  const post = markerPostData({
    visibility: "private",
    images: confirmKind
      ? [
          { storagePath: markedPath, width: 1, height: 1, order: 0 },
          { storagePath: plainPath, width: 1, height: 1, order: 1 },
        ]
      : [
          { storagePath: markedPath, url: MARKERS.photoUrl, thumbnail: MARKERS.thumbnailUrl, width: 1, height: 1, order: 0 },
          { storagePath: plainPath, width: 1, height: 1, order: 1 },
        ],
  });
  const docs = {
    [`posts/${POST}`]: post,
    [`moderationRecords/${POST}`]: {
      postId: POST,
      ownerId: UID,
      originalVisibility: "public",
      hiddenAt: new HandmadeTimestamp(MIDNIGHT_JST_SECONDS, 0),
      fieldHashes: coreRecordFingerprints(post),
      photos: [
        { path: markedPath, state: "moved" },
        { path: plainPath, state: "moved" },
        ...(confirmKind ? [] : [{ path: MARKERS.photoUrl, state: "moved" }]),
      ],
      skippedCount: confirmKind ? 0 : 2,
      note: MARKERS.bio,
    },
    [`users/${UID}`]: markerUserData(),
  };
  const markedHeaders = { contentType: "image/jpeg", contentDisposition: `inline; filename="${MARKERS.landmark}.jpg"` };
  const photos = [
    heldPhoto(hideHeldPath(markedPath), { custom: { heldDownloadTokens: MARKERS.token, note: MARKERS.caption }, headers: markedHeaders }),
    heldPhoto(hideHeldPath(plainPath), { custom: { heldDownloadTokens: MARKERS.token } }),
    heldPhoto(extraHeld, { custom: { note: MARKERS.caption }, headers: markedHeaders }),
  ];
  const reports = [
    showReport({ reason: MARKERS.caption, reportedUserId: MARKERS.email, detail: MARKERS.landmark }),
    showReport({ reason: "spam" }),
  ];
  // 作業 9.1 の断る道（どれも目印入りの記録を読んでから断る）
  if (kind === "deleteHeld") reports.push(showReviewedReport("hold", jstMidnightPlus(90)));
  if (kind === "deleteHeldRecord") Object.assign(docs[`moderationRecords/${POST}`], { reviewResult: "hold", reviewedAt: jstMidnightPlus(90) });
  if (kind === "deleteOwner") post.userId = MARKERS.displayName;
  // 隠していない投稿（控えが無く、写真は元の場所・公開）。2 回目の手順 2 で持ち主が変わると、隠した後に「一覧のときと違う」で断る
  if (kind === "deleteConfirmUnhiddenOwnerMoved") {
    delete docs[`moderationRecords/${POST}`];
    post.visibility = "public";
    photos.splice(
      0,
      photos.length,
      appPhoto(markedPath, { custom: { firebaseStorageDownloadTokens: MARKERS.token, note: MARKERS.caption }, headers: markedHeaders }),
      appPhoto(plainPath, { custom: { firebaseStorageDownloadTokens: MARKERS.token } })
    );
  }
  const hooks = {};
  const photoHooks = {};
  const restoreHooks = {};
  // 2 回目の隠すトランザクションの中で投稿を読む直前に、世界を変える（手順 2 が断る）
  const duringHide = (mutate) => {
    let done = false;
    return (path) => {
      if (path === `posts/${POST}` && !done) {
        done = true;
        mutate(path);
      }
      return undefined;
    };
  };
  if (kind === "deleteConfirmPostGone") hooks.getError = duringHide((path) => world.store.delete(path));
  if (kind === "deleteConfirmUnhiddenOwnerMoved") {
    hooks.getError = duringHide((path) => world.store.set(path, { ...world.store.get(path), userId: OTHER_UID }));
  }
  // 運営だけの場所の、控えに無い目印のファイル名の物を消すとき（手順 4）に、投稿のキャプションを目印にし、
  // 名前が目印の知らない項目を足す（手順 6 の比べ直しで、文書を消さずに 1）
  if (kind === "deleteConfirmChangedAtDocDelete") {
    let edited = false;
    photoHooks.remove = (path) => {
      if (path === extraHeld && !edited) {
        edited = true;
        world.store.set(`posts/${POST}`, { ...world.store.get(`posts/${POST}`), caption: MARKERS.city, [MARKERS.hashtag]: MARKERS.landmark });
      }
      return undefined;
    };
  }
  // 数え直すとき（控えを消す前）に、控えの持ち主を別の人にする（控えを消さずに 1）
  if (kind === "deleteConfirmRecordOwnerMoved") {
    let moved = false;
    hooks.countError = () => {
      if (!moved) {
        moved = true;
        world.store.set(`moderationRecords/${POST}`, { ...world.store.get(`moderationRecords/${POST}`), ownerId: OTHER_UID, note: MARKERS.city });
      }
      return undefined;
    };
  }
  if (kind === "deleteConfirmOwnerMoved") {
    // 2 回目の隠すトランザクションの中で投稿を読む直前に、持ち主を別の人に書き換える（手順 2 が断る）
    let moved = false;
    hooks.getError = (path) => {
      if (path === `posts/${POST}` && !moved) {
        moved = true;
        world.store.set(path, { ...world.store.get(path), userId: OTHER_UID });
      }
      return undefined;
    };
  }
  if (kind === "deleteStatError") {
    photoHooks.stat = (path) => {
      if (path === hideHeldPath(markedPath)) throw markerError();
      return undefined;
    };
  }
  if (kind === "deleteListError") restoreHooks.listError = () => markerError();
  if (kind === "deleteConfirmRemoveError") {
    photoHooks.remove = (path) => {
      if (path === extraHeld) throw markerError();
      return undefined;
    };
  }
  if (kind === "deleteConfirmCountError") hooks.countError = () => markerError();
  if (kind === "deleteConfirmFinalErrors") {
    hooks.txError = (n) => (n === 3 ? markerError() : undefined);
    restoreHooks.listError = (n) => (n === 4 ? markerError() : undefined);
  }
  if (kind === "deleteConfirmTxError") hooks.txError = (n) => (n === 1 ? markerError() : undefined);
  const world = fakeRestoreWorld({ docs, photos, reports, hooks, photoHooks, restoreHooks });
  return { deps: world.deps, reads: () => world.log.filter((entry) => entry.startsWith("get ") || entry.startsWith("reports ")).length };
}

// MARK: - U18 delete の 2 回目（作業 8.2・design.md「delete」の手順 1〜8 と「2 回目の細部」・要件 3.8, 4.7, 5.3, 6.2〜6.6, 6.8, 11.4, 11.8）
//
// 偽の世界は 1 回目と同じ fakeRestoreWorld（トランザクション・写真の消す口・数え直し・文書の get がそろっている）。
// ⚠️ 出す行は狙った行の有無で見る（全文一致にしない。8.3 で行が足される）。合言葉は値で固定せず、1 回目の出力から取る。
// ⚠️ 口の順は、2 回目を流す前の log の長さから後ろだけを見る（1 回目の読む口を混ぜない）。
// ⚠️ 写真の消す口の偽物は、hooks.remove が undefined を返すと、ふつうに消す（hooks の中で世界を書き換えて、途中の変化を作る）。

/** 2 回目を流す */
async function runConfirm(world, word) {
  return admin.cmdDelete(world.deps, { postId: POST, confirm: word, leaveSkipped: false });
}

/**
 * 1 回目で合言葉を取り、その合言葉で 2 回目を流す。ops は 2 回目に呼ばれた口だけ。
 * @returns {Promise<{ lines: string[], exitCode: number, word: string, listed: Object, ops: string[] }>}
 */
async function listThenConfirm(world) {
  const listed = await runDelete(world);
  const word = deleteWordOf(listed.lines);
  assert.match(word ?? "", /^[0-9a-f]{8}$/, listed.lines.join("\n"));
  const start = world.log.length;
  const result = await runConfirm(world, word);
  return { ...result, word, listed, ops: world.log.slice(start) };
}

/** 2 回目の最後の 2 行（posts --uid と unstop --uid） */
function deleteAfterLines() {
  return [
    `  同じ人のほかの投稿を見る: ${showCommand(`posts --uid ${UID}`)}`,
    `  アカウントを戻すとき（delete はアカウントを変えない）: ${showCommand(`unstop --uid ${UID}`)}`,
  ];
}

/** 「まだ」があるときの続きからの 2 行 */
function deleteRetryLines() {
  return [`  続きから（一覧と新しい合言葉を出す）: ${showCommand(`delete ${POST}`)}`, `  今の状態を見る: ${showCommand(`show ${POST}`)}`];
}

/** 最後の読み直しが全部 0 のときの行 */
const DELETE_FINAL_CLEAN =
  "読み直した結果（元の場所・運営だけの場所・投稿の文書・控えを、もう一度読んだ）: " +
  "元の場所に残っている 0 枚・運営だけの場所に残っている 0 枚・投稿の文書: 無い・控え: 無い";

/** 手順 5 の読み直しの行 */
function deleteRecheckLine(originals, held) {
  return `読み直した結果（元の場所と運営だけの場所を、もう一度読んだ）: 元の場所に残っている ${originals} 枚・運営だけの場所に残っている ${held} 枚`;
}

/** 元の場所の 3 枚を読む口（文書の順） */
function deleteOriginalStatOps() {
  return [`stat ${HIDE_MAIN}`, `stat ${HIDE_THUMB}`, `stat ${HIDE_ORIGINAL}`];
}

/** 2 回目の口のうち、書く口・消す口（トランザクション・消す口・数え直しの update） */
function deleteWriteOps(ops) {
  return ops.filter((entry) => entry === "tx" || entry.startsWith("remove ") || entry.startsWith("update ") || entry.startsWith("copy "));
}

/** 済んで 0 になったこと（文書・控え・写真が無く、「まだ」が無い・最後の 2 行がある・続きからの行が無い） */
function assertDeleteFinished(world, { lines, exitCode }, label = "") {
  assert.equal(exitCode, 0, `${label}\n${lines.join("\n")}`);
  assertHasLines(lines, ["まだのこと: 無い", DELETE_FINAL_CLEAN, ...deleteAfterLines()], label);
  assert.equal(lines.some((line) => line.startsWith("  続きから")), false, `${label}\n${lines.join("\n")}`);
  assert.equal(world.store.has(HIDE_POST_PATH), false, label);
  assert.equal(world.store.has(HIDE_RECORD_PATH), false, label);
  assert.deepEqual([...world.photoWorld.store.keys()], [], label);
  assert.deepEqual(world.misuse, [], label);
}

test("U18 delete（2 回目・隠していない投稿・要件 6.4〜6.6・「確認が無い」の対照）: 1 回目の合言葉で、非公開にして控えを作る → 写真 3 枚を消す → 読み直す → 文書 → 数え直す → 控えの順に消して 0", async () => {
  let atFirstRemove = null;
  const world = deleteUnhiddenWorld({
    photoHooks: {
      remove: () => {
        if (atFirstRemove === null) {
          atFirstRemove = { post: world.store.get(HIDE_POST_PATH), record: world.store.get(HIDE_RECORD_PATH) };
        }
        return undefined;
      },
    },
  });
  const result = await listThenConfirm(world);
  assertDeleteFinished(world, result);
  // 手順 2: 写真を消す前に、非公開にして控えを作っていた
  assert.equal(atFirstRemove.post.visibility, "private");
  assert.equal(atFirstRemove.record.ownerId, UID);
  assert.deepEqual(result.ops, [
    ...restoreGateOps(),
    ...deleteOriginalStatOps(),
    restoreListOp(),
    "tx",
    `remove ${HIDE_MAIN}`,
    `remove ${HIDE_THUMB}`,
    `remove ${HIDE_ORIGINAL}`,
    ...deleteOriginalStatOps(),
    restoreListOp(),
    "tx",
    ...hideRecountOps(),
    "tx",
    ...deleteOriginalStatOps(),
    restoreListOp(),
    `get ${HIDE_POST_PATH}`,
    `get ${HIDE_RECORD_PATH}`,
  ]);
  assertHasLines(result.lines, [
    `持ち主（uid）: ${UID}`,
    "  - 公開範囲: private にした",
    "  - 控え: 作った",
    "  - 元の場所の写真: 一覧の 3 枚のうち、消した 3 枚・もう無かった 0 枚",
    "  - 運営だけの場所の写真: 一覧に無い（消すものは無い）",
    "  - 投稿の文書: 消した",
    "  - 投稿数: users は数え直した・publicProfiles は数え直した",
    "  - 控え: 消した",
  ]);
  // 消すのは一覧のときの世代を条件に
  const removes = world.photoWorld.calls.filter((call) => call.op === "remove");
  assert.deepEqual(removes.map(({ generation }) => generation), ["111", "111", "111"]);
  // 数え直しは、消した後の数（同じ持ち主の公開の投稿 1 件だけ）
  assert.equal(world.store.get(`users/${UID}`).postsCount, 1);
  assert.equal(world.store.get(`publicProfiles/${UID}`).postsCount, 1);
});

test("U18 delete（2 回目・隠した後・2026-12-25 の決定）: 運営だけの場所の、控えの写真に無い物も含めて全部を消して 0。控えは書き換えず、公開範囲にも書かない", async () => {
  const extra = `moderation/${UID}/${POST}/posts/public/extra.jpg`;
  const world = deleteHiddenWorld({ edit: (seed) => ({ ...seed, photos: [...seed.photos, heldPhoto(extra, { generation: "700" })] }) });
  const result = await listThenConfirm(world);
  assertDeleteFinished(world, result);
  // 1 回目: もう private なので「非公開にする」の行は出ない
  assert.equal(result.listed.lines.some((line) => line.startsWith("公開範囲: private でない")), false, result.listed.lines.join("\n"));
  assertHasLines(result.lines, [
    "  - 公開範囲: もう private だった（書いていない）",
    "  - 控え: もうあった（最初の控えは書き換えていない）",
    "  - 元の場所の写真: 一覧に無い（消すものは無い）",
    "  - 運営だけの場所の写真: 一覧の 4 枚のうち、消した 4 枚・もう無かった 0 枚",
  ]);
  // 隠すトランザクションは読むだけ（書く口を呼んでいない）
  const hideTxWrites = world.hideCalls.filter((call) => call.op !== "get" && call.op !== "delete");
  assert.deepEqual(hideTxWrites, []);
});

test("U18 delete（2 回目・控えがあって公開・2026-12-25 の決定）: 戻した後も、控えがあるのに公開範囲が private でない投稿も、写真を消す前に非公開にする。1 回目はそのことを 1 行で知らせる", async () => {
  const cases = [
    [
      "戻した後",
      { record: { restoredAt: jstMidnightPlus(100) }, held: [], originals: [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL] },
      "公開範囲: private でない（消すときは先に、hide と同じ手で控えを隠したものとして書き直し、非公開にする。写真は移さない）",
      "  - 控え: 戻した後だったので、新しく隠すものとして書き直した",
    ],
    [
      "隠している控えで、公開範囲が private でない",
      {},
      "公開範囲: private でない（消すときは先に、hide と同じ手で非公開にする。写真は移さない）",
      "  - 控え: もうあった（最初の控えは書き換えていない）",
    ],
  ];
  for (const [label, seedOptions, listLine, recordLine] of cases) {
    let atFirstRemove = null;
    const world = deleteHiddenWorld({
      seedOptions,
      edit: (seed) => {
        seed.docs[HIDE_POST_PATH] = { ...seed.docs[HIDE_POST_PATH], visibility: "public" };
        return seed;
      },
      photoHooks: {
        remove: () => {
          if (atFirstRemove === null) {
            atFirstRemove = { post: world.store.get(HIDE_POST_PATH), record: world.store.get(HIDE_RECORD_PATH) };
          }
          return undefined;
        },
      },
    });
    const result = await listThenConfirm(world);
    assertHasLines(result.listed.lines, [listLine], label);
    assertDeleteFinished(world, result, label);
    assert.equal(atFirstRemove.post.visibility, "private", label);
    assert.equal(atFirstRemove.record.restoredAt, undefined, label);
    assertHasLines(result.lines, ["  - 公開範囲: private にした", recordLine], label);
  }
});

test("U18 delete（2 回目・文書が無く控えだけ・2026-12-25 の決定）: 隠すトランザクションも文書のトランザクションも流さず、運営だけの場所 → 数え直す → 控えの順に消して 0", async () => {
  const world = deleteHiddenWorld({
    edit: (seed) => {
      delete seed.docs[HIDE_POST_PATH];
      return seed;
    },
  });
  const result = await listThenConfirm(world);
  assertDeleteFinished(world, result);
  const heldPaths = [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL].map(hideHeldPath).sort();
  assert.deepEqual(result.ops, [
    ...restoreGateOps(),
    ...deleteOriginalStatOps(),
    restoreListOp(),
    ...heldPaths.map((path) => `stat ${path}`),
    ...heldPaths.map((path) => `remove ${path}`),
    ...deleteOriginalStatOps(),
    restoreListOp(),
    ...hideRecountOps(),
    "tx",
    ...deleteOriginalStatOps(),
    restoreListOp(),
    `get ${HIDE_POST_PATH}`,
    `get ${HIDE_RECORD_PATH}`,
  ]);
  assertHasLines(result.lines, [
    "  - 公開範囲・控え: 投稿の文書が一覧のときから無いので、隠すトランザクションは流していない",
    "  - 運営だけの場所の写真: 一覧の 3 枚のうち、消した 3 枚・もう無かった 0 枚",
    "  - 投稿の文書: 一覧のときから無い",
    "  - 控え: 消した",
  ]);
});

test("U18 delete（2 回目・断る・合言葉が違う・要件 6.3, 11.8）: 何も書かず・消さずに、新しい一覧と今の合言葉を出して 1。対照は 1 本目（合言葉が合えば消える）", async () => {
  const expected = await deleteWordFor(deleteUnhiddenWorld());
  assert.notEqual(expected, WORD, "作り物の合言葉が、たまたま今の合言葉と同じ");
  const world = deleteUnhiddenWorld();
  const { lines, exitCode } = await runConfirm(world, WORD);
  assert.equal(exitCode, 1, lines.join("\n"));
  assertHasLines(lines, [
    "渡された合言葉が、今の一覧に合わないので、消さない（何も消していない・何も書いていない）",
    ...deleteCountLines({ posts: 1, thumbnails: 1, originals: 1 }),
    deleteConfirmLine(expected),
  ]);
  assert.equal(deleteWordOf(lines), expected);
  assertDeleteReadOnly(world);
  assert.equal(world.store.has(HIDE_RECORD_PATH), false);
  assert.equal(world.store.get(HIDE_POST_PATH).visibility, "public");
  assert.equal(world.photoWorld.store.size, 3);
});

test("U18 delete（2 回目・断る・対象が変わった・要件 6.3, 11.8）: 一覧の後に写真の世代・キャプションが変われば、何も書かずに新しい合言葉で 1。対照: いいねの数・公開範囲だけなら消えて 0", async () => {
  const changes = [
    ["写真の世代", (world) => world.photoWorld.store.set(HIDE_THUMB, appPhoto(HIDE_THUMB, { generation: "112" }))],
    ["キャプション", (world) => world.store.set(HIDE_POST_PATH, { ...world.store.get(HIDE_POST_PATH), caption: "書き換えた" })],
  ];
  for (const [label, change] of changes) {
    const world = deleteUnhiddenWorld();
    const old = await deleteWordFor(world);
    change(world);
    const { lines, exitCode } = await runConfirm(world, old);
    assert.equal(exitCode, 1, `${label}\n${lines.join("\n")}`);
    assertHasLines(lines, ["渡された合言葉が、今の一覧に合わないので、消さない（何も消していない・何も書いていない）"], label);
    const fresh = deleteWordOf(lines);
    assert.match(fresh ?? "", /^[0-9a-f]{8}$/, label);
    assert.notEqual(fresh, old, label);
    assertDeleteReadOnly(world, label);
    assert.equal(world.store.has(HIDE_RECORD_PATH), false, label);
  }
  const sameWord = [
    ["いいね・コメントの数", { likesCount: 99, commentsCount: 7 }],
    ["公開範囲", { visibility: "followers" }],
  ];
  for (const [label, edit] of sameWord) {
    const world = deleteUnhiddenWorld();
    const old = await deleteWordFor(world);
    world.store.set(HIDE_POST_PATH, { ...world.store.get(HIDE_POST_PATH), ...edit });
    const result = await runConfirm(world, old);
    assertDeleteFinished(world, result, label);
  }
});

test("U18 delete（2 回目・合言葉の用途・6.3 からの申し送り）: restore --accept の合言葉を delete --confirm に渡しても、書く口・消す口に触れずに 1", async () => {
  const makeWorld = () => {
    const seed = acceptSeed();
    return fakeRestoreWorld({ docs: seed.docs, photos: seed.photos, reports: seed.reports });
  };
  const offered = await admin.cmdRestore(makeWorld().deps, { postId: POST, accept: null });
  const acceptWord = acceptWordOf(offered.lines);
  assert.match(acceptWord ?? "", /^[0-9a-f]{8}$/, offered.lines.join("\n"));
  const world = makeWorld();
  const { lines, exitCode } = await runConfirm(world, acceptWord);
  assert.equal(exitCode, 1, lines.join("\n"));
  assertHasLines(lines, ["渡された合言葉が、今の一覧に合わないので、消さない（何も消していない・何も書いていない）"]);
  assert.notEqual(deleteWordOf(lines), acceptWord);
  assertDeleteReadOnly(world);
});

test("U18 delete（2 回目・断る・保全中・要件 6.7, 7.5, 11.8）: 合言葉が合っていても、通報か控えに hold があれば Storage を読まずに 1。対照: 後から no_violation を書けば消えて 0", async () => {
  // 合言葉は通報を含まないので、通報の無い同じ世界で取る
  const word = await deleteWordFor(deleteHiddenWorld({ reports: [] }));
  const heldWorlds = [
    ["通報", deleteHiddenWorld({ reports: [showReviewedReport("hold", jstMidnightPlus(90))] })],
    ["控えだけ", deleteHiddenWorld({ reports: [], seedOptions: { record: { reviewResult: "hold", reviewedAt: jstMidnightPlus(90) } } })],
  ];
  for (const [label, world] of heldWorlds) {
    const { lines, exitCode } = await runConfirm(world, word);
    assert.equal(exitCode, 1, `${label}\n${lines.join("\n")}`);
    assertHasLines(lines, ["今の結果が保全中なので、消さない（一覧も合言葉も出さない）", "  保全中は、戻す・消すを流さない（手順書の 3 章）"], label);
    assert.deepEqual(world.log, restoreGateOps(), label);
    assertDeleteReadOnly(world, label);
  }
  const later = deleteHiddenWorld({
    reports: [showReviewedReport("hold", jstMidnightPlus(90)), showReviewedReport("no_violation", jstMidnightPlus(120))],
  });
  assertDeleteFinished(later, await runConfirm(later, word));
});

test("U18 delete（2 回目・断る・形が合わない写真・要件 6.4, 11.8）: 合言葉が合っていても、何も消さず・書かずに、件数と位置と一覧を出して 1（--leave-skipped は 8.3）", async () => {
  const otherPost = `posts/${OTHER_UID}/public/bbbb.jpg`;
  const world = deleteHiddenWorld({
    edit: (seed) => {
      const post = seed.docs[HIDE_POST_PATH];
      seed.docs[HIDE_POST_PATH] = { ...post, images: [...post.images, { storagePath: otherPost }] };
      return seed;
    },
  });
  const listed = await runDelete(world);
  const word = deleteWordOf(listed.lines);
  const { lines, exitCode } = await runConfirm(world, word);
  assert.equal(exitCode, 1, lines.join("\n"));
  assertHasLines(lines, [
    "形が合わない写真があるので、--confirm だけでは消さない（何も消していない・何も書いていない）",
    "⚠️ 形が合わない写真: 1 件（位置: images[1].storagePath）。--confirm だけでは何も消さない",
    deleteLeaveSkippedLine(word),
  ]);
  assertDeleteReadOnly(world);
  assert.equal(world.photoWorld.store.size, 3);
});

test("U18 delete（2 回目・途中の失敗・要件 6.4, 6.5）: 写真 1 枚を消せなければ、ほかは消して読み直し、文書を消さずに 1。delete からやり直せば 0", async () => {
  let failed = false;
  const failure = Object.assign(new Error("偽の失敗"), { code: "storage/unknown" });
  const world = deleteUnhiddenWorld({
    photoHooks: {
      remove: (path) => {
        if (path === HIDE_THUMB && !failed) {
          failed = true;
          throw failure;
        }
        return undefined;
      },
    },
  });
  const first = await listThenConfirm(world);
  assert.equal(first.exitCode, 1, first.lines.join("\n"));
  assertHasLines(first.lines, [
    "  - 元の場所の写真: 一覧の 3 枚のうち、消した 2 枚・もう無かった 0 枚",
    "  - 元の場所の写真: 消す途中で失敗した 1 枚（storage/unknown）",
    "  - 読み直したら、写真が残っていた（元の場所 1 枚・運営だけの場所 0 枚。文書は消していない）",
    deleteRecheckLine(1, 0),
    ...deleteRetryLines(),
    ...deleteAfterLines(),
  ]);
  // 文書は消さず（private のまま）、数え直しにも控えにも進まない
  assert.deepEqual(deleteWriteOps(first.ops), ["tx", `remove ${HIDE_MAIN}`, `remove ${HIDE_THUMB}`, `remove ${HIDE_ORIGINAL}`]);
  assert.equal(world.store.get(HIDE_POST_PATH).visibility, "private");
  assert.equal(world.store.has(HIDE_RECORD_PATH), true);
  // 続きから
  assertDeleteFinished(world, await listThenConfirm(world));
});

test("U18 delete（2 回目・途中の失敗）: 消す口の答えが changed（世代が変わっていた）でも、文書を消さずに 1", async () => {
  const world = deleteUnhiddenWorld({ photoHooks: { remove: (path) => (path === HIDE_MAIN ? "changed" : undefined) } });
  const { lines, exitCode, ops } = await listThenConfirm(world);
  assert.equal(exitCode, 1, lines.join("\n"));
  assertHasLines(lines, [
    "  - 元の場所の写真: まだ消せていない 1 枚（一覧の後に置き直されたか、答えが知らない語だった）",
    "  - 読み直したら、写真が残っていた（元の場所 1 枚・運営だけの場所 0 枚。文書は消していない）",
  ]);
  assert.equal(ops.filter((entry) => entry === "tx").length, 1);
  assert.equal(world.store.has(HIDE_POST_PATH), true);
});

test("U18 delete（2 回目・読み直し・要件 6.4）: 一覧の後に、一覧のとき無かった元の場所の写真や運営だけの場所の物が置かれたら、それを数えて文書を消さずに 1", async () => {
  const placements = [
    ["元の場所（一覧のときは無かった元の写真）", (photoWorld) => photoWorld.store.set(HIDE_ORIGINAL, appPhoto(HIDE_ORIGINAL, { generation: "222" })), [1, 0]],
    [
      "運営だけの場所",
      (photoWorld) => photoWorld.store.set(hideHeldPath(HIDE_MAIN), heldPhoto(hideHeldPath(HIDE_MAIN), { generation: "333" })),
      [0, 1],
    ],
  ];
  for (const [label, place, [originals, held]] of placements) {
    const world = deleteUnhiddenWorld({
      photos: [appPhoto(HIDE_MAIN), appPhoto(HIDE_THUMB)],
      photoHooks: {
        remove: (path, _generation, photoWorld) => {
          if (path === HIDE_THUMB) place(photoWorld);
          return undefined;
        },
      },
    });
    const { lines, exitCode, ops } = await listThenConfirm(world);
    assert.equal(exitCode, 1, `${label}\n${lines.join("\n")}`);
    assertHasLines(
      lines,
      [`  - 読み直したら、写真が残っていた（元の場所 ${originals} 枚・運営だけの場所 ${held} 枚。文書は消していない）`],
      label
    );
    assert.equal(ops.filter((entry) => entry === "tx").length, 1, label);
    assert.equal(world.store.has(HIDE_POST_PATH), true, label);
  }
});

test("U18 delete（2 回目・読み直せない・要件 5.6 と同じ向き）: 手順 5 の読み直しが読めなければ、0 件と読まずに文書を消さずに 1", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: "storage/unknown" });
  // 元の写真の stat は、1 回目・2 回目の一覧・手順 5 の順に 3 回目
  const world = deleteUnhiddenWorld({
    photoHooks: {
      stat: (path, n) => {
        if (path === HIDE_MAIN && n === 3) throw failure;
        return undefined;
      },
    },
  });
  const { lines, exitCode, ops } = await listThenConfirm(world);
  assert.equal(exitCode, 1, lines.join("\n"));
  assertHasLines(lines, [
    "  - 写真の読み直し: 読めなかった（storage/unknown。文書は消していない）",
    "読み直した結果（元の場所と運営だけの場所を、もう一度読んだ）: 写真は読み直せなかった（storage/unknown）",
  ]);
  assert.equal(ops.filter((entry) => entry === "tx").length, 1);
  assert.equal(world.store.has(HIDE_POST_PATH), true);
});

test("U18 delete（2 回目・手順 6・要件 6.3）: 消す直前に文書の中身が変わっていたら消さずに 1。対照: いいねの数・公開範囲だけなら消して 0", async () => {
  const atLastRemove = (edit) => (path) => {
    if (path === HIDE_ORIGINAL) edit();
    return undefined;
  };
  let world = null;
  const editPost = (patch) => () => world.store.set(HIDE_POST_PATH, { ...world.store.get(HIDE_POST_PATH), ...patch });
  world = deleteUnhiddenWorld({ photoHooks: { remove: atLastRemove(editPost({ caption: "書き換えた" })) } });
  const changed = await listThenConfirm(world);
  assert.equal(changed.exitCode, 1, changed.lines.join("\n"));
  assertHasLines(changed.lines, [
    "  - 投稿の文書: 消す直前に比べ直したら、一覧のときと違ったので、消していない（一覧と新しい合言葉からやり直す）。違う項目: caption",
    ...deleteRetryLines(),
  ]);
  // 文書は残り、数え直しと控えには進まない
  assert.equal(world.store.has(HIDE_POST_PATH), true);
  assert.equal(world.store.has(HIDE_RECORD_PATH), true);
  assert.equal(changed.ops.includes("count"), false);
  // 知らない項目が足されても消さない（指紋のまとめた 1 つで拾う）。名前は出さない
  world = deleteUnhiddenWorld({ photoHooks: { remove: atLastRemove(editPost({ e82UnknownField: "足した" })) } });
  const unknown = await listThenConfirm(world);
  assert.equal(unknown.exitCode, 1, unknown.lines.join("\n"));
  assertHasLines(unknown.lines, [
    "  - 投稿の文書: 消す直前に比べ直したら、一覧のときと違ったので、消していない（一覧と新しい合言葉からやり直す）。違う項目: 知らない項目（名前は出さない）",
  ]);
  assert.equal(unknown.lines.some((line) => line.includes("e82UnknownField")), false, unknown.lines.join("\n"));
  assert.equal(world.store.has(HIDE_POST_PATH), true);
  for (const [label, patch] of [
    ["いいね・コメントの数", { likesCount: 99, commentsCount: 7 }],
    ["公開範囲（手順 2 の後に private でなくなった）", { visibility: "public" }],
  ]) {
    world = deleteUnhiddenWorld({ photoHooks: { remove: atLastRemove(editPost(patch)) } });
    assertDeleteFinished(world, await listThenConfirm(world), label);
  }
});

test("U18 delete（2 回目・手順 6）: 消す直前に文書が無くなっていたら、消さずに 1（数え直しと控えに進まない）。delete からやり直せば 0", async () => {
  let world = null;
  world = deleteUnhiddenWorld({
    photoHooks: {
      remove: (path) => {
        if (path === HIDE_ORIGINAL) world.store.delete(HIDE_POST_PATH);
        return undefined;
      },
    },
  });
  const first = await listThenConfirm(world);
  assert.equal(first.exitCode, 1, first.lines.join("\n"));
  assertHasLines(first.lines, ["  - 投稿の文書: 一覧の後に無くなっていた（消していない。一覧と新しい合言葉からやり直す）", ...deleteRetryLines()]);
  assert.equal(first.ops.includes("count"), false);
  assert.equal(world.store.has(HIDE_RECORD_PATH), true);
  assertDeleteFinished(world, await listThenConfirm(world));
});

test("U18 delete（2 回目・手順 7・2026-12-25 の決定）: 数え直しに失敗したら控えを残して 1。続きは、文書が無く控えだけ・消す写真が 0 件の --confirm で 0", async () => {
  let failed = false;
  const failure = Object.assign(new Error("偽の失敗"), { code: "unavailable" });
  const world = deleteUnhiddenWorld({
    hooks: {
      countError: () => {
        if (failed) return undefined;
        failed = true;
        return failure;
      },
    },
  });
  const first = await listThenConfirm(world);
  assert.equal(first.exitCode, 1, first.lines.join("\n"));
  assertHasLines(first.lines, ["  - 投稿の文書: 消した", "  - 投稿数: 数え直せなかった（unavailable。控えは残した）", ...deleteRetryLines()]);
  assert.equal(world.store.has(HIDE_POST_PATH), false);
  assert.equal(world.store.has(HIDE_RECORD_PATH), true);
  // 続き: 1 回目は、文書 0 件・写真 0 枚の一覧と合言葉を出す
  const second = await listThenConfirm(world);
  assertHasLines(second.listed.lines, deleteCountLines({ doc: false }));
  assertDeleteFinished(world, second);
  assert.deepEqual(deleteWriteOps(second.ops), [...hideRecountOps().filter((op) => op.startsWith("update ")), "tx"]);
  assertHasLines(second.lines, [
    "  - 公開範囲・控え: 投稿の文書が一覧のときから無いので、隠すトランザクションは流していない",
    "  - 元の場所の写真: 一覧に無い（消すものは無い）",
    "  - 運営だけの場所の写真: 一覧に無い（消すものは無い）",
    "  - 投稿の文書: 一覧のときから無い",
    "  - 控え: 消した",
  ]);
});

test("U18 delete（2 回目・手順 8）: 控えを消すトランザクションに失敗したら、読み直しに控えが「ある」と出して 1。delete からやり直せば 0", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: "aborted" });
  // 2 回目のトランザクションは、隠す → 文書 → 控え の順（1 回目はトランザクションを使わない）
  const world = deleteUnhiddenWorld({ hooks: { txError: (n) => (n === 3 ? failure : undefined) } });
  const first = await listThenConfirm(world);
  assert.equal(first.exitCode, 1, first.lines.join("\n"));
  assertHasLines(first.lines, [
    "  - 控え: 消せなかった（aborted）",
    "読み直した結果（元の場所・運営だけの場所・投稿の文書・控えを、もう一度読んだ）: 元の場所に残っている 0 枚・運営だけの場所に残っている 0 枚・投稿の文書: 無い・控え: ある",
    ...deleteRetryLines(),
  ]);
  assert.equal(world.store.has(HIDE_RECORD_PATH), true);
  assertDeleteFinished(world, await listThenConfirm(world));
});

test("U18 delete（2 回目・手順 8）: 控えを消す直前に控えの持ち主が変わっていたら、控えを消さずに 1", async () => {
  let world = null;
  world = deleteUnhiddenWorld({
    hooks: {
      // 数え直し（手順 7）の間に、控えの持ち主を書き換える（undefined を返せば数え直しは続く）
      countError: () => {
        world.store.set(HIDE_RECORD_PATH, { ...world.store.get(HIDE_RECORD_PATH), ownerId: OTHER_UID });
        return undefined;
      },
    },
  });
  const { lines, exitCode } = await listThenConfirm(world);
  assert.equal(exitCode, 1, lines.join("\n"));
  assertHasLines(lines, ["  - 投稿の文書: 消した", "  - 控え: 消さなかった（消す直前に読んだら、持ち主が違っていた）", ...deleteRetryLines()]);
  assert.equal(world.store.has(HIDE_RECORD_PATH), true);
});

test("U18 delete（2 回目・最後の読み直し・要件 6.6）: 一覧か文書が読めなければ、0 件・「無い」と読まずに 1", async () => {
  const failure = () => Object.assign(new Error("偽の失敗"), { code: "storage/unknown" });
  const cases = [
    // 一覧は、1 回目・2 回目の一覧・手順 5・最後の順に 4 回目
    ["写真", { listError: (n) => (n === 4 ? failure() : undefined) }, "写真は読み直せなかった（storage/unknown）・投稿の文書: 無い・控え: 無い"],
    // 投稿の get は、1 回目・2 回目の判定・最後の順に 3 回目
    [
      "文書",
      { getError: (path, n) => (path === HIDE_POST_PATH && n === 3 ? failure() : undefined) },
      "元の場所に残っている 0 枚・運営だけの場所に残っている 0 枚・投稿の文書と控え: 読めなかった（storage/unknown）",
    ],
  ];
  for (const [label, restoreHooks, tail] of cases) {
    const world = deleteUnhiddenWorld({ restoreHooks });
    const { lines, exitCode } = await listThenConfirm(world);
    assert.equal(exitCode, 1, `${label}\n${lines.join("\n")}`);
    assertHasLines(
      lines,
      [
        "  - 控え: 消した",
        "  - 読み直したら、写真・文書・控えのどれかが残っていた（か、読めなかった）",
        `読み直した結果（元の場所・運営だけの場所・投稿の文書・控えを、もう一度読んだ）: ${tail}`,
      ],
      label
    );
  }
});

test("U18 delete（2 回目・手順 2 が断る）: 一覧の後に文書が無くなった・形が壊れた・持ち主が変わった、なら写真を消さずに 1。隠すトランザクションの失敗は投げ、main は種類だけを出して 1", async (t) => {
  // 隠すトランザクションの中で文書を読む直前に、世界を書き換える（hooks.getError は undefined を返せば読み進む）
  const duringHide = (mutate) => {
    let done = false;
    return (path) => {
      if (path === HIDE_POST_PATH && !done) {
        done = true;
        mutate();
      }
      return undefined;
    };
  };
  let world = null;
  world = deleteUnhiddenWorld({ hooks: { getError: duringHide(() => world.store.delete(HIDE_POST_PATH)) } });
  const gone = await listThenConfirm(world);
  assert.equal(gone.exitCode, 1, gone.lines.join("\n"));
  assertHasLines(gone.lines, [
    "一覧の後に投稿の文書が無くなったので、何も消さない（何も書いていない）",
    `  一覧と新しい合言葉を出す: ${showCommand(`delete ${POST}`)}`,
  ]);
  assert.deepEqual(deleteWriteOps(gone.ops), ["tx"]);
  assert.equal(world.store.has(HIDE_RECORD_PATH), false);
  assert.equal(world.photoWorld.store.size, 3);

  world = deleteUnhiddenWorld({
    hooks: { getError: duringHide(() => world.store.set(HIDE_POST_PATH, { ...world.store.get(HIDE_POST_PATH), userId: OTHER_UID })) },
  });
  const moved = await listThenConfirm(world);
  assert.equal(moved.exitCode, 1, moved.lines.join("\n"));
  assertHasLines(moved.lines, ["⚠️ 投稿の文書の持ち主が、一覧のときと違う", "写真も文書も消していない。手順書の 6 章（コンソールで行うとき）で、文書を確かめる"]);
  assert.equal(moved.ops.some((entry) => entry.startsWith("remove ")), false);
  assert.equal(world.photoWorld.store.size, 3);

  world = deleteUnhiddenWorld({
    hooks: { getError: duringHide(() => world.store.set(HIDE_POST_PATH, { ...world.store.get(HIDE_POST_PATH), visibility: "secret" })) },
  });
  const broken = await listThenConfirm(world);
  assert.equal(broken.exitCode, 1, broken.lines.join("\n"));
  assertHasLines(broken.lines, [
    "⚠️ 投稿の公開範囲（visibility）の形が合わない",
    "消さない（何も書いていない）。手順書の 6 章（コンソールで行うとき）で、文書を確かめる",
  ]);
  assert.deepEqual(deleteWriteOps(broken.ops), ["tx"]);
  assert.equal(world.store.has(HIDE_RECORD_PATH), false);
  assert.equal(world.photoWorld.store.size, 3);

  const failure = Object.assign(new Error("偽の失敗"), { code: "aborted" });
  world = deleteUnhiddenWorld({ hooks: { txError: (n) => (n === 1 ? failure : undefined) } });
  const word = await deleteWordFor(world);
  await assert.rejects(runConfirm(world, word), (err) => err.code === "aborted");
  const viaMain = deleteUnhiddenWorld({ hooks: { txError: (n) => (n === 1 ? failure : undefined) } });
  const { exitCode, err } = await runMain(t, ["delete", POST, "--confirm", word], { env: {}, loadDeps: () => viaMain.deps });
  assert.equal(exitCode, 1);
  assert.deepEqual(err, ["❌ 失敗しました: aborted"]);
  for (const target of [world, viaMain]) {
    assert.equal(target.log.some((entry) => entry.startsWith("remove ")), false);
    assert.equal(target.store.has(HIDE_RECORD_PATH), false);
  }
});

// MARK: - U18 delete の --leave-skipped と、文書が無いとき（作業 8.3・design.md「delete」の「--leave-skipped と文書が無いときの細部」・
//   要件 1.7, 4.4, 4.7, 6.1, 6.4, 6.6, 6.8, 11.8）
//
// 断る試験と対照の「形が合わない写真」の組: 断る（--leave-skipped なし＝上の「2 回目・断る・形が合わない写真」）・
// 残すと決めて消す（下の 1 本目）・1 枚も無い（--leave-skipped なしは上の「2 回目・隠した後」で消えて 0、付ければ「要らない」で 1）。
// ⚠️ 残す写真は、偽の Storage に実際に置く（置かないと「残った」が、空と空の一致で通ってしまう）。
//    その置き場所に読む口も消す口も 1 度も呼ばれないことと、最後に Storage がその写真だけであることを見る。
// ⚠️ 偽物と種はどれも関数の宣言にする（上の U21_SCENES から呼ばれうるため）。

/** --leave-skipped つきで 2 回目を流す */
async function runLeaveSkipped(world, word) {
  return admin.cmdDelete(world.deps, { postId: POST, confirm: word, leaveSkipped: true });
}

/** 文書の 2 枚目に置く、形が合わない写真の置き場所（ほかの人の写真の形） */
function leavePostPath() {
  return `posts/${OTHER_UID}/public/bbbb.jpg`;
}

/** 控えの 4 枚目に置く、形が合わない写真の置き場所（ほかの人の写真の形） */
function leaveRecordPath() {
  return `posts/${OTHER_UID}/public/cccc.jpg`;
}

/** 残したものの 2 行 */
function deleteLeftLines(count, positions) {
  return [
    `残したもの: 形が合わない写真 ${count} 件（位置: ${positions}）。道具では読んでも消してもいない`,
    "  位置を控えておく（文書と控えを消した後は、道具からはたどれない。手順書の 5 章）",
  ];
}

/**
 * 隠した後の世界に、形が合わない写真を足す（文書の 2 枚目と控えの 4 枚目）。どちらの写真も Storage に実際に置く。
 * withPost が false なら、投稿の文書を消しておく（隠した後に文書が無くなった）。reports・photoHooks は deleteHiddenWorld へ渡す
 */
function deleteSkippedWorld({ withPost = true, reports, photoHooks = {} } = {}) {
  return deleteHiddenWorld({
    reports,
    photoHooks,
    edit: (seed) => {
      const post = seed.docs[HIDE_POST_PATH];
      seed.docs[HIDE_POST_PATH] = { ...post, images: [...post.images, { storagePath: leavePostPath() }] };
      const record = seed.docs[HIDE_RECORD_PATH];
      seed.docs[HIDE_RECORD_PATH] = { ...record, photos: [...record.photos, { path: leaveRecordPath(), state: "planned" }] };
      if (!withPost) delete seed.docs[HIDE_POST_PATH];
      return { ...seed, photos: [...seed.photos, appPhoto(leavePostPath()), appPhoto(leaveRecordPath())] };
    },
  });
}

/** 残すと決めた写真だけが Storage にあり、その置き場所に一度も触れていない */
function assertOnlyLeftRemain(world, label = "") {
  assert.deepEqual([...world.photoWorld.store.keys()].sort(), [leavePostPath(), leaveRecordPath()].sort(), label);
  assert.equal(world.log.some((entry) => entry.includes(OTHER_UID)), false, `${label}\n${world.log.join("\n")}`);
}

test("U18 delete（--leave-skipped・残すと決めて消す・要件 6.4, 6.6, 11.8）: 形が合わない写真だけを読まず消さずに残し、ほかを全部消して 1。残した件数と位置を出し、続きからの 1 行は出さない", async () => {
  const world = deleteSkippedWorld();
  const listed = await runDelete(world);
  const word = deleteWordOf(listed.lines);
  assertHasLines(listed.lines, [deleteLeaveSkippedLine(word)]);
  const start = world.log.length;
  const { lines, exitCode } = await runLeaveSkipped(world, word);
  const ops = world.log.slice(start);
  assert.equal(exitCode, 1, lines.join("\n"));
  assertHasLines(lines, [
    "  - 運営だけの場所の写真: 一覧の 3 枚のうち、消した 3 枚・もう無かった 0 枚",
    "  - 投稿の文書: 消した",
    "  - 控え: 消した",
    "まだのこと: 無い",
    ...deleteLeftLines(2, "images[1].storagePath・控えの写真の 4 枚目"),
    DELETE_FINAL_CLEAN,
    ...deleteAfterLines(),
  ]);
  assert.equal(lines.some((line) => line.startsWith("  続きから")), false, lines.join("\n"));
  assertOnlyLeftRemain(world);
  assert.equal(world.store.has(HIDE_POST_PATH), false);
  assert.equal(world.store.has(HIDE_RECORD_PATH), false);
  assert.deepEqual(world.misuse, []);
  // 順番は --confirm だけのときと同じ（隠す → 運営だけの場所を消す → 文書 → 数え直す → 控え）
  const heldPaths = [HIDE_MAIN, HIDE_THUMB, HIDE_ORIGINAL].map(hideHeldPath).sort();
  assert.deepEqual(deleteWriteOps(ops), ["tx", ...heldPaths.map((path) => `remove ${path}`), "tx", ...hideRecountOps().slice(2), "tx"]);
});

test("U18 delete（--leave-skipped・形が合わない写真が 0 件・2026-12-25 の決定）: 何も書かず・消さずに「要らない」と一覧（--confirm だけの 1 行）を出して 1。対照: 同じ合言葉で --leave-skipped なしなら消えて 0", async () => {
  const world = deleteHiddenWorld();
  const word = await deleteWordFor(world);
  const { lines, exitCode } = await runLeaveSkipped(world, word);
  assert.equal(exitCode, 1, lines.join("\n"));
  assertHasLines(lines, [
    "--leave-skipped は要らない（形が合わない写真が無い）。何も消していない・何も書いていない",
    ...deleteCountLines({ held: 3 }),
    deleteConfirmLine(word),
  ]);
  assert.equal(lines.includes(deleteLeaveSkippedLine(word)), false, lines.join("\n"));
  assertDeleteReadOnly(world);
  assert.equal(world.photoWorld.store.size, 3);
  assert.equal(world.store.has(HIDE_POST_PATH), true);
  assert.equal(world.store.has(HIDE_RECORD_PATH), true);
  // 対照: 札なしで同じ合言葉なら消えて 0
  assertDeleteFinished(world, await runConfirm(world, word));
});

test("U18 delete（--leave-skipped でも先に断る・要件 6.3, 6.7, 11.8）: 合言葉が違う・保全中なら、形が合わない写真があっても何も書かず・消さずに 1。対照は --leave-skipped の 1 本目", async () => {
  const expected = await deleteWordFor(deleteSkippedWorld());
  assert.notEqual(expected, WORD, "作り物の合言葉が、たまたま今の合言葉と同じ");
  const wrong = deleteSkippedWorld();
  const mismatch = await runLeaveSkipped(wrong, WORD);
  assert.equal(mismatch.exitCode, 1, mismatch.lines.join("\n"));
  assertHasLines(mismatch.lines, [
    "渡された合言葉が、今の一覧に合わないので、消さない（何も消していない・何も書いていない）",
    deleteLeaveSkippedLine(expected),
  ]);
  assert.equal(mismatch.lines.some((line) => line.startsWith("残したもの")), false, mismatch.lines.join("\n"));
  assertDeleteReadOnly(wrong);
  assert.equal(wrong.photoWorld.store.size, 5);

  // 合言葉は通報を含まないので、通報の無い同じ世界で取る
  const word = await deleteWordFor(deleteSkippedWorld({ reports: [] }));
  const held = deleteSkippedWorld({ reports: [showReviewedReport("hold", jstMidnightPlus(90))] });
  const refused = await runLeaveSkipped(held, word);
  assert.equal(refused.exitCode, 1, refused.lines.join("\n"));
  assertHasLines(refused.lines, ["今の結果が保全中なので、消さない（一覧も合言葉も出さない）"]);
  assert.deepEqual(held.log, restoreGateOps());
  assertDeleteReadOnly(held);
});

test("U18 delete（--leave-skipped・途中の失敗・要件 6.4, 6.5）: 消せない写真があれば、残したものの行に加えて「まだ」と続きからの 1 行を出し、文書と控えを消さずに 1", async () => {
  const failure = Object.assign(new Error("偽の失敗"), { code: "storage/unknown" });
  const world = deleteSkippedWorld({
    photoHooks: {
      remove: (path) => {
        if (path === hideHeldPath(HIDE_THUMB)) throw failure;
        return undefined;
      },
    },
  });
  const word = await deleteWordFor(world);
  const { lines, exitCode } = await runLeaveSkipped(world, word);
  assert.equal(exitCode, 1, lines.join("\n"));
  assertHasLines(lines, [
    "  - 運営だけの場所の写真: 消す途中で失敗した 1 枚（storage/unknown）",
    ...deleteLeftLines(2, "images[1].storagePath・控えの写真の 4 枚目"),
    ...deleteRetryLines(),
  ]);
  assert.equal(world.store.has(HIDE_POST_PATH), true);
  assert.equal(world.store.has(HIDE_RECORD_PATH), true);
});

test("U18 delete（--leave-skipped・文書が無く控えだけ・要件 6.8）: 控えの形が合わない要素は --confirm だけでは断り、--leave-skipped で運営だけの場所と控えを消して 1。隠すトランザクションは流さない", async () => {
  const world = deleteSkippedWorld({ withPost: false });
  const listed = await runDelete(world);
  assert.equal(listed.exitCode, 0, listed.lines.join("\n"));
  const word = deleteWordOf(listed.lines);
  assertHasLines(listed.lines, [
    ...deleteCountLines({ held: 3, doc: false, skipped: 1 }),
    "⚠️ 形が合わない写真: 1 件（位置: 控えの写真の 4 枚目）。--confirm だけでは何も消さない",
    deleteLeaveSkippedLine(word),
  ]);
  const plain = await runConfirm(world, word);
  assert.equal(plain.exitCode, 1, plain.lines.join("\n"));
  assertHasLines(plain.lines, ["形が合わない写真があるので、--confirm だけでは消さない（何も消していない・何も書いていない）"]);
  assertDeleteReadOnly(world);
  const start = world.log.length;
  const { lines, exitCode } = await runLeaveSkipped(world, word);
  const ops = world.log.slice(start);
  assert.equal(exitCode, 1, lines.join("\n"));
  assertHasLines(lines, [
    "  - 公開範囲・控え: 投稿の文書が一覧のときから無いので、隠すトランザクションは流していない",
    "  - 運営だけの場所の写真: 一覧の 3 枚のうち、消した 3 枚・もう無かった 0 枚",
    "  - 投稿の文書: 一覧のときから無い",
    "  - 控え: 消した",
    "まだのこと: 無い",
    ...deleteLeftLines(1, "控えの写真の 4 枚目"),
    DELETE_FINAL_CLEAN,
  ]);
  // トランザクションは控えを消す 1 回だけ（隠すトランザクションも文書のトランザクションも流さない）
  assert.deepEqual(
    ops.filter((entry) => entry === "tx"),
    ["tx"]
  );
  assertOnlyLeftRemain(world);
  assert.equal(world.store.has(HIDE_RECORD_PATH), false);
  assert.deepEqual(world.misuse, []);
});

test("U18 delete（文書が無く控えだけ・控えの skippedCount・2026-12-25 の決定）: 1 以上なら一覧にその数を 1 行出すだけで、--confirm だけで消して 0。0 なら出さない・文書があるときは読まない・形が合わなければ数の代わりに出す", async () => {
  /** 文書を消し、控えの skippedCount を置いた世界（absent なら欄を消す） */
  const noPost = (skippedCount) =>
    deleteHiddenWorld({
      edit: (seed) => {
        delete seed.docs[HIDE_POST_PATH];
        const record = { ...seed.docs[HIDE_RECORD_PATH], skippedCount };
        seed.docs[HIDE_RECORD_PATH] = skippedCount === "absent" ? omitKey(record, "skippedCount") : record;
        return seed;
      },
    });
  const countLine = (text) => `隠したときに形が合わなかった写真（控えの数）: ${text}（投稿の文書が無いので、位置は分からない。道具では消さない）`;
  const isCountLine = (line) => line.startsWith("隠したときに形が合わなかった写真");

  const world = noPost(2);
  const listed = await runDelete(world);
  assert.equal(listed.exitCode, 0, listed.lines.join("\n"));
  const word = deleteWordOf(listed.lines);
  assertHasLines(listed.lines, [countLine("2 件"), ...deleteCountLines({ held: 3, doc: false }), deleteConfirmLine(word)]);
  assert.equal(listed.lines.includes(deleteLeaveSkippedLine(word)), false, listed.lines.join("\n"));
  // 消す判断には使わない（--confirm だけで消して 0）
  assertDeleteFinished(world, await runConfirm(world, word));

  // 対照: 0 なら出さない・文書があるときは読まない
  assert.equal((await runDelete(noPost(0))).lines.some(isCountLine), false);
  const withPost = await runDelete(deleteHiddenWorld({ seedOptions: { record: { skippedCount: 2 } } }));
  assert.equal(withPost.exitCode, 0, withPost.lines.join("\n"));
  assert.equal(withPost.lines.some(isCountLine), false, withPost.lines.join("\n"));

  // 形: 欄が無ければ（無い）、0 以上の整数でなければ（形が合わない）。どれも断らずに一覧を出す
  for (const [value, text] of [
    ["absent", "（無い）"],
    ["2", "（形が合わない）"],
    [-1, "（形が合わない）"],
    [1.5, "（形が合わない）"],
    [null, "（形が合わない）"],
  ]) {
    const { lines, exitCode } = await runDelete(noPost(value));
    assert.equal(exitCode, 0, `${String(value)}\n${lines.join("\n")}`);
    assertHasLines(lines, [countLine(text)], String(value));
  }
});

test("U21 delete --confirm（合言葉が合う・目印入り）: 消し終えた回・途中で失敗した回の出力にも、目印が 1 度も出ない", async (t) => {
  const cases = [
    ["deleteConfirm", 0, "  - 控え: 消した"],
    ["deleteConfirmRemoveError", 1, "  - 運営だけの場所の写真: 消す途中で失敗した 1 枚（Error）"],
    ["deleteConfirmCountError", 1, "  - 投稿の文書: 消した"],
    ["deleteConfirmFinalErrors", 1, "  - 投稿数: users は数え直した・publicProfiles は記録が無いので数えない（作らない）"],
    ["deleteConfirmTxError", 1, null],
  ];
  for (const [kind, expectedExit, proof] of cases) {
    const { deps } = markerDeleteWorld(kind);
    // 合言葉を出す回は cmdDelete で（出す行は main がそのまま console.log に渡す）。--confirm の回は main を通す
    const listed = await admin.cmdDelete(deps, { postId: POST, confirm: null, leaveSkipped: false });
    assert.equal(listed.exitCode, 0, `${kind}\n${listed.lines.join("\n")}`);
    const word = deleteWordOf(listed.lines);
    assert.match(word ?? "", /^[0-9a-f]{8}$/, kind);
    const { out, err, other, exitCode } = await runMain(t, ["delete", POST, "--confirm", word], { env: {}, loadDeps: () => deps });
    assert.equal(exitCode, expectedExit, `${kind}\n${[...out, ...err].join("\n")}`);
    // 空振りでないこと: 消す所まで進んだ回である（隠すトランザクションの失敗は、種類の 1 行）
    if (proof === null) assert.deepEqual(err, ["❌ 失敗しました: Error"], kind);
    else assert.ok(out.includes(proof), `${kind}\n${out.join("\n")}`);
    assert.deepEqual(findMarkers([...listed.lines, ...out, ...err, ...other]), [], kind);
  }
});

test("U21 delete --confirm --leave-skipped（合言葉が合う・目印入り・作業 8.3）: 目印の URL の形が合わない写真を残して消し終えた回の出力にも、目印が 1 度も出ない", async (t) => {
  // 1 回目の場面と同じ世界（投稿の写真の URL は別のバケット・控えの 3 枚目は URL の形＝どちらも形が合わない写真）
  const { deps } = markerDeleteWorld("delete");
  const listed = await admin.cmdDelete(deps, { postId: POST, confirm: null, leaveSkipped: false });
  assert.equal(listed.exitCode, 0, listed.lines.join("\n"));
  const word = deleteWordOf(listed.lines);
  assert.match(word ?? "", /^[0-9a-f]{8}$/);
  const { out, err, other, exitCode } = await runMain(t, ["delete", POST, "--confirm", word, "--leave-skipped"], { env: {}, loadDeps: () => deps });
  assert.equal(exitCode, 1, [...out, ...err].join("\n"));
  // 空振りでないこと: 残したものの行と、控えを消した行がある（消す所まで進んだ）
  assert.ok(out.some((line) => line.startsWith("残したもの: 形が合わない写真 3 件")), out.join("\n"));
  assert.ok(out.includes("  - 控え: 消した"), out.join("\n"));
  assert.deepEqual(findMarkers([...listed.lines, ...out, ...err, ...other]), []);
});

// MARK: - U19 review（作業 7.1・design.md「post-admin」の「review の細部」・要件 5.5, 7.1〜7.6）
//
// 偽の世界（fakeReviewWorld）は、文書の get・通報の where の get・batch の update と commit だけを持つ。
// ほかの口（文書の set・update・create・delete、batch の set・create・delete、トランザクション、写真、Auth、nowMs、
// deleteField）は、呼ばれたら misuse に名前を残して投げる（どの試験でも misuse が空であることを見る）。
// ⚠️ 試験は、書いた先と鍵・batch と commit の回数・決まった行の有無を見る。出力の行を丸ごと一致で固定しない。
// ⚠️ 偽物と種はどれも関数の宣言にする（上の U21_SCENES から呼ばれるため）。

/** 偽の serverTimestamp が返す印（サーバーの時刻の代わり。同じ印なら同じ時刻）。最初に呼んだときに作る */
function reviewServerTime() {
  reviewServerTime.mark ??= Object.freeze({ fake: "serverTimestamp" });
  return reviewServerTime.mark;
}

/** 別の投稿の投稿 ID（その通報には書かない） */
function reviewOtherPost() {
  return "cccccccc-cccc-4ccc-8ccc-cccccccccccc";
}

/**
 * review の偽の世界。
 *   - docs: { "moderationRecords/<id>": 中身 }。doc().get() はここから答える（posts の文書も置けるが、review は読まない）
 *   - reports: [{ id, data, createTime, updateTime }]。collection("reports").where(…).get() は、等式で本当に絞って、
 *     ref（置き場所つき）を添えて答える
 *   - hooks: getError(path)・queryError(collection)（undefined なら差し込まない）・commitError（commit の失敗）
 * ops には、読む口・書く口を呼んだ順に { op, path?, data? } を残す（batch → update → commit の順を見るため）。
 */
function fakeReviewWorld({ docs = {}, reports = [], hooks = {} } = {}) {
  const ops = [];
  const misuse = [];
  const refuse =
    (name) =>
    (..._args) => {
      misuse.push(name);
      throw new Error(`偽の世界: ${name} は review では呼ばない口`);
    };
  const ref = (path) => ({
    path,
    async get() {
      ops.push({ op: "get", path });
      const error = hooks.getError ? hooks.getError(path) : undefined;
      if (error !== undefined) throw error;
      const exists = Object.hasOwn(docs, path);
      return { exists, data: () => (exists ? docs[path] : undefined) };
    },
    set: refuse("set"),
    update: refuse("update"),
    create: refuse("create"),
    delete: refuse("delete"),
  });
  const query = (collection, filters) => ({
    where(field, operator, value) {
      return query(collection, [...filters, { field, operator, value }]);
    },
    async get() {
      ops.push({ op: "query", collection, filters });
      const error = hooks.queryError ? hooks.queryError(collection) : undefined;
      if (error !== undefined) throw error;
      const source = collection === "reports" ? reports : [];
      return {
        docs: source
          .filter((item) => filters.every((f) => f.operator === "==" && item.data[f.field] === f.value))
          .map((item) => ({
            id: item.id,
            ref: ref(`${collection}/${item.id}`),
            data: () => item.data,
            createTime: item.createTime,
            updateTime: item.updateTime,
          })),
      };
    },
    orderBy: refuse("orderBy"),
    limit: refuse("limit"),
    select: refuse("select"),
    count: refuse("count"),
  });
  const db = {
    collection(collection) {
      return { ...query(collection, []), doc: (id) => ref(`${collection}/${id}`), add: refuse("add") };
    },
    batch() {
      ops.push({ op: "batch" });
      const batch = {
        update(target, data) {
          ops.push({ op: "batch.update", path: target.path, data });
          return batch;
        },
        set: refuse("batch.set"),
        create: refuse("batch.create"),
        delete: refuse("batch.delete"),
        async commit() {
          ops.push({ op: "commit" });
          if (hooks.commitError !== undefined) throw hooks.commitError;
          return [];
        },
      };
      return batch;
    },
    doc: refuse("db.doc"),
    runTransaction: refuse("runTransaction"),
    getAll: refuse("getAll"),
  };
  const deps = {
    db,
    auth: { getUser: refuse("getUser"), updateUser: refuse("updateUser") },
    photos: {
      stat: refuse("photos.stat"),
      list: refuse("photos.list"),
      copy: refuse("photos.copy"),
      remove: refuse("photos.remove"),
    },
    projectId: "demo-review",
    bucketName: "demo-review.appspot.com",
    // 日時はサーバーの時刻だけで書く（手元の時計から作らない）
    nowMs: refuse("nowMs"),
    serverTimestamp: () => {
      ops.push({ op: "serverTimestamp" });
      return reviewServerTime();
    },
    deleteField: refuse("deleteField"),
  };
  return { deps, ops, misuse };
}

/** 通報 1 件の偽物（review 用。置き場所の ID つき）。中身と時刻は show の偽物と同じ形 */
function reviewReport(id, overrides = {}, createTime = jstMidnightPlus(0), updateTime = createTime) {
  return { id, ...showReport(overrides, createTime, updateTime) };
}

/** batch の update の、書いた先と中身（呼んだ順） */
function reviewWritesOf(world) {
  return world.ops.filter((entry) => entry.op === "batch.update").map(({ path, data }) => ({ path, data }));
}

/**
 * 書き込みの形を見る: 書いた先が paths（順は問わない）で、どれも 2 項目だけ（結果は result・日時はサーバーの時刻の印）。
 * batch は 1 つ・commit は 1 回で、commit は全部の update の後（半分だけ書けた状態を作らない）。
 */
function assertReviewWrites(world, { paths, result }) {
  const writes = reviewWritesOf(world);
  assert.deepEqual(writes.map(({ path }) => path).sort(), [...paths].sort());
  for (const { path, data } of writes) {
    assert.deepEqual(Object.keys(data).sort(), ["reviewResult", "reviewedAt"], path);
    assert.equal(data.reviewResult, result, path);
    assert.equal(data.reviewedAt, reviewServerTime(), `${path} の日時がサーバーの時刻でない`);
  }
  const names = world.ops.map((entry) => entry.op);
  assert.equal(names.filter((name) => name === "batch").length, 1, names.join(" "));
  assert.equal(names.filter((name) => name === "commit").length, 1, names.join(" "));
  assert.equal(names.at(-1), "commit", names.join(" "));
  assert.ok(names.indexOf("batch") < names.indexOf("batch.update"), names.join(" "));
}

/** 書く口（batch・update・commit・serverTimestamp）を 1 回も呼んでいないことを見る */
function assertReviewWroteNothing(world) {
  const names = world.ops.map((entry) => entry.op);
  for (const name of ["batch", "batch.update", "commit", "serverTimestamp"]) {
    assert.equal(names.includes(name), false, `${name} を呼んだ: ${names.join(" ")}`);
  }
}

test("U19 review（通報だけ）: その投稿の通報の全件に、結果とサーバーの時刻の 2 項目だけを 1 つの batch で書いて 0。別の投稿の通報と、無い控えには書かない", async () => {
  const world = fakeReviewWorld({
    reports: [
      reviewReport("report-a"),
      reviewReport("report-b", { reason: "other" }, jstMidnightPlus(5)),
      reviewReport("report-other", { postId: reviewOtherPost() }),
    ],
  });
  const { lines, exitCode } = await admin.cmdReview(world.deps, { postId: POST, result: "violation" });
  assert.equal(exitCode, 0, lines.join("\n"));
  assertReviewWrites(world, { paths: ["reports/report-a", "reports/report-b"], result: "violation" });
  assert.ok(lines.includes("結果を書いた: violation（違反）"), lines.join("\n"));
  assert.ok(lines.includes("  通報: 2 件に書いた"), lines.join("\n"));
  assert.ok(lines.includes("  控え: 無い（書いていない）"), lines.join("\n"));
  assert.ok(lines.includes(`確かめる（書いた日時も出る）: ${showCommand(`show ${POST}`)}`), lines.join("\n"));
  // 保全中を書いていない・外していないので、その 2 行は出ない
  assert.equal(lines.some((line) => line.includes("手順書の 3 章") || line.includes("保全中を外した")), false, lines.join("\n"));
  // 投稿の文書は読まない（文書が無くても書ける・要件 7.3）
  assert.deepEqual(
    world.ops.filter((entry) => entry.op === "get" && entry.path.startsWith("posts/")),
    []
  );
  assert.deepEqual(world.misuse, []);
});

test("U19 review（控えだけ・要件 7.5）: 通報の無い隠した投稿も、控えに 2 項目だけを書いて 0", async () => {
  const world = fakeReviewWorld({ docs: { [`moderationRecords/${POST}`]: showRecord() } });
  const { lines, exitCode } = await admin.cmdReview(world.deps, { postId: POST, result: "hold" });
  assert.equal(exitCode, 0, lines.join("\n"));
  assertReviewWrites(world, { paths: [`moderationRecords/${POST}`], result: "hold" });
  assert.ok(lines.includes("  通報: 0 件に書いた"), lines.join("\n"));
  assert.ok(lines.includes("  控え: 書いた"), lines.join("\n"));
  // 保全中を書いたので、戻す・消すを流さない行が出る
  assert.ok(lines.includes("保全中なので、戻す・消すは流さない（手順書の 3 章）"), lines.join("\n"));
  assert.deepEqual(world.misuse, []);
});

test("U19 review（両方）: 通報の全件と控えを、同じ batch・同じサーバーの時刻で書いて 0", async () => {
  const world = fakeReviewWorld({
    docs: { [`moderationRecords/${POST}`]: showRecord() },
    reports: [reviewReport("report-a"), reviewReport("report-b")],
  });
  const { lines, exitCode } = await admin.cmdReview(world.deps, { postId: POST, result: "no_violation" });
  assert.equal(exitCode, 0, lines.join("\n"));
  assertReviewWrites(world, {
    paths: ["reports/report-a", "reports/report-b", `moderationRecords/${POST}`],
    result: "no_violation",
  });
  assert.ok(lines.includes("  通報: 2 件に書いた"), lines.join("\n"));
  assert.ok(lines.includes("  控え: 書いた"), lines.join("\n"));
  assert.deepEqual(world.misuse, []);
});

test("U19 review（どちらも無い・断る側）: 通報も控えも無ければ、batch を作らずに 1（投稿の文書があっても書く所にしない）。対照は「通報だけ」「控えだけ」", async () => {
  const world = fakeReviewWorld({
    docs: { [`posts/${POST}`]: showPost() },
    reports: [reviewReport("report-other", { postId: reviewOtherPost() })],
  });
  const { lines, exitCode } = await admin.cmdReview(world.deps, { postId: POST, result: "violation" });
  assert.equal(exitCode, 1);
  assert.ok(lines.some((line) => line.includes("結果を書く所が無い")), lines.join("\n"));
  assertReviewWroteNothing(world);
  assert.deepEqual(world.misuse, []);
});

test("U19 review（読み込みの失敗）: 控えか通報が読めなければ投げ、何も書かない（片方を「無い」と読み替えて残りだけに書かない）", async () => {
  const injected = Object.assign(new Error("偽の失敗"), { code: "unavailable" });
  const cases = [
    ["控えの get", { getError: (path) => (path === `moderationRecords/${POST}` ? injected : undefined) }],
    ["通報の問い合わせ", { queryError: (collection) => (collection === "reports" ? injected : undefined) }],
  ];
  for (const [label, hooks] of cases) {
    const world = fakeReviewWorld({
      docs: { [`moderationRecords/${POST}`]: showRecord() },
      reports: [reviewReport("report-a")],
      hooks,
    });
    await assert.rejects(admin.cmdReview(world.deps, { postId: POST, result: "violation" }), (err) => err === injected, label);
    assertReviewWroteNothing(world);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U19 review（書き込みの失敗）: commit が失敗したら投げる（main が種類だけを出して 1。同じ 1 行をもう一度流せばよい）", async () => {
  const injected = Object.assign(new Error("偽の失敗"), { code: "aborted" });
  const world = fakeReviewWorld({ reports: [reviewReport("report-a")], hooks: { commitError: injected } });
  await assert.rejects(admin.cmdReview(world.deps, { postId: POST, result: "violation" }), (err) => err === injected);
  assert.deepEqual(world.misuse, []);
});

test("U19 review（結果の形・要件 7.2）: 3 種類のほかは、何も読まずに TypeError。対照は「通報だけ」", async () => {
  for (const result of ["pending", "HOLD", "", undefined, null]) {
    const world = fakeReviewWorld({ reports: [reviewReport("report-a")] });
    await assert.rejects(admin.cmdReview(world.deps, { postId: POST, result }), TypeError, String(result));
    assert.deepEqual(world.ops, [], String(result));
    assert.deepEqual(world.misuse, [], String(result));
  }
});

test("U19 review（保全中を外す・要件 7.4）: 書く前の今の結果が保全中でも断らずに書き、「保全中を外した」を出す（壊れた結果を保全中として扱う場合も）", async () => {
  const scenes = [
    ["控えの保全中", { docs: { [`moderationRecords/${POST}`]: showRecord({ reviewResult: "hold", reviewedAt: jstMidnightPlus(60) }) } }, "hold（保全中・2026-12-19 01:00（日本時間））"],
    [
      "作った後に書かれた、片方だけの結果（壊れた値）",
      { reports: [reviewReport("report-a", { reviewResult: "violation" }, jstMidnightPlus(0), jstMidnightPlus(10))] },
      "保全中として扱う（結果が食い違う・形が合わない記録がある）",
    ],
  ];
  for (const [label, seed, beforeText] of scenes) {
    const world = fakeReviewWorld(seed);
    const { lines, exitCode } = await admin.cmdReview(world.deps, { postId: POST, result: "no_violation" });
    assert.equal(exitCode, 0, label);
    assert.equal(reviewWritesOf(world).length, 1, label);
    assert.ok(lines.includes(`書く前の今の結果: ${beforeText}`), `${label}\n${lines.join("\n")}`);
    assert.ok(lines.includes("⚠️ 保全中を外した（書く前の今の結果が保全中だった）"), `${label}\n${lines.join("\n")}`);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U19 review（保全中を外す・対照）: 書く前が保全中でない・保全中に保全中を書く、では「保全中を外した」を出さない", async () => {
  const scenes = [
    ["違反 → 違反なし", showReviewedReport("violation", jstMidnightPlus(60)), "no_violation", "violation（違反・2026-12-19 01:00（日本時間））"],
    ["保全中 → 保全中", showReviewedReport("hold", jstMidnightPlus(60)), "hold", "hold（保全中・2026-12-19 01:00（日本時間））"],
    ["まだ無い → 違反", showReport(), "violation", "まだ無い"],
  ];
  for (const [label, report, result, beforeText] of scenes) {
    const world = fakeReviewWorld({ reports: [{ id: "report-a", ...report }] });
    const { lines, exitCode } = await admin.cmdReview(world.deps, { postId: POST, result });
    assert.equal(exitCode, 0, label);
    assert.ok(lines.includes(`書く前の今の結果: ${beforeText}`), `${label}\n${lines.join("\n")}`);
    assert.equal(lines.some((line) => line.includes("保全中を外した")), false, `${label}\n${lines.join("\n")}`);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U19 review（同じ結果をもう一度・2026-12-25 の決定）: もう同じ結果でも、通報の全件と控えを新しい日時で書き直す", async () => {
  const world = fakeReviewWorld({
    docs: { [`moderationRecords/${POST}`]: showRecord({ reviewResult: "violation", reviewedAt: jstMidnightPlus(60) }) },
    reports: [{ id: "report-a", ...showReviewedReport("violation", jstMidnightPlus(60)) }],
  });
  const { lines, exitCode } = await admin.cmdReview(world.deps, { postId: POST, result: "violation" });
  assert.equal(exitCode, 0, lines.join("\n"));
  assertReviewWrites(world, { paths: ["reports/report-a", `moderationRecords/${POST}`], result: "violation" });
  assert.deepEqual(world.misuse, []);
});

test("U19 review（形は見ない・2026-12-25 の決定）: 控えの持ち主の形が合わない・戻した後（restoredAt あり）の控えにも書く", async () => {
  const world = fakeReviewWorld({
    docs: {
      [`posts/${POST}`]: showPost({ userId: "bbbbbbbbbbbbbbbbbbbbbbbbbbbb" }),
      [`moderationRecords/${POST}`]: showRecord({ ownerId: "形 が/合わない", restoredAt: jstMidnightPlus(90), photos: "壊れた一覧" }),
    },
    reports: [reviewReport("report-a")],
  });
  const { lines, exitCode } = await admin.cmdReview(world.deps, { postId: POST, result: "violation" });
  assert.equal(exitCode, 0, lines.join("\n"));
  assertReviewWrites(world, { paths: ["reports/report-a", `moderationRecords/${POST}`], result: "violation" });
  assert.deepEqual(world.misuse, []);
});

test("U19 review: コマンドの表の review は cmdReview", () => {
  assert.equal(admin.COMMANDS.review, admin.cmdReview);
});

/**
 * U21 の review の場面の世界。通報（書いた人・書かれた投稿者・知らない項目）と控え（持ち主・知らない項目・写真の置き場所）に
 * 目印を入れる。控えには保全中の結果がある（書く前の今の結果と「保全中を外した」の行も出る回にするため）。
 *   - review: そのまま書く
 *   - reviewGetError: 控えの get が目印入りのエラーで失敗する
 *   - reviewQueryError: 通報の問い合わせが目印入りのエラーで失敗する
 *   - reviewCommitError: commit が目印入りのエラーで失敗する
 * @param {"review"|"reviewGetError"|"reviewQueryError"|"reviewCommitError"} kind
 */
function markerReviewWorld(kind) {
  const record = {
    ...showRecord({
      ownerId: MARKERS.displayName,
      photos: [{ path: `posts/${UID}/public/${MARKERS.caption}.jpg`, state: "moved" }, { path: MARKERS.photoUrl, state: "planned" }],
      reviewResult: "hold",
      reviewedAt: jstMidnightPlus(30),
    }),
    caption: MARKERS.caption,
    [MARKERS.city]: MARKERS.landmark,
  };
  const reports = [
    reviewReport(`marker-${MARKERS.token}`, {
      reporterId: MARKERS.displayName,
      reportedUserId: MARKERS.email,
      details: MARKERS.caption,
      photoUrl: MARKERS.photoUrl,
    }),
  ];
  const hooks = {};
  if (kind === "reviewGetError") hooks.getError = (path) => (path === `moderationRecords/${POST}` ? markerError() : undefined);
  if (kind === "reviewQueryError") hooks.queryError = () => markerError();
  if (kind === "reviewCommitError") hooks.commitError = markerError();
  const world = fakeReviewWorld({ docs: { [`moderationRecords/${POST}`]: record }, reports, hooks });
  return {
    deps: world.deps,
    reads: () => world.ops.filter((entry) => entry.op === "get" || entry.op === "query").length,
  };
}

// MARK: - U19 pending（作業 7.2・design.md「post-admin」の「pending の細部」・要件 7.7, 7.8）
//
// 偽の世界（fakePendingWorld）は、控えの全件の get・通報の select の get・投稿の文書の get だけを持つ。
// ほかの口（書く口・where・orderBy・limit・select なしの通報の get・写真・Auth・serverTimestamp・deleteField）は、
// 呼ばれたら misuse に名前を残して投げる（どの試験でも misuse が空であることを見る＝書く口を 1 回も呼ばない）。
// 偽の select は、選んだ項目だけを本当に残す（select に足し忘れた項目を読んでも緑にならないため）。
// ⚠️ 試験は、決まった行の有無・行どうしの前後・読む口の順を見る。出力の行を丸ごと一致で固定しない。
// ⚠️ 偽物と種はどれも関数の宣言にする（上の U21_SCENES から呼ばれるため）。

/** pending が通報から読む 4 項目（道具の PENDING_REPORT_FIELDS と別に、試験の側で書く） */
function pendingReportFields() {
  return ["postId", "reason", "reviewResult", "reviewedAt"];
}

/** 作り物の投稿 ID（letter は 16 進の 1 文字。アプリの投稿 ID と同じ 36 文字の UUID の形） */
function pendingId(letter) {
  return `${letter.repeat(8)}-${letter.repeat(4)}-4${letter.repeat(3)}-8${letter.repeat(3)}-${letter.repeat(12)}`;
}

/**
 * pending の偽の世界。
 *   - records: [{ id, data }]（moderationRecords の全件。get はこの順で答える）
 *   - reports: [{ id, data, createTime, updateTime }]（reports の全件。select の get は、選んだ項目だけを残して答える）
 *   - posts: { <id>: 中身 }（posts の doc().get() はここから答える）
 *   - hooks: recordsError・reportsError（どちらも投げるエラー）・postGetError(id)（undefined なら差し込まない）
 * ops には、読む口を呼んだ順に { op, … } を残す。
 */
function fakePendingWorld({ records = [], reports = [], posts = {}, hooks = {} } = {}) {
  const ops = [];
  const misuse = [];
  const refuse =
    (name) =>
    (..._args) => {
      misuse.push(name);
      throw new Error(`偽の世界: ${name} は pending では呼ばない口`);
    };
  /** どの集まりにも共通の、呼ばれてはいけない口 */
  const refusedQuery = (collection) => ({
    where: refuse(`${collection}.where`),
    orderBy: refuse(`${collection}.orderBy`),
    limit: refuse(`${collection}.limit`),
    count: refuse(`${collection}.count`),
    add: refuse(`${collection}.add`),
  });
  const writeRefused = (path) => ({
    set: refuse(`${path}.set`),
    update: refuse(`${path}.update`),
    create: refuse(`${path}.create`),
    delete: refuse(`${path}.delete`),
  });
  const db = {
    collection(collection) {
      if (collection === "moderationRecords") {
        return {
          ...refusedQuery(collection),
          select: refuse("moderationRecords.select"),
          doc: refuse("moderationRecords.doc"),
          async get() {
            ops.push({ op: "records" });
            if (hooks.recordsError !== undefined) throw hooks.recordsError;
            return { docs: records.map(({ id, data }) => ({ id, data: () => data })) };
          },
        };
      }
      if (collection === "reports") {
        return {
          ...refusedQuery(collection),
          doc: refuse("reports.doc"),
          get: refuse("reports.get（select なし）"),
          select(...fields) {
            return {
              ...refusedQuery("reports.select"),
              async get() {
                ops.push({ op: "reports", fields });
                if (hooks.reportsError !== undefined) throw hooks.reportsError;
                return {
                  docs: reports.map((item) => ({
                    id: item.id,
                    // 選んだ項目のうち、文書にあるものだけを残す（本物の select と同じく、無い項目は欄ごと無い）
                    data: () => Object.fromEntries(fields.filter((f) => Object.hasOwn(item.data, f)).map((f) => [f, item.data[f]])),
                    createTime: item.createTime,
                    updateTime: item.updateTime,
                  })),
                };
              },
            };
          },
        };
      }
      if (collection === "posts") {
        return {
          ...refusedQuery(collection),
          select: refuse("posts.select"),
          get: refuse("posts.get（全件）"),
          doc(id) {
            const path = `posts/${id}`;
            return {
              path,
              async get() {
                ops.push({ op: "get", path });
                const error = hooks.postGetError ? hooks.postGetError(id) : undefined;
                if (error !== undefined) throw error;
                const exists = Object.hasOwn(posts, id);
                return { exists, data: () => (exists ? posts[id] : undefined) };
              },
              ...writeRefused(path),
            };
          },
        };
      }
      return refuse(`collection(${collection})`)();
    },
    doc: refuse("db.doc"),
    batch: refuse("batch"),
    runTransaction: refuse("runTransaction"),
    getAll: refuse("getAll"),
  };
  const deps = {
    db,
    auth: { getUser: refuse("getUser"), updateUser: refuse("updateUser") },
    photos: {
      stat: refuse("photos.stat"),
      list: refuse("photos.list"),
      copy: refuse("photos.copy"),
      remove: refuse("photos.remove"),
    },
    projectId: "demo-pending",
    bucketName: "demo-pending.appspot.com",
    nowMs: showNowMs,
    serverTimestamp: refuse("serverTimestamp"),
    deleteField: refuse("deleteField"),
  };
  return { deps, ops, misuse };
}

/** 通報 1 件の偽物（pending 用。置き場所の ID つき）。中身と時刻は show の偽物と同じ形 */
function pendingReport(id, overrides = {}, createTime = jstMidnightPlus(0), updateTime = createTime) {
  return { id, ...showReport(overrides, createTime, updateTime) };
}

/** 作った後に結果の 2 項目を書いた通報の偽物（更新時刻は作成時刻の 1 時間後＝reviewedAt と同じ時刻） */
function pendingReviewedReport(id, postId, result) {
  return pendingReport(id, { postId, reviewResult: result, reviewedAt: jstMidnightPlus(60) }, jstMidnightPlus(0), jstMidnightPlus(60));
}

/** 控えの偽物（pending 用。投稿 ID と隠した日時を変える） */
function pendingRecord(postId, hiddenAt, overrides = {}) {
  return { id: postId, data: showRecord({ postId, hiddenAt, ...overrides }) };
}

/** cmdPending を偽の世界で流す（試験は、misuse が空であることも一緒に見る） */
async function runPending(world) {
  return admin.cmdPending(world.deps, { command: "pending" });
}

/** 行の位置（無ければ AssertionError） */
function indexOfLine(lines, line) {
  const index = lines.indexOf(line);
  assert.notEqual(index, -1, `次の行が無い: ${line}\n---\n${lines.join("\n")}`);
  return index;
}

/** 隠している投稿の行（道具の書き方と別に、試験の側で組み立てる） */
function pendingRecordRow(id, { state = "隠している", hiddenAt, latest = "まだ無い", post }) {
  return `  - ${id}・${state}・隠した日時: ${hiddenAt}・今の結果: ${latest}・投稿の文書: ${post}`;
}

/** 結果の無い通報の行 */
function pendingReportRow(postId, reason, deadline) {
  return `  - ${postId}・${reason}・期限: ${deadline}`;
}

test("U19 pending（偽物の陽性対照）: 偽の select は選んだ項目だけを残し、書く口・where・select なしの通報の get は misuse に残して投げる", async () => {
  const world = fakePendingWorld({ reports: [pendingReport("r1", { reviewResult: "hold" })] });
  const { db } = world.deps;
  const [doc] = (await db.collection("reports").select("postId", "reviewResult").get()).docs;
  assert.deepEqual(doc.data(), { postId: POST, reviewResult: "hold" });
  await assert.rejects(async () => db.collection("reports").get());
  await assert.rejects(async () => db.collection("reports").where("postId", "==", POST));
  await assert.rejects(async () => db.collection("posts").doc(POST).update({}));
  await assert.rejects(async () => db.batch());
  await assert.rejects(async () => world.deps.auth.getUser(UID));
  assert.deepEqual(world.misuse, ["reports.get（select なし）", "reports.where", `posts/${POST}.update`, "batch", "getUser"]);
});

test("U19 pending（どちらも無い）: 控えも通報も無ければ、どの数も 0 件と出して 0。読むのは控えの全件と通報の select だけ", async () => {
  const world = fakePendingWorld();
  const { lines, exitCode } = await runPending(world);
  assert.equal(exitCode, 0, lines.join("\n"));
  indexOfLine(lines, "隠している投稿（控えが残っているもの）: 0 件");
  indexOfLine(lines, "結果の無い通報: 0 件（期限の早い順）");
  indexOfLine(lines, "投稿 ID が無い・形が合わない通報（結果の無いもの）: 0 件");
  assert.ok(lines.some((line) => line.startsWith("作った後に書き換えられた通報: 0 件")), lines.join("\n"));
  // 並べたものが無ければ、コンソールの案内と 1 件ずつの案内は出さない
  assert.equal(lines.some((line) => line.includes("手順書の 7 章")), false);
  assert.equal(lines.some((line) => line.startsWith("1 件ずつ見る")), false);
  assert.deepEqual(world.ops, [{ op: "records" }, { op: "reports", fields: pendingReportFields() }]);
  assert.deepEqual(world.misuse, []);
});

test("U19 pending（控えだけ・要件 7.7）: 隠している投稿の全部を、投稿 ID・隠した日時・今の結果・投稿の文書の有無・private のままか・後始末とともに並べる", async () => {
  const [A, B, C, D, E] = ["a", "b", "c", "d", "e"].map(pendingId);
  const world = fakePendingWorld({
    records: [
      pendingRecord(A, jstMidnightPlus(10)),
      pendingRecord(B, jstMidnightPlus(20)),
      pendingRecord(C, jstMidnightPlus(30)),
      pendingRecord(D, jstMidnightPlus(40)),
      pendingRecord(E, jstMidnightPlus(50), { restoredAt: jstMidnightPlus(55) }),
    ],
    posts: {
      [A]: showPost({ visibility: "private" }),
      [B]: showPost({ visibility: "public" }),
      [C]: omitKey(showPost(), "visibility"),
      // D は投稿の文書が無い
      [E]: showPost({ visibility: "public" }),
    },
  });
  const { lines, exitCode } = await runPending(world);
  assert.equal(exitCode, 0, lines.join("\n"));
  indexOfLine(lines, "隠している投稿（控えが残っているもの）: 5 件");
  indexOfLine(lines, pendingRecordRow(A, { hiddenAt: "2026-12-19 00:10（日本時間）", post: "あり（公開範囲: private のまま）" }));
  indexOfLine(
    lines,
    pendingRecordRow(B, { hiddenAt: "2026-12-19 00:20（日本時間）", post: "あり（⚠️ 公開範囲が private でない。hide を流し直す）" })
  );
  // 欄が無い古い投稿は、アプリが public と読むので private でない
  indexOfLine(
    lines,
    pendingRecordRow(C, { hiddenAt: "2026-12-19 00:30（日本時間）", post: "あり（⚠️ 公開範囲が private でない。hide を流し直す）" })
  );
  indexOfLine(lines, pendingRecordRow(D, { hiddenAt: "2026-12-19 00:40（日本時間）", post: "無い" }));
  // 戻した後は、private でないのが正しい（⚠️ を出さない）。後始末が残っていることを出す
  indexOfLine(
    lines,
    pendingRecordRow(E, {
      state: "戻した（後始末が残っている・戻した日時: 2026-12-19 00:55（日本時間））",
      hiddenAt: "2026-12-19 00:50（日本時間）",
      post: "あり",
    })
  );
  indexOfLine(lines, "結果の無い通報: 0 件（期限の早い順）");
  indexOfLine(lines, "1 件ずつ見る（<postId> に上の投稿 ID を入れる）: node scripts/post-admin.js show <postId>");
  // 投稿の文書は控えごとに get で読む（並べた順）。通報は select だけ
  assert.deepEqual(world.ops, [
    { op: "records" },
    { op: "reports", fields: pendingReportFields() },
    ...[A, B, C, D, E].map((id) => ({ op: "get", path: `posts/${id}` })),
  ]);
  assert.deepEqual(world.misuse, []);
});

test("U19 pending（F1 の表示・控えの restoredAt が時刻として読めない）: 状態を「戻した」と出さず、隠しているか分からないと出す。投稿が private でなくても hide を案内しない（hide はこの形で断るため）", async () => {
  const [A, B] = ["a", "b"].map(pendingId);
  const state = `隠しているか分からない（${RESTORED_AT_PROBLEM}）`;
  for (const [label, restoredAt] of BAD_RESTORED_AT_CASES) {
    const world = fakePendingWorld({
      records: [pendingRecord(A, jstMidnightPlus(10), { restoredAt }), pendingRecord(B, jstMidnightPlus(20), { restoredAt })],
      // A は投稿の文書があって private でない・B は文書が無い
      posts: { [A]: showPost({ visibility: "public" }) },
    });
    const { lines, exitCode } = await runPending(world);
    const text = `${label}\n${lines.join("\n")}`;
    assert.equal(exitCode, 0, text);
    indexOfLine(lines, pendingRecordRow(A, { state, hiddenAt: "2026-12-19 00:10（日本時間）", post: "あり" }));
    indexOfLine(lines, pendingRecordRow(B, { state, hiddenAt: "2026-12-19 00:20（日本時間）", post: "無い" }));
    assert.equal(lines.some((line) => line.includes("戻した（後始末が残っている")), false, text);
    assert.equal(lines.some((line) => line.includes("hide を流し直す")), false, text);
    assert.deepEqual(world.misuse, [], label);
  }
});

test("U19 pending（隠している投稿の並び）: 隠した日時の古い順。読めない日時は先頭、同じ日時は投稿 ID の順（控えの読んだ順によらない）", async () => {
  const [A, B, C, D] = ["a", "b", "c", "d"].map(pendingId);
  const seeds = [
    pendingRecord(D, jstMidnightPlus(5)),
    pendingRecord(C, jstMidnightPlus(30)),
    pendingRecord(B, { seconds: 1, nanoseconds: 0 }),
    pendingRecord(A, jstMidnightPlus(30)),
  ];
  for (const records of [seeds, [...seeds].reverse()]) {
    const world = fakePendingWorld({ records });
    const { lines } = await runPending(world);
    const order = [B, D, A, C].map((id) => lines.findIndex((line) => line.startsWith(`  - ${id}・`)));
    assert.ok(order.every((index) => index !== -1), lines.join("\n"));
    assert.deepEqual([...order].sort((x, y) => x - y), order, lines.join("\n"));
    // 読めない日時は「（形が合わない）」と出す
    assert.ok(lines[order[0]].includes("隠した日時: （形が合わない）"), lines[order[0]]);
    assert.deepEqual(world.misuse, []);
  }
});

test("U19 pending（両方・今の結果）: 隠している投稿の今の結果は、その投稿の通報と控えから、結果の数え方で決める", async () => {
  const [A, B, C, D] = ["a", "b", "c", "d"].map(pendingId);
  const world = fakePendingWorld({
    records: [
      // A: 控えに保全中
      pendingRecord(A, jstMidnightPlus(10), { reviewResult: "hold", reviewedAt: jstMidnightPlus(20) }),
      // B: 通報に、作った後に書いた結果
      pendingRecord(B, jstMidnightPlus(20)),
      // C: 通報に 2 項目があるが、作ったまま（数えない）
      pendingRecord(C, jstMidnightPlus(30)),
      // D: 別の投稿の通報の結果は数えない
      pendingRecord(D, jstMidnightPlus(40)),
    ],
    reports: [
      pendingReviewedReport("r-b", B, "violation"),
      pendingReport("r-c", { postId: C, reviewResult: "no_violation", reviewedAt: jstMidnightPlus(60) }),
      pendingReviewedReport("r-other", pendingId("f"), "no_violation"),
    ],
    posts: { [A]: showPost({ visibility: "private" }), [B]: showPost({ visibility: "private" }) },
  });
  const { lines, exitCode } = await runPending(world);
  assert.equal(exitCode, 0, lines.join("\n"));
  const rowOf = (id) => lines.find((line) => line.startsWith(`  - ${id}・隠している・`)) ?? "";
  assert.ok(rowOf(A).includes("・今の結果: hold（保全中・2026-12-19 00:20（日本時間））・"), rowOf(A));
  assert.ok(rowOf(B).includes("・今の結果: violation（違反・2026-12-19 01:00（日本時間））・"), rowOf(B));
  assert.ok(rowOf(C).includes("・今の結果: まだ無い・"), rowOf(C));
  assert.ok(rowOf(D).includes("・今の結果: まだ無い・"), rowOf(D));
  // C の通報は、作った後に書かれていないので、結果の無い通報にも出る（結果の数え方と同じ）
  indexOfLine(lines, pendingReportRow(C, "スパム・迷惑行為", "2026-12-20 00:00（日本時間）・残り 21 時間 0 分"));
  assert.equal(lines.some((line) => line.startsWith(`  - ${B}・スパム`)), false, lines.join("\n"));
  assert.deepEqual(world.misuse, []);
});

test("U19 pending（両方・保全中が壊れた値）: 控えの結果が壊れていれば、保全中として扱うと出す", async () => {
  const A = pendingId("a");
  const world = fakePendingWorld({
    records: [pendingRecord(A, jstMidnightPlus(10), { reviewResult: "ok", reviewedAt: jstMidnightPlus(20) })],
    posts: { [A]: showPost({ visibility: "private" }) },
  });
  const { lines } = await runPending(world);
  assert.ok(
    lines.some((line) => line.includes("・今の結果: 保全中として扱う（結果が食い違う・形が合わない記録がある）・")),
    lines.join("\n")
  );
  assert.deepEqual(world.misuse, []);
});

test("U19 pending（通報だけ・要件 7.8）: 結果の無い通報を、投稿 ID・理由・期限までの残りとともに、期限の早い順に 1 件 1 行で並べる", async () => {
  const [A, B, C, D, E, F] = ["a", "b", "c", "d", "e", "f"].map(pendingId);
  const reports = [
    pendingReport("r-a", { postId: A, reason: "other" }, jstMidnightPlus(30)),
    pendingReport("r-b", { postId: B, reason: "spam" }, jstMidnightPlus(10)),
    // 受け付けた時刻が読めない → もう過ぎた扱いで先頭
    pendingReport("r-c", { postId: C, reason: "harassment" }, { seconds: 1, nanoseconds: 0 }),
    // 結果のある通報（作った後に書いた）は並べない
    pendingReviewedReport("r-d", D, "violation"),
    // 期限を過ぎた通報（12/18 の 01:00 に受け付け → 12/19 の 01:00 が期限・今は 03:00）
    pendingReport("r-e", { postId: E, reason: "copyright" }, jstMidnightPlus(-23 * 60)),
    // 作った後に書いた結果が壊れている → 結果の無い側（Core の hasReviewResult と同じ）
    pendingReport("r-f", { postId: F, reason: "inappropriate", reviewResult: "ok", reviewedAt: jstMidnightPlus(60) }, jstMidnightPlus(20), jstMidnightPlus(60)),
    // 同じ投稿への 2 件目（1 件 1 行。投稿ごとにまとめない）
    pendingReport("r-a2", { postId: A, reason: "spam" }, jstMidnightPlus(40)),
  ];
  const world = fakePendingWorld({ reports });
  const { lines, exitCode } = await runPending(world);
  assert.equal(exitCode, 0, lines.join("\n"));
  indexOfLine(lines, "結果の無い通報: 6 件（期限の早い順）");
  const rows = [
    pendingReportRow(C, "嫌がらせ・誹謗中傷", "受け付けた時刻が読めないので、もう過ぎたものとして扱う"),
    pendingReportRow(E, "著作権侵害", "2026-12-19 01:00（日本時間）・2 時間 0 分過ぎた"),
    pendingReportRow(B, "スパム・迷惑行為", "2026-12-20 00:10（日本時間）・残り 21 時間 10 分"),
    pendingReportRow(F, "不適切なコンテンツ", "2026-12-20 00:20（日本時間）・残り 21 時間 20 分"),
    pendingReportRow(A, "その他", "2026-12-20 00:30（日本時間）・残り 21 時間 30 分"),
    pendingReportRow(A, "スパム・迷惑行為", "2026-12-20 00:40（日本時間）・残り 21 時間 40 分"),
  ];
  const order = rows.map((row) => indexOfLine(lines, row));
  assert.deepEqual([...order].sort((x, y) => x - y), order, lines.join("\n"));
  assert.equal(lines.some((line) => line.startsWith(`  - ${D}・`)), false, lines.join("\n"));
  indexOfLine(lines, "隠している投稿（控えが残っているもの）: 0 件");
  // 通報は select だけで読み、投稿の文書は読まない（控えが無いので）
  assert.deepEqual(world.ops, [{ op: "records" }, { op: "reports", fields: pendingReportFields() }]);
  assert.deepEqual(world.misuse, []);
});

test("U19 pending（通報の並び・同じ期限）: 期限が同じなら投稿 ID の順（通報の読んだ順によらない）", async () => {
  const [A, B] = ["a", "b"].map(pendingId);
  const seeds = [pendingReport("r-b", { postId: B }, jstMidnightPlus(10)), pendingReport("r-a", { postId: A }, jstMidnightPlus(10))];
  for (const reports of [seeds, [...seeds].reverse()]) {
    const world = fakePendingWorld({ reports });
    const { lines } = await runPending(world);
    const deadline = "2026-12-20 00:10（日本時間）・残り 21 時間 10 分";
    assert.ok(
      indexOfLine(lines, pendingReportRow(A, "スパム・迷惑行為", deadline)) <
        indexOfLine(lines, pendingReportRow(B, "スパム・迷惑行為", deadline)),
      lines.join("\n")
    );
    assert.deepEqual(world.misuse, []);
  }
});

test("U19 pending（作ったままの 2 項目）: 作った後に書かれていない結果は数えず、結果の無い通報に並べる（対照: 作った後に書けば並べない）", async () => {
  const A = pendingId("a");
  const data = { postId: A, reviewResult: "no_violation", reviewedAt: jstMidnightPlus(60) };
  const row = pendingReportRow(A, "スパム・迷惑行為", "2026-12-20 00:00（日本時間）・残り 21 時間 0 分");
  const asCreated = fakePendingWorld({ reports: [pendingReport("r-a", data)] });
  indexOfLine((await runPending(asCreated)).lines, row);
  const written = fakePendingWorld({ reports: [pendingReport("r-a", data, jstMidnightPlus(0), jstMidnightPlus(60))] });
  const writtenLines = (await runPending(written)).lines;
  assert.equal(writtenLines.includes(row), false, writtenLines.join("\n"));
  indexOfLine(writtenLines, "結果の無い通報: 0 件（期限の早い順）");
  assert.deepEqual([...asCreated.misuse, ...written.misuse], []);
});

test("U19 pending（投稿 ID の無い通報・2026-12-25 の決定）: 投稿 ID が無い・形が合わない通報は、結果の無いものだけを件数で出し、行には出さない", async () => {
  const A = pendingId("a");
  const malformed = [
    pendingReport("r-1", { postId: undefined }),
    pendingReport("r-2", { postId: 7 }),
    pendingReport("r-3", { postId: "posts/zzzz" }),
    pendingReport("r-4", { postId: "-zzzz" }),
    pendingReport("r-5", { postId: "z".repeat(129) }),
  ];
  // 結果のある、形の合わない通報（コンソールで手で書いた後）は数えない
  const handWritten = pendingReport("r-6", { postId: "x.y", reviewResult: "violation", reviewedAt: jstMidnightPlus(60) }, jstMidnightPlus(0), jstMidnightPlus(60));
  const world = fakePendingWorld({ reports: [...malformed, handWritten, pendingReport("r-ok", { postId: A })] });
  const { lines, exitCode } = await runPending(world);
  assert.equal(exitCode, 0, lines.join("\n"));
  indexOfLine(lines, "投稿 ID が無い・形が合わない通報（結果の無いもの）: 5 件");
  indexOfLine(lines, "  コンソールで確かめて、結果の 2 項目を手で書く（手順書の 7 章）");
  // 行に出すのは、形の合う 1 件だけ
  indexOfLine(lines, "結果の無い通報: 1 件（期限の早い順）");
  assert.equal(lines.filter((line) => line.startsWith("  - ")).length, 1, lines.join("\n"));
  for (const value of ["posts/zzzz", "-zzzz", "x.y", "z".repeat(129)]) {
    assert.equal(lines.some((line) => line.includes(value)), false, value);
  }
  assert.deepEqual(world.misuse, []);
});

test("U19 pending（隠している投稿の投稿 ID の形）: 引数として渡せない形の控えの ID は「（形が合わない）」と出し、件数には数える", async () => {
  const world = fakePendingWorld({ records: [pendingRecord("-zzzz", jstMidnightPlus(10)), pendingRecord(pendingId("a"), jstMidnightPlus(20))] });
  const { lines } = await runPending(world);
  indexOfLine(lines, "隠している投稿（控えが残っているもの）: 2 件");
  assert.ok(lines.some((line) => line.startsWith("  - （形が合わない）・隠している・")), lines.join("\n"));
  assert.equal(lines.some((line) => line.includes("-zzzz")), false, lines.join("\n"));
  assert.deepEqual(world.misuse, []);
});

test("U19 pending（要確認 10）: 作った後に書き換えられた通報を、全部の通報から数える（形の合わない通報も。作ったまま・時刻が読めないものは数えない）", async () => {
  const A = pendingId("a");
  const later = (id, postId) => pendingReport(id, { postId }, jstMidnightPlus(0), jstMidnightPlus(1));
  const reports = [
    later("w-1", A),
    later("w-2", "x.y"),
    pendingReviewedReport("w-3", A, "violation"),
    pendingReport("n-1", { postId: A }),
    pendingReport("n-2", { postId: A }, jstMidnightPlus(10), jstMidnightPlus(5)),
    pendingReport("n-3", { postId: A }, { seconds: 1, nanoseconds: 0 }, jstMidnightPlus(5)),
    pendingReport("n-4", { postId: A }, jstMidnightPlus(0), undefined),
  ];
  const world = fakePendingWorld({ reports });
  const { lines } = await runPending(world);
  assert.ok(
    lines.includes(
      "作った後に書き換えられた通報: 3 件（全部の通報のうち。review で結果を書いた通報も入る。最初の review の前は 0 のはず）"
    ),
    lines.join("\n")
  );
  // 対照: 書き換えられた通報を外すと 0 件
  const quiet = fakePendingWorld({ reports: reports.filter((report) => report.id.startsWith("n-")) });
  assert.ok((await runPending(quiet)).lines.some((line) => line.startsWith("作った後に書き換えられた通報: 0 件")));
  assert.deepEqual([...world.misuse, ...quiet.misuse], []);
});

test("U19 pending（読み込みの失敗・要件 5.6）: 控え・通報・投稿の文書のどれが読めなくても投げ、main は種類だけを出して 1（0 件と出さない）", async (t) => {
  const A = pendingId("a");
  const seed = { records: [pendingRecord(A, jstMidnightPlus(10))], reports: [pendingReport("r-a", { postId: A })], posts: {} };
  const failures = [
    ["控え", { recordsError: codedError("unavailable") }],
    ["通報", { reportsError: codedError("unavailable") }],
    ["投稿の文書", { postGetError: (id) => (id === A ? codedError("unavailable") : undefined) }],
  ];
  for (const [label, hooks] of failures) {
    const thrown = fakePendingWorld({ ...seed, hooks });
    await assert.rejects(runPending(thrown), label);
    const world = fakePendingWorld({ ...seed, hooks });
    const { exitCode, out, err } = await runMain(t, ["pending"], { env: {}, loadDeps: () => world.deps });
    assert.equal(exitCode, 1, label);
    assert.deepEqual(err, ["❌ 失敗しました: unavailable"], label);
    // 接続先の行のほかは何も出さない（0 件・「無い」の行を出さない）
    assert.deepEqual(out, ["🔌 接続先 Firebase プロジェクト: soramoyou-ios"], label);
    assert.deepEqual([...thrown.misuse, ...world.misuse], [], label);
  }
  // 対照: 失敗が無ければ 0 で、1 件ずつの行を出す
  const world = fakePendingWorld(seed);
  const { exitCode, out } = await runMain(t, ["pending"], { env: {}, loadDeps: () => world.deps });
  assert.equal(exitCode, 0);
  assert.ok(out.includes("隠している投稿（控えが残っているもの）: 1 件"), out.join("\n"));
});

test("U19 pending: コマンドの表の pending は cmdPending", () => {
  assert.equal(admin.COMMANDS.pending, admin.cmdPending);
});

/**
 * U21 の pending の場面の世界。控え（持ち主・写真の置き場所・知らない項目）・投稿（目印入りの投稿の文書）・
 * 通報（理由・通報した人・された人・知らない項目・形の合わない投稿 ID）に目印を入れる。
 *   - pending: そのまま並べる
 *   - pendingRecordsError・pendingReportsError・pendingPostError: それぞれの読み込みが目印入りのエラーで失敗する
 * @param {"pending"|"pendingRecordsError"|"pendingReportsError"|"pendingPostError"} kind
 */
function markerPendingWorld(kind) {
  const A = pendingId("a");
  // "b" の投稿 ID は目印の鍵（MARKER_TOKEN）と同じ文字になるので使わない（出してよい投稿 ID が目印として見つかるため）
  const B = pendingId("c");
  const records = [
    {
      id: A,
      data: {
        ...showRecord({
          postId: A,
          ownerId: MARKERS.displayName,
          photos: [{ path: `posts/${UID}/public/${MARKERS.caption}.jpg`, state: "moved" }, { path: MARKERS.photoUrl, state: "planned" }],
          reviewResult: MARKERS.caption,
          reviewedAt: jstMidnightPlus(20),
        }),
        caption: MARKERS.caption,
        [MARKERS.city]: MARKERS.landmark,
      },
    },
    // 引数として渡せない形の控えの ID（目印のメールアドレス）
    { id: MARKERS.email, data: showRecord({ postId: MARKERS.email, hiddenAt: jstMidnightPlus(30) }) },
  ];
  const reportOf = (id, overrides) =>
    pendingReport(id, { reporterId: MARKERS.displayName, reportedUserId: MARKERS.email, details: MARKERS.caption, photoUrl: MARKERS.photoUrl, ...overrides });
  const reports = [
    reportOf("m-1", { postId: A, reason: MARKERS.caption }),
    reportOf("m-2", { postId: B, reason: MARKERS.landmark, reviewResult: MARKERS.bio, reviewedAt: jstMidnightPlus(60) }),
    reportOf("m-3", { postId: MARKERS.email }),
    reportOf("m-4", { postId: MARKERS.photoUrl, reason: "spam" }),
  ];
  const hooks = {};
  if (kind === "pendingRecordsError") hooks.recordsError = markerError();
  if (kind === "pendingReportsError") hooks.reportsError = markerError();
  if (kind === "pendingPostError") hooks.postGetError = () => markerError();
  const world = fakePendingWorld({ records, reports, posts: { [A]: markerPostData({ visibility: "private" }) }, hooks });
  return { deps: world.deps, reads: () => world.ops.length };
}

// MARK: - 柵の確かめ（このファイルの先頭の止め）

test("このファイルの中で、firebase-admin などを 1 度も読もうとしていない", () => {
  assert.deepEqual(forbiddenLoads, []);
});
