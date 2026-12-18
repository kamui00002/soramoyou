//
// post-admin.js の単体テスト（node:test・firebase-admin 非依存・本番に触れない）☁️⭐️
// spec: .kiro/specs/post-moderation/（tasks.md の 3.1・3.2・3.3・3.4・design.md の「post-admin」「Error Handling」「断る試験と、断らない対照」
//       の U12・U13、「Testing Strategy」の U8・U21、「写真 1 枚の移し方・戻し方」の状態の表と U9 の残り・E3、
//       「post-admin」の readAccountState・recountPosts と E7 の単体の分）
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
const U21_SCENES = [];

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

// MARK: - 柵の確かめ（このファイルの先頭の止め）

test("このファイルの中で、firebase-admin などを 1 度も読もうとしていない", () => {
  assert.deepEqual(forbiddenLoads, []);
});
