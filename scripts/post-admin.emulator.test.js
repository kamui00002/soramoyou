//
// 通報された投稿にすぐ対応する道具（scripts/post-admin.js）の段 0: 設計の前提を、エミュレーターで実測する ⭐️☁️
// spec: .kiro/specs/post-moderation/（tasks.md の 1.1〜1.4・design.md の「エミュレーター」「写真 1 枚の移し方・戻し方」「要確認」）
//
// 実行（functions/ の npm run test:emulator に登録。--project demo-soramoyou-security で起きる）。単体ならリポジトリの根で:
//   JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home" PATH="$JAVA_HOME/bin:$PATH" \
//     firebase emulators:exec --only firestore,storage --project demo-soramoyou-security \
//     "NODE_PATH=functions/node_modules node --test --test-concurrency=1 scripts/post-admin.emulator.test.js"
//
// ■ 何を確かめるか（テスト名の頭の番号は tasks.md の小見出し）
//   1.1 柵: 宛先がループバックでない・プロジェクトが demo- で始まらないと、firebase-admin を読む前に止まる。
//       対照: 正しい宛先とプロジェクトなら通る
//   1.2 E1（要確認 1）: 運営だけの写真の場所（moderation/）と控え（moderationRecords）を、本人・他人・未ログインが
//       読めない・書けない・一覧できない。
//       対照: 公開の写真と投稿は読める／本人は自分の非公開を読める・他人は読めない／本人は自分の場所へ書ける
//       （「読めない」だけだと、ルールが載っていない・uid が通っていない、でも緑になるため）
//   1.3 E2 の土台（要確認 2）: 写真 1 枚を運営だけの場所へ写して元を消し、また元の場所へ戻す（今の形と古い形）。
//       写した先に鍵が無い・前の URL で読めない（今の形の公開は 404・古い形は 403）・戻すと同じ URL で読め、属性と中身が前と同じ
//   1.4 要確認 8: 無い文書への update() の code と、文書が作られないこと
//   3.3 E2 の本体: 道具の手順（post-admin.js の holdPhoto・restorePhoto）で、写真 1 枚を移して戻す。
//       投稿の文書から collectPhotos で組を作るところから始める（今の形と、URL しか書かれていない古い形）。
//       移すと前の URL で読めない・先に鍵が無い、戻すと同じ URL で読め、属性と中身が前と同じ。
//       もう一度流しても同じ答えで、何も変えない。先（運営だけの場所）を消すのは後始末（作業 6.2）なので、ここでは見ない
//   3.4 E7: 道具の数え直し（post-admin.js の recountPosts）で、users に全部・publicProfiles に公開だけの件数が入る。
//       記録の無い人では文書を作らず、失敗にしない（要確認 8 の code 5 の上で）。有無の組 4 通りと、もう一度流したとき
//   4.1 E8（通報の分）: show（post-admin.js の cmdShow）が、reports を postId の等式だけで読み、その投稿の通報だけを数える。
//       受け付けた時刻は本物の文書の作成時刻（4.1a で createdAt を見なくした）。通報 0 件の投稿も出せる。
//       show の後に文書が書き換わっていない
//   4.1a E8: 本物のスナップショットの作成時刻・更新時刻で、作った後に書かれていない 2 項目は今の結果に数えず期限に数える。
//       対照: 作った後に 2 項目を書けば数える。通報は firebase-admin で置く
//   4.2 E8（投稿の分）: posts（post-admin.js の cmdPosts）が、posts を userId の等式だけで読み、持ち主の投稿だけを並べる。
//       作成日時の無い投稿も落ちずに先頭に並ぶ。控えだけが残る投稿 ID からも引ける。投稿の無い人は 0 件。読むだけ
//   5.2 E4 の土台: 隠すトランザクション（post-admin.js の hideInTransaction）で、控えを作り、投稿は visibility だけが
//       private になる。欄の無い古い投稿は absent と控える。もう一度流しても書かない。片方の書き込みを失敗させたら、
//       投稿も控えも変わらない。restoredAt のある控えは、新しく隠すものとして書き直す
//   5.2a E4 の土台: 小さな項目をたくさん持つ投稿でも、控えを作って非公開にできる（控えの指紋は recordFingerprints）
//   ※ 1.4 の要確認 3（世代の条件）は外れた（2026-12-18）。利用者の決定で、エミュレーターでは測らない。
//     世代の条件で断られたときの動きは、偽のゲートウェイを使う単体の試験で見る（tasks.md の 2.4・3.3）
//
// ■ 書き方の約束
//   - 1.2 の要求は firebase-admin でなく、アプリの SDK と同じ REST の入口に fetch で送る（firebase-admin はルールを通らない）。
//     ID トークンはエミュレーターが受け付ける署名なしの JWT（rules の request.auth.uid は user_id から入る）
//   - 1.3 の写す・消すは、道具と同じ firebase-admin で行う。下ごしらえも firebase-admin（ルールを通らない）
//   - 断る側は、断らない対照と必ず組にする（design.md の「断る試験と、断らない対照」）
//   - 作り物の ID だけを使う。鍵は、見ただけで作り物と分かる aaaaaaaa-… の形
//   - リポジトリの firestore.rules と storage.rules をそのまま使う（写しを作らない・変えない）
//   - 登場人物の uid は実行ごとに変える（同じエミュレーターで何度流しても前の回と混ざらない）
//
// ⚠️ 本番へ要求を送る事故の柵: Firestore と Storage の宛先がループバック（127.0.0.1・localhost・[::1]）で、
//    プロジェクト ID が demo- で始まるときだけ動く。違えば、firebase-admin を読む前に終了コード 1 で止める。
//    skip にはしない（skip は「何も確かめていない緑」に化けるため）。postsFollowersStorage.emulator.test.js の柵と同じ型。
//
// 【結果 2026-12-18】リポジトリの firestore.rules・storage.rules のまま、demo-soramoyou-security のエミュレーターで流した:
//   1.1 柵 5 本・1.2 E1 50 本・1.3 18 本・1.4 要確認 8 3 本が緑。
//   陽性対照: この試験は触らず、1 か所ずつ壊した写し 15 本を流した。上の 76 本が、全部どれかの写しで 1 回赤になった
//   （柵は、外した条件と同じ 1 本だけが赤）。
// 【結果 2026-12-18・作業 3.3】3.3 E2 の 18 本を足して、このファイルだけで 94 本が緑。
//   陽性対照: 道具（post-admin.js・postModerationCore.js）かこの試験を 1 か所ずつ壊した写し 7 本を流した。
//   E2 の 18 本が、全部どれかの写しで 1 回 not ok になった（before が落ちて cancelled になっただけの写しは数えない）。
// 【結果 2026-12-19・作業 3.4】3.4 E7 の 4 本を足して、このファイルだけで 98 本が緑。
//   陽性対照: 道具（post-admin.js）を 1 か所ずつ壊した写し 5 本を流した。E7 の 4 本が、全部どれかの写しで 1 回 not ok になり、
//   ほかの 94 本はどの写しでも緑だった。「無い」の code を文字の "not-found" にした写しが赤になる＝実物の答えは数の 5。
// 【結果 2026-12-19・作業 4.1】4.1 E8 の 3 本を足して、このファイルだけで 101 本が緑。
//   陽性対照: 道具（post-admin.js）を 1 か所ずつ壊して（毎回控えから戻す）3 回流した（通報を投稿で絞らない・文書の作成時刻で
//   補わない・投稿に書く）。E8 の 3 本が、全部どれかで 1 回 not ok になった。
// 【結果 2026-12-19・作業 4.1a】4.1a E8 の 2 本を足し、4.1 E8 の 1 本目の期待を作成時刻に変えて、このファイルだけで 103 本が緑。
//   陽性対照: 道具（postModerationCore.js・post-admin.js）を 1 か所ずつ壊して（毎回控えから戻す）3 回流した（数え方の確かめを
//   外す・show で更新時刻を渡さない・受け付けた時刻に createdAt を戻す）。狙った 1 本だけが not ok になり、ほかの 102 本は緑だった。
// 【結果 2026-12-20・作業 4.2】4.2 E8 の 4 本を足して、このファイルだけで 107 本が緑。
//   陽性対照: 道具（post-admin.js）を 1 か所ずつ壊して（毎回控えから戻す）4 回流した（並び順を足す・持ち主で絞らない・
//   控えから引かない・投稿に書く）。4.2 E8 の 4 本が、全部どれかで 1 回 not ok になり、ほかの 103 本はどの回も緑だった。
//   並び順を足した回は、作成日時の無い投稿が一覧から落ちて赤になった。
// 【結果 2026-12-20・作業 5.2】5.2 E4 の土台の 6 本を足して、このファイルだけで 113 本が緑。
//   陽性対照: 道具（post-admin.js）を 1 か所ずつ壊して（毎回控えから戻す）9 回流した（控えを外で作る・投稿を外で先に書く・
//   投稿に updatedAt も書く・欄の無い投稿を public と控える・変わらなくても控えに書く・もう private でも投稿に書く・
//   書き直しで restoredAt を残す・控えと投稿を別々のトランザクションで書く（控えが先・投稿が先の 2 通り））。
//   6 本が、全部どれかで 1 回 not ok になり、ほかの 107 本はどの回も緑だった。
//   要件 3.2 の 2 本は、別々のトランザクションで書く 2 通りで、狙った理由（控えだけが残った・投稿だけが書き換わった）で
//   赤になった。外で書く 2 通りでは、外の書き込みとトランザクションがぶつかって INVALID_ARGUMENT で落ちた回が多く、
//   狙った理由の赤は「控えを外で作る」の 1 本（控えだけが残った）だけだった。
//   「もう一度」の 1 本は、最初は更新時刻で「書かない」を見ていて、同じ値を書き直す 2 通りで緑のままだった
//   （エミュレーターは同じ値の書き込みで更新時刻を変えない）。書けば失敗する包みで流す形に直して、2 通りとも赤になった。
// 【結果 2026-12-20・作業 5.2a】5.2a の 1 本を足して、このファイルだけで 114 本が緑。
//   陽性対照: 先にこの 1 本だけを足して、直す前の道具（控えの指紋を項目ごとに書く）で流し、この 1 本だけが
//   赤になることを見た（ほかの 113 本は緑）。recordFingerprints に替えた後に緑になった。
//

"use strict";

// MARK: - 柵（ここより前で firebase-admin を読まない・通信しない）

/** 1.1 の柵の試しで、子プロセスが「柵を通った」ことを知らせる目印 */
const FENCE_PASSED_MARK = "POST_ADMIN_FENCE_PASSED";

const FIRESTORE_HOST = process.env.FIRESTORE_EMULATOR_HOST;
const STORAGE_HOST = process.env.FIREBASE_STORAGE_EMULATOR_HOST;
// @google-cloud/storage はこちらを読む（firebase-admin は、これが無いときだけ上の値から作る）。あれば、同じくループバックに限る
const STORAGE_URL = process.env.STORAGE_EMULATOR_HOST;
const PROJECT_ID = process.env.GCLOUD_PROJECT;
const LOOPBACK = /^(127\.0\.0\.1|localhost|\[::1\]):\d+$/;
const LOOPBACK_URL = /^(http:\/\/)?(127\.0\.0\.1|localhost|\[::1\]):\d+\/?$/;

const fenceProblems = [];
if (!FIRESTORE_HOST || !LOOPBACK.test(FIRESTORE_HOST)) {
  fenceProblems.push(`firestore=${FIRESTORE_HOST ?? "(未設定)"}`);
}
if (!STORAGE_HOST || !LOOPBACK.test(STORAGE_HOST)) {
  fenceProblems.push(`storage=${STORAGE_HOST ?? "(未設定)"}`);
}
if (STORAGE_URL !== undefined && !LOOPBACK_URL.test(STORAGE_URL)) {
  fenceProblems.push(`storage(gcs)=${STORAGE_URL}`);
}
if (!PROJECT_ID || !PROJECT_ID.startsWith("demo-")) {
  fenceProblems.push(`project=${PROJECT_ID ?? "(未設定)"}（demo- で始まらない）`);
}
if (fenceProblems.length > 0) {
  console.error(`エミュレーターを指していないため中止した（本番へ要求を送らないため）: ${fenceProblems.join(" ")}`);
  process.exit(1);
}

// 1.1 の柵の試しが子プロセスで使う: 柵を通ったことだけを知らせ、何も読まずに終わる（試験の本体を流し直さない）
if (process.env.POST_ADMIN_FENCE_ONLY === "1") {
  console.log(FENCE_PASSED_MARK);
  process.exit(0);
}

const { describe, test, before, after } = require("node:test");
const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const { initializeApp, deleteApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { getStorage } = require("firebase-admin/storage");

/** 試験のバケット（エミュレーターの上だけにある） */
const BUCKET = `${PROJECT_ID}.appspot.com`;
const app = initializeApp({ projectId: PROJECT_ID, storageBucket: BUCKET }, "postAdminEmulatorTest");
const db = getFirestore(app);
const bucket = getStorage(app).bucket(BUCKET);

/** アプリの SDK と同じ Storage の入口（ダウンロードの URL もここ） */
const STORAGE_V0 = `http://${STORAGE_HOST}/v0/b/${BUCKET}/o`;
const DOCUMENTS = `projects/${PROJECT_ID}/databases/(default)/documents`;
const FIRESTORE = `http://${FIRESTORE_HOST}/v1/${DOCUMENTS}`;

after(async () => {
  await deleteApp(app);
});

// MARK: - 登場人物（実行ごとに uid を変える）

const RUN = Date.now().toString(36);
const OWNER = `owner-${RUN}`; // 投稿の持ち主（運営だけの場所の uid の段と同じ）
const STRANGER = `stranger-${RUN}`; // ログインしている他人
/** 隠す投稿の ID（作り物） */
const POST = `post-${RUN}`;
/** 作り物の読み取り用の鍵（写真の URL の token=）。見ただけで作り物と分かる形 */
const TOKEN = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
/** JPEG の頭に見立てたバイト（ルールは中身を見ない） */
const JPEG = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46]);

const ROLES = [
  ["本人", OWNER],
  ["他人", STRANGER],
  ["未ログイン", null],
];

// MARK: - 道具（アプリと同じ入口へ送る）

/** エミュレーターが受け付ける署名なしの ID トークン（メールとパスワードでログインした人の形） */
function idToken(uid) {
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const payload = {
    iss: `https://securetoken.google.com/${PROJECT_ID}`,
    aud: PROJECT_ID,
    auth_time: now,
    user_id: uid,
    sub: uid,
    iat: now,
    exp: now + 3600,
    firebase: { identities: {}, sign_in_provider: "password" },
  };
  return `${b64({ alg: "none", typ: "JWT" })}.${b64(payload)}.`;
}

/** Storage の認証のヘッダー。null は未ログイン（ヘッダーなし） */
function storageAuth(who) {
  return who ? { Authorization: `Firebase ${idToken(who)}` } : {};
}

/** Firestore の認証のヘッダー。null は未ログイン（ヘッダーなし） */
function firestoreAuth(who) {
  return who ? { Authorization: `Bearer ${idToken(who)}` } : {};
}

/** 写真を 1 枚置く（multipart の 1 回の要求。アプリの SDK の uploadBytes と同じ入口）。HTTP の状態を返す */
async function uploadStatus(path, who) {
  const boundary = "post-admin-test-boundary";
  const meta = JSON.stringify({ name: path, contentType: "image/jpeg" });
  const body = Buffer.concat([
    Buffer.from(`--${boundary}\r\nContent-Type: application/json; charset=utf-8\r\n\r\n${meta}\r\n`),
    Buffer.from(`--${boundary}\r\nContent-Type: image/jpeg\r\n\r\n`),
    JPEG,
    Buffer.from(`\r\n--${boundary}--\r\n`),
  ]);
  const res = await fetch(`${STORAGE_V0}?name=${encodeURIComponent(path)}`, {
    method: "POST",
    headers: {
      ...storageAuth(who),
      "x-goog-upload-protocol": "multipart",
      "Content-Type": `multipart/related; boundary=${boundary}`,
    },
    body,
  });
  await res.arrayBuffer();
  return res.status;
}

/** 写真の中身を取る（鍵は付けない＝必ずルールを通る）。HTTP の状態を返す */
async function getStatus(path, who) {
  const res = await fetch(`${STORAGE_V0}/${encodeURIComponent(path)}?alt=media`, { headers: storageAuth(who) });
  await res.arrayBuffer();
  return res.status;
}

/** フォルダの中身の一覧（アプリの SDK の listAll と同じ入口）。HTTP の状態を返す */
async function listStatus(prefix, who) {
  const res = await fetch(`${STORAGE_V0}?${new URLSearchParams({ prefix, delimiter: "/" })}`, {
    headers: storageAuth(who),
  });
  await res.arrayBuffer();
  return res.status;
}

/** 写真を消す。HTTP の状態を返す */
async function deleteStatus(path, who) {
  const res = await fetch(`${STORAGE_V0}/${encodeURIComponent(path)}`, {
    method: "DELETE",
    headers: storageAuth(who),
  });
  await res.arrayBuffer();
  return res.status;
}

/** アプリが持っている形のダウンロードの URL（鍵つき）を、だれでも開く。状態と中身を返す */
async function openUrl(path, token) {
  const res = await fetch(`${STORAGE_V0}/${encodeURIComponent(path)}?alt=media&token=${encodeURIComponent(token)}`);
  return { status: res.status, body: Buffer.from(await res.arrayBuffer()) };
}

/** Firestore の REST へ送る（アプリの SDK と同じ入口）。HTTP の状態を返す */
async function firestoreStatus(method, url, who, body) {
  const res = await fetch(url, {
    method,
    headers: { ...firestoreAuth(who), ...(body ? { "Content-Type": "application/json" } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  await res.arrayBuffer();
  return res.status;
}

/** 1 つの項目が等しい、という問い合わせ（runQuery）。HTTP の状態を返す */
async function queryStatus(collectionId, field, value, who) {
  return firestoreStatus("POST", `http://${FIRESTORE_HOST}/v1/${DOCUMENTS}:runQuery`, who, {
    structuredQuery: {
      from: [{ collectionId }],
      where: { fieldFilter: { field: { fieldPath: field }, op: "EQUAL", value: { stringValue: value } } },
    },
  });
}

const str = (v) => ({ stringValue: v });

/** 失敗を値として受け取る（成功なら null） */
async function failureOf(promise) {
  return promise.then(
    () => null,
    (err) => err
  );
}

// MARK: - 1.1 柵

describe("1.1 柵", () => {
  /** この試験のファイルを、変数を差し替えた子プロセスで流す（柵を通ったら何もせずに 0 で終わる） */
  function runFenceOnly(overrides) {
    const env = { ...process.env, ...overrides, POST_ADMIN_FENCE_ONLY: "1" };
    delete env.NODE_TEST_CONTEXT; // 子は node --test の子として動かさない
    const r = spawnSync(process.execPath, [__filename], { env, encoding: "utf8", timeout: 30_000 });
    return { status: r.status, passed: (r.stdout ?? "").includes(FENCE_PASSED_MARK) };
  }

  // 外す値は、本番にも外にも届かない作り物（.invalid は名前が引けない・プロジェクトは作り物の名前）
  test("1.1 柵: Firestore の宛先がループバックでなければ、終了コード 1 で止まる", () => {
    const r = runFenceOnly({ FIRESTORE_EMULATOR_HOST: "example.invalid:8080" });
    assert.equal(r.status, 1);
    assert.equal(r.passed, false, "柵を通ってしまった");
  });

  test("1.1 柵: Storage の宛先がループバックでなければ、終了コード 1 で止まる", () => {
    const r = runFenceOnly({ FIREBASE_STORAGE_EMULATOR_HOST: "example.invalid:9199" });
    assert.equal(r.status, 1);
    assert.equal(r.passed, false, "柵を通ってしまった");
  });

  test("1.1 柵: GCS の宛先（STORAGE_EMULATOR_HOST）がループバックでなければ、終了コード 1 で止まる", () => {
    const r = runFenceOnly({ STORAGE_EMULATOR_HOST: "http://example.invalid:9199" });
    assert.equal(r.status, 1);
    assert.equal(r.passed, false, "柵を通ってしまった");
  });

  test("1.1 柵: プロジェクトが demo- で始まらなければ、終了コード 1 で止まる", () => {
    const r = runFenceOnly({ GCLOUD_PROJECT: "fake-project-aaaa" });
    assert.equal(r.status, 1);
    assert.equal(r.passed, false, "柵を通ってしまった");
  });

  test("1.1 柵の対照: 正しい宛先とプロジェクトなら、柵を通る", () => {
    const r = runFenceOnly({});
    assert.equal(r.status, 0);
    assert.equal(r.passed, true, "柵を通れなかった");
  });
});

// MARK: - 1.2 E1 運営だけの場所と控えが、今の Rules で閉じている（要確認 1）

describe("1.2 E1 運営だけの場所と控え", () => {
  /** 運営だけの場所の写真（今の形と古い形）。design.md の「写真 1 枚の移し方・戻し方」の先の形 */
  const MOD_PHOTOS = [
    ["今の形", `moderation/${OWNER}/${POST}/posts/public/p1.jpg`],
    ["古い形", `moderation/${OWNER}/${POST}/posts/p1.jpg`],
  ];
  /** 新しく置こうとする場所（無いファイル） */
  const MOD_NEW_PHOTO = `moderation/${OWNER}/${POST}/posts/public/new.jpg`;
  /** 一覧しようとする場所（持ち主の段と、写真の段） */
  const MOD_PREFIXES = [`moderation/${OWNER}/`, `moderation/${OWNER}/${POST}/posts/public/`];
  /** 控えの集まり */
  const RECORDS = "moderationRecords";

  // 対照に使う、ふつうの場所
  const PUBLIC_PHOTO = `posts/${OWNER}/public/c1.jpg`;
  const PRIVATE_PHOTO = `posts/${OWNER}/private/c1.jpg`;
  const PUBLIC_POST = `public-${RUN}`;
  const PRIVATE_POST = `private-${RUN}`;

  before(async () => {
    for (const [, path] of MOD_PHOTOS) {
      await bucket.file(path).save(JPEG, { contentType: "image/jpeg", resumable: false });
    }
    await bucket.file(PUBLIC_PHOTO).save(JPEG, { contentType: "image/jpeg", resumable: false });
    await bucket.file(PRIVATE_PHOTO).save(JPEG, { contentType: "image/jpeg", resumable: false });
    await db.doc(`${RECORDS}/${POST}`).set({ postId: POST, ownerId: OWNER, originalVisibility: "public" });
    await db.doc(`posts/${PUBLIC_POST}`).set({ userId: OWNER, visibility: "public" });
    await db.doc(`posts/${PRIVATE_POST}`).set({ userId: OWNER, visibility: "private" });
  });

  // Storage: 読む・置く・消す・一覧する
  for (const [label, who] of ROLES) {
    for (const [shape, path] of MOD_PHOTOS) {
      test(`1.2 E1: ${label}は、運営だけの場所の写真（${shape}）を読めない`, async () => {
        assert.equal(await getStatus(path, who), 403);
      });

      test(`1.2 E1: ${label}は、運営だけの場所の写真（${shape}）を消せない`, async () => {
        assert.equal(await deleteStatus(path, who), 403);
      });
    }

    test(`1.2 E1: ${label}は、運営だけの場所へ写真を置けない`, async () => {
      assert.equal(await uploadStatus(MOD_NEW_PHOTO, who), 403);
    });

    for (const prefix of MOD_PREFIXES) {
      test(`1.2 E1: ${label}は、運営だけの場所（${prefix.split("/").length - 1} 段）を一覧できない`, async () => {
        assert.equal(await listStatus(prefix, who), 403);
      });
    }
  }

  // Firestore: 読む・書き換える・作る・消す・一覧する・問い合わせる
  for (const [label, who] of ROLES) {
    test(`1.2 E1: ${label}は、控えを読めない`, async () => {
      assert.equal(await firestoreStatus("GET", `${FIRESTORE}/${RECORDS}/${POST}`, who), 403);
    });

    test(`1.2 E1: ${label}は、控えを書き換えられない`, async () => {
      const body = { fields: { postId: str(POST), ownerId: str(OWNER), originalVisibility: str("private") } };
      assert.equal(await firestoreStatus("PATCH", `${FIRESTORE}/${RECORDS}/${POST}`, who, body), 403);
    });

    test(`1.2 E1: ${label}は、控えを新しく作れない`, async () => {
      const docId = `new-${label.length}-${RUN}`;
      const body = { fields: { postId: str(docId), ownerId: str(who ?? "none") } };
      assert.equal(
        await firestoreStatus("POST", `${FIRESTORE}/${RECORDS}?documentId=${encodeURIComponent(docId)}`, who, body),
        403
      );
    });

    test(`1.2 E1: ${label}は、控えを消せない`, async () => {
      assert.equal(await firestoreStatus("DELETE", `${FIRESTORE}/${RECORDS}/${POST}`, who), 403);
    });

    test(`1.2 E1: ${label}は、控えを一覧できない`, async () => {
      assert.equal(await firestoreStatus("GET", `${FIRESTORE}/${RECORDS}`, who), 403);
    });

    test(`1.2 E1: ${label}は、控えを持ち主で問い合わせできない`, async () => {
      assert.equal(await queryStatus(RECORDS, "ownerId", OWNER, who), 403);
    });
  }

  test("1.2 E1: 断られた要求の後も、控えと運営だけの場所の写真は元のまま残っている", async () => {
    const snap = await db.doc(`${RECORDS}/${POST}`).get();
    assert.equal(snap.exists, true, "控えが消えた");
    assert.equal(snap.get("originalVisibility"), "public", "控えが書き換わった");
    for (const [shape, path] of MOD_PHOTOS) {
      const [exists] = await bucket.file(path).exists();
      assert.equal(exists, true, `${shape}の写真が消えた`);
    }
    const [newExists] = await bucket.file(MOD_NEW_PHOTO).exists();
    assert.equal(newExists, false, "運営だけの場所に写真が置かれた");
  });

  // 対照（ルールが載っていて、uid が通っていることも見る）
  test("1.2 対照: 未ログインでも、公開の写真は読める", async () => {
    assert.equal(await getStatus(PUBLIC_PHOTO, null), 200);
  });

  test("1.2 対照: 本人は、自分の非公開の写真を読める", async () => {
    assert.equal(await getStatus(PRIVATE_PHOTO, OWNER), 200);
  });

  test("1.2 対照: 他人は、非公開の写真を読めない", async () => {
    assert.equal(await getStatus(PRIVATE_PHOTO, STRANGER), 403);
  });

  test("1.2 対照: 本人は、自分の公開の場所へ写真を置ける", async () => {
    assert.equal(await uploadStatus(`posts/${OWNER}/public/w1.jpg`, OWNER), 200);
  });

  test("1.2 対照: 本人は、自分の写真の場所を一覧できる", async () => {
    assert.equal(await listStatus(`posts/${OWNER}/public/`, OWNER), 200);
  });

  test("1.2 対照: 未ログインでも、公開の投稿は読める", async () => {
    assert.equal(await firestoreStatus("GET", `${FIRESTORE}/posts/${PUBLIC_POST}`, null), 200);
  });

  test("1.2 対照: 本人は、自分の非公開の投稿を読める", async () => {
    assert.equal(await firestoreStatus("GET", `${FIRESTORE}/posts/${PRIVATE_POST}`, OWNER), 200);
  });

  test("1.2 対照: 他人は、非公開の投稿を読めない", async () => {
    assert.equal(await firestoreStatus("GET", `${FIRESTORE}/posts/${PRIVATE_POST}`, STRANGER), 403);
  });

  test("1.2 対照: 公開の投稿は、公開範囲で問い合わせできる", async () => {
    assert.equal(await queryStatus("posts", "visibility", "public", null), 200);
  });

  test("1.2 対照: ログインした人は、自分の名前で通報を作れる", async () => {
    const docId = `report-${RUN}`;
    const body = {
      fields: {
        postId: str(PUBLIC_POST),
        reporterId: str(STRANGER),
        reportedUserId: str(OWNER),
        reason: str("other"),
        createdAt: { timestampValue: new Date().toISOString() },
      },
    };
    assert.equal(
      await firestoreStatus("POST", `${FIRESTORE}/reports?documentId=${encodeURIComponent(docId)}`, STRANGER, body),
      200
    );
  });
});

// MARK: - 1.3 写真を写す・戻す（要確認 2）

/** 比べる属性（世代・時刻・etag など、置き直すと変わるものは除く） */
function comparable(meta) {
  return {
    size: String(meta.size),
    crc32c: meta.crc32c,
    md5Hash: meta.md5Hash,
    contentType: meta.contentType,
    cacheControl: meta.cacheControl,
    contentDisposition: meta.contentDisposition,
    contentEncoding: meta.contentEncoding,
    contentLanguage: meta.contentLanguage,
    metadata: meta.metadata ?? {},
  };
}

/** 写すときに明示して渡す属性（design.md の「写すときの決まり」の 2）。カスタム属性は custom に差し替える */
function copyOptions(meta, custom) {
  return {
    contentType: meta.contentType,
    cacheControl: meta.cacheControl,
    contentDisposition: meta.contentDisposition,
    contentEncoding: meta.contentEncoding,
    contentLanguage: meta.contentLanguage,
    metadata: custom,
    preconditionOpts: { ifGenerationMatch: 0 },
  };
}

/**
 * 運営だけの場所へ写して、元を消す（design.md の「写すときの決まり」の 1〜5 を、試験に要る分だけ）。
 * 鍵は付けずに、別名（heldDownloadTokens）で持つ。読み戻しの確かめは試験の側で行う。
 */
async function moveToModeration(source, destination) {
  const [meta] = await bucket.file(source).getMetadata();
  const custom = { ...(meta.metadata ?? {}) };
  const tokens = custom.firebaseStorageDownloadTokens;
  delete custom.firebaseStorageDownloadTokens;
  if (tokens) custom.heldDownloadTokens = tokens;
  await bucket.file(source, { generation: meta.generation }).copy(bucket.file(destination), copyOptions(meta, custom));
  return meta;
}

/** 元を、読んだ世代を条件にして消す */
async function deleteAtGeneration(path, generation) {
  await bucket.file(path).delete({ ifGenerationMatch: generation });
}

/** 運営だけの場所から元の場所へ写して、運営だけの場所を消す。鍵は前の値に戻す */
async function restoreFromModeration(moderationPath, original) {
  const [meta] = await bucket.file(moderationPath).getMetadata();
  const custom = { ...(meta.metadata ?? {}) };
  const held = custom.heldDownloadTokens;
  delete custom.heldDownloadTokens;
  if (held) custom.firebaseStorageDownloadTokens = held;
  await bucket.file(moderationPath, { generation: meta.generation }).copy(bucket.file(original), copyOptions(meta, custom));
  await deleteAtGeneration(moderationPath, meta.generation);
}

describe("1.3 E2 の土台 写真を写す・戻す", () => {
  // 今の形（公開範囲の段がある）と、古い形（2026-01-16 より前の投稿。公開範囲の段が無い）
  const SHAPES = [
    ["今の形", `posts/${OWNER}/public/m1.jpg`, `moderation/${OWNER}/${POST}/posts/public/m1.jpg`],
    ["古い形", `posts/${OWNER}/m2.jpg`, `moderation/${OWNER}/${POST}/posts/m2.jpg`],
  ];
  /** 写す前の属性（比べる元） */
  const before0 = new Map();

  before(async () => {
    for (const [shape, original] of SHAPES) {
      // アプリが置いた写真に見立てる: 鍵・種類・キャッシュの設定・表示の仕方・言語・ほかのカスタム属性
      await bucket.file(original).save(JPEG, {
        resumable: false,
        contentType: "image/jpeg",
        metadata: {
          cacheControl: "public, max-age=31536000",
          contentDisposition: "inline",
          contentLanguage: "ja",
          metadata: { firebaseStorageDownloadTokens: TOKEN, note: `seed-${shape}` },
        },
      });
      const [meta] = await bucket.file(original).getMetadata();
      before0.set(shape, comparable(meta));
    }
  });

  for (const [shape, original, moderation] of SHAPES) {
    test(`1.3 対照（${shape}）: 写す前は、アプリの URL で読める`, async () => {
      const r = await openUrl(original, TOKEN);
      assert.equal(r.status, 200);
      assert.deepEqual(r.body, JPEG);
    });

    test(`1.3（${shape}）: 写して元を消せる`, async () => {
      const meta = await moveToModeration(original, moderation);
      await deleteAtGeneration(original, meta.generation);
      const [originalExists] = await bucket.file(original).exists();
      assert.equal(originalExists, false, "元が残っている");
    });

    test(`1.3（${shape}）: 写した先に、読み取り用の鍵が無い（鍵は別名で持つ）`, async () => {
      const [meta] = await bucket.file(moderation).getMetadata();
      assert.equal(meta.metadata?.firebaseStorageDownloadTokens, undefined, "写した先に鍵が付いている");
      assert.equal(meta.metadata?.heldDownloadTokens, TOKEN, "鍵が別名で残っていない");
    });

    test(`1.3（${shape}）: 写した先の中身と属性は、元と同じ（鍵の持ち方だけが違う）`, async () => {
      const [meta] = await bucket.file(moderation).getMetadata();
      const expected = before0.get(shape);
      const { firebaseStorageDownloadTokens, ...restCustom } = expected.metadata;
      assert.deepEqual(comparable(meta), {
        ...expected,
        metadata: { ...restCustom, heldDownloadTokens: firebaseStorageDownloadTokens },
      });
      const [bytes] = await bucket.file(moderation).download();
      assert.deepEqual(bytes, JPEG);
    });

    test(`1.3（${shape}）: 運営だけの場所は、前の鍵を付けても読めない`, async () => {
      const r = await openUrl(moderation, TOKEN);
      assert.equal(r.status, 403);
    });

    if (shape === "今の形") {
      test(`1.3（${shape}）: 前の URL は 404（見つからない）になる`, async () => {
        const r = await openUrl(original, TOKEN);
        assert.equal(r.status, 404);
      });
    } else {
      // 古い形は Rules に行が無い（鍵でしか読めない）。鍵が合わないと「有無」より先に「許可」で断られるので、404 でなく 403。
      // 「前の URL で読めない（今の形の公開は 404・古い形は 403）」として通す（2026-12-18 に利用者が決めた）
      test(`1.3（${shape}）: 前の URL は 403 で読めない`, async () => {
        const r = await openUrl(original, TOKEN);
        assert.equal(r.status, 403);
      });
    }

    test(`1.3（${shape}）: 戻すと、同じ URL で読める`, async () => {
      await restoreFromModeration(moderation, original);
      const r = await openUrl(original, TOKEN);
      assert.equal(r.status, 200);
      assert.deepEqual(r.body, JPEG);
    });

    test(`1.3（${shape}）: 戻した写真の属性と中身は、写す前と同じ（鍵も前の値）`, async () => {
      const [meta] = await bucket.file(original).getMetadata();
      assert.deepEqual(comparable(meta), before0.get(shape));
      assert.equal(meta.metadata?.heldDownloadTokens, undefined, "別名の鍵が残っている");
    });

    test(`1.3（${shape}）: 戻した後、運営だけの場所に写真が残っていない`, async () => {
      const [exists] = await bucket.file(moderation).exists();
      assert.equal(exists, false);
    });
  }
});

// MARK: - 1.4 無い文書を直したときの答え（要確認 8）

describe("1.4 要確認 8 無い文書への update()", () => {
  const MISSING_USER = `users/missing-${RUN}`;
  const EXISTING_USER = `users/existing-${RUN}`;

  before(async () => {
    await db.doc(EXISTING_USER).set({ postsCount: 3 });
  });

  test("1.4 要確認 8: 無い文書への update() は、code 5 で失敗する", async (t) => {
    const err = await failureOf(db.doc(MISSING_USER).update({ postsCount: 0 }));
    assert.ok(err, "失敗しなかった");
    t.diagnostic(`code=${err.code}`);
    assert.equal(err.code, 5);
  });

  test("1.4 要確認 8: 失敗した update() は、文書を新しく作っていない", async () => {
    const snap = await db.doc(MISSING_USER).get();
    assert.equal(snap.exists, false);
  });

  test("1.4 要確認 8 の対照: ある文書への update() は通る", async () => {
    await db.doc(EXISTING_USER).update({ postsCount: 0 });
    const snap = await db.doc(EXISTING_USER).get();
    assert.equal(snap.get("postsCount"), 0);
  });
});

// MARK: - 3.3 E2 写真 1 枚を移す・戻す（道具の手順で）

// 道具の部品は、柵を通った後でだけ読む（どれも firebase-admin を読まない。post-admin.js も一番上では読まない）
const { collectPhotos } = require("./postModerationCore");
const { createPostPhotoGateway } = require("./postModerationStorage");
const { holdPhoto, restorePhoto } = require("./post-admin");

describe("3.3 E2 写真 1 枚を移す・戻す（道具の手順）", () => {
  /** E2 の投稿 ID（1.3 と別。実行ごとに変わる） */
  const E2_POST = `post-e2-${RUN}`;
  /** 道具と同じゲートウェイ（試験のバケットを渡す） */
  const photos = createPostPhotoGateway({ bucket });
  /** アプリが文書に書く写真の URL（鍵つき）。ホストは本番と同じ（collectPhotos はこのホストだけを解く） */
  const appUrl = (path) =>
    `https://firebasestorage.googleapis.com/v0/b/${BUCKET}/o/${encodeURIComponent(path)}?alt=media&token=${TOKEN}`;
  /** [形, 元の場所, 投稿の文書の写真の欄, 移した後の前の URL の状態（2026-12-18 に利用者が決めた 404 と 403）] */
  const SHAPES = [
    [
      "今の形",
      `posts/${OWNER}/public/e2-current.jpg`,
      (path) => ({ images: [{ storagePath: path, url: appUrl(path) }] }),
      404,
    ],
    ["古い形（URL だけ）", `posts/${OWNER}/e2-legacy.jpg`, (path) => ({ images: [{ url: appUrl(path) }] }), 403],
  ];
  /** 移す前の属性（比べる元） */
  const before0 = new Map();
  /** collectPhotos で作った写真の組（形ごと） */
  const refs = new Map();

  before(async () => {
    for (const [shape, original] of SHAPES) {
      // アプリが置いた写真に見立てる（1.3 と同じ属性。カスタム属性の値だけ変える）
      await bucket.file(original).save(JPEG, {
        resumable: false,
        contentType: "image/jpeg",
        metadata: {
          cacheControl: "public, max-age=31536000",
          contentDisposition: "inline",
          contentLanguage: "ja",
          metadata: { firebaseStorageDownloadTokens: TOKEN, note: `e2-${shape}` },
        },
      });
      const [meta] = await bucket.file(original).getMetadata();
      before0.set(shape, comparable(meta));
    }
  });

  for (const [shape, original, postData, oldUrlStatus] of SHAPES) {
    test(`3.3 E2（${shape}）: 投稿の文書から、写真 1 枚の組を集められる`, () => {
      const { photos: collected, skipped } = collectPhotos(postData(original), {
        ownerId: OWNER,
        postId: E2_POST,
        bucketName: BUCKET,
      });
      assert.deepEqual(skipped, []);
      assert.equal(collected.length, 1);
      assert.equal(collected[0].path, original);
      refs.set(shape, collected[0]);
    });

    test(`3.3 E2 の対照（${shape}）: 移す前は、アプリの URL で読める`, async () => {
      const r = await openUrl(original, TOKEN);
      assert.equal(r.status, 200);
      assert.deepEqual(r.body, JPEG);
    });

    test(`3.3 E2（${shape}）: 道具の手順で移すと moved。元の場所に写真が無い`, async () => {
      assert.deepEqual(await holdPhoto(photos, refs.get(shape)), { outcome: "moved" });
      const [exists] = await bucket.file(original).exists();
      assert.equal(exists, false, "元が残っている");
    });

    test(`3.3 E2（${shape}）: 移した先に、読み取り用の鍵が無い。中身と属性は元と同じ（鍵の持ち方だけが違う）`, async () => {
      const { heldPath } = refs.get(shape);
      const [meta] = await bucket.file(heldPath).getMetadata();
      const expected = before0.get(shape);
      const { firebaseStorageDownloadTokens, ...restCustom } = expected.metadata;
      assert.equal(meta.metadata?.firebaseStorageDownloadTokens, undefined, "移した先に鍵が付いている");
      assert.deepEqual(comparable(meta), {
        ...expected,
        metadata: { ...restCustom, heldDownloadTokens: firebaseStorageDownloadTokens },
      });
      const [bytes] = await bucket.file(heldPath).download();
      assert.deepEqual(bytes, JPEG);
    });

    test(`3.3 E2（${shape}）: 前の URL で読めない（${oldUrlStatus}）。運営だけの場所は、前の鍵を付けても読めない`, async () => {
      assert.equal((await openUrl(original, TOKEN)).status, oldUrlStatus);
      assert.equal((await openUrl(refs.get(shape).heldPath, TOKEN)).status, 403);
    });

    test(`3.3 E2（${shape}）: もう一度移しても moved で、移した先を置き直さない`, async () => {
      const { heldPath } = refs.get(shape);
      const [before] = await bucket.file(heldPath).getMetadata();
      assert.deepEqual(await holdPhoto(photos, refs.get(shape)), { outcome: "moved" });
      const [after] = await bucket.file(heldPath).getMetadata();
      assert.equal(after.generation, before.generation);
    });

    test(`3.3 E2（${shape}）: 道具の手順で戻すと restored。同じ URL で読める`, async () => {
      assert.deepEqual(await restorePhoto(photos, { ...refs.get(shape), recordedState: "moved" }), {
        outcome: "restored",
      });
      const r = await openUrl(original, TOKEN);
      assert.equal(r.status, 200);
      assert.deepEqual(r.body, JPEG);
    });

    test(`3.3 E2（${shape}）: 戻した写真の属性と中身は、移す前と同じ（鍵も前の値・別名の鍵は無い）`, async () => {
      const [meta] = await bucket.file(original).getMetadata();
      assert.deepEqual(comparable(meta), before0.get(shape));
      assert.equal(meta.metadata?.heldDownloadTokens, undefined, "別名の鍵が残っている");
    });

    test(`3.3 E2（${shape}）: もう一度戻しても restored（元と先の両方にある状態で、元の鍵と属性を確かめて通る）`, async () => {
      const [before] = await bucket.file(original).getMetadata();
      assert.deepEqual(await restorePhoto(photos, { ...refs.get(shape), recordedState: "moved" }), {
        outcome: "restored",
      });
      const [after] = await bucket.file(original).getMetadata();
      assert.equal(after.generation, before.generation);
    });
  }
});

// MARK: - 3.4 E7 投稿数の数え直し（道具の recountPosts で）
//
// ⚠️ エミュレーターは複合インデックスを強制しないので、ここでは「インデックスが要らない」ことは確かめない。
//    同じ形（userId の等式・それに visibility の等式を足した count()）を、アプリが本番で流していることが根拠
//    （Soramoyou の FirestoreService.recountPostsCount）。

const { recountPosts } = require("./post-admin");

describe("3.4 E7 投稿数の数え直し（recountPosts）", () => {
  // 実行ごとに変わる作り物の uid（isUid の形。「/」を含まない）
  /** users と publicProfiles の両方がある人 */
  const BOTH = `e7-both-${RUN}`;
  /** どちらの記録も無い人（投稿はある） */
  const NONE = `e7-none-${RUN}`;
  /** users だけある人 */
  const USERS_ONLY = `e7-users-${RUN}`;
  /** publicProfiles だけある人 */
  const PROFILE_ONLY = `e7-profile-${RUN}`;
  /** 数えてはいけない、別の人（公開の投稿を 2 件持つ） */
  const OTHER = `e7-other-${RUN}`;
  /**
   * 本人の投稿の公開範囲（undefined は、公開範囲の欄が無い投稿）。全部 7・公開だけ 3。
   * 別の人の 2 件を足すと、持ち主を見ない全部は 9・公開だけは 5 になり、どの数も、記録の最初の値（40・41）とも違う
   */
  const OWN_VISIBILITIES = ["public", "public", "public", "followers", "followers", "private", undefined];

  before(async () => {
    // 下ごしらえは firebase-admin で直に置く（ルールを通らない。数え直しの答えだけを見るため）
    const batch = db.batch();
    let n = 0;
    for (const uid of [BOTH, NONE, USERS_ONLY, PROFILE_ONLY]) {
      for (const visibility of OWN_VISIBILITIES) {
        const data = { userId: uid, caption: "E7 の種" };
        if (visibility !== undefined) data.visibility = visibility;
        batch.set(db.collection("posts").doc(`e7-post-${RUN}-${n++}`), data);
      }
    }
    for (let i = 0; i < 2; i++) {
      batch.set(db.collection("posts").doc(`e7-post-${RUN}-${n++}`), { userId: OTHER, visibility: "public" });
    }
    for (const uid of [BOTH, USERS_ONLY]) batch.set(db.doc(`users/${uid}`), { postsCount: 40, bio: "E7 の種" });
    for (const uid of [BOTH, PROFILE_ONLY]) batch.set(db.doc(`publicProfiles/${uid}`), { postsCount: 41, displayName: "E7 の種" });
    await batch.commit();
  });

  test("3.4 E7: 両方の記録がある人は、users に全部の 7・publicProfiles に公開だけの 3。ほかの項目は変わらない", async () => {
    assert.deepEqual(await recountPosts(db, BOTH), { users: "updated", publicProfiles: "updated" });
    assert.deepEqual((await db.doc(`users/${BOTH}`).get()).data(), { postsCount: 7, bio: "E7 の種" });
    assert.deepEqual((await db.doc(`publicProfiles/${BOTH}`).get()).data(), { postsCount: 3, displayName: "E7 の種" });
  });

  test("3.4 E7: 記録が無い人では、文書を作らずに no_record（失敗にしない）", async () => {
    assert.deepEqual(await recountPosts(db, NONE), { users: "no_record", publicProfiles: "no_record" });
    assert.equal((await db.doc(`users/${NONE}`).get()).exists, false);
    assert.equal((await db.doc(`publicProfiles/${NONE}`).get()).exists, false);
  });

  test("3.4 E7: users だけ・publicProfiles だけある人は、ある側だけを数え直し、無い側は作らない", async () => {
    assert.deepEqual(await recountPosts(db, USERS_ONLY), { users: "updated", publicProfiles: "no_record" });
    assert.equal((await db.doc(`users/${USERS_ONLY}`).get()).get("postsCount"), 7);
    assert.equal((await db.doc(`publicProfiles/${USERS_ONLY}`).get()).exists, false);
    assert.deepEqual(await recountPosts(db, PROFILE_ONLY), { users: "no_record", publicProfiles: "updated" });
    assert.equal((await db.doc(`users/${PROFILE_ONLY}`).get()).exists, false);
    assert.equal((await db.doc(`publicProfiles/${PROFILE_ONLY}`).get()).get("postsCount"), 3);
  });

  test("3.4 E7: もう一度流しても、同じ値のまま", async () => {
    assert.deepEqual(await recountPosts(db, BOTH), { users: "updated", publicProfiles: "updated" });
    assert.equal((await db.doc(`users/${BOTH}`).get()).get("postsCount"), 7);
    assert.equal((await db.doc(`publicProfiles/${BOTH}`).get()).get("postsCount"), 3);
  });
});

// MARK: - 4.1 E8 show の通報の問い合わせ（道具の cmdShow で）
//
// reports は where postId == の等式だけで読む（並び順・上限なし＝複合インデックスが要らない）。
// 受け付けた時刻は、本物の文書の作成時刻（createTime）。createdAt は見ない（作業 4.1a）。別の投稿の通報は入らない。
// 結果の 2 項目は、本物のスナップショットの作成時刻・更新時刻で、作った後に書かれたものだけを数える（作業 4.1a）。
// Auth はエミュレーターを立てないので偽物。写真のゲートウェイは、呼ばれたら投げる偽物（show は Storage を読まない）。

const { Timestamp, FieldValue } = require("firebase-admin/firestore");
const { cmdShow } = require("./post-admin");

/** 本物の時刻を、道具と同じ形の日本時間の文字にする（道具の formatJst を使わずに書く。分の下は切り捨て） */
function jstText(timestamp) {
  const iso = new Date(timestamp.toMillis() + 9 * 60 * 60 * 1000).toISOString();
  return `${iso.slice(0, 10)} ${iso.slice(11, 16)}（日本時間）`;
}

describe("4.1 E8 show の通報の問い合わせ（cmdShow）", () => {
  const E8_OWNER = `e8-owner-${RUN}`;
  /** 通報が 2 件（createdAt あり・なし）ある投稿 */
  const REPORTED = `e8-post-${RUN}`;
  /** 通報が 0 件の投稿 */
  const QUIET = `e8-quiet-${RUN}`;
  /** 作った後に書かれていない 2 項目を持つ通報がある投稿（作業 4.1a） */
  const SEEDED = `e8-seeded-${RUN}`;
  /** 呼ばれてはいけない口の名前を残す */
  const misuse = [];
  const refuse = (name) => async () => {
    misuse.push(name);
    throw new Error(`E8: ${name} は show では呼ばない口`);
  };
  const deps = () => ({
    db,
    auth: { getUser: async () => ({ disabled: false }), updateUser: refuse("updateUser") },
    photos: { stat: refuse("stat"), list: refuse("list"), copy: refuse("copy"), remove: refuse("remove") },
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: Date.now,
    serverTimestamp: refuse("serverTimestamp"),
  });

  before(async () => {
    const batch = db.batch();
    for (const postId of [REPORTED, QUIET, SEEDED]) {
      batch.set(db.doc(`posts/${postId}`), {
        userId: E8_OWNER,
        visibility: "public",
        createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 18, 15, 0, 0)),
        images: [{ storagePath: `posts/${E8_OWNER}/public/e8.jpg` }],
      });
    }
    batch.set(db.collection("reports").doc(), {
      postId: REPORTED,
      reporterId: STRANGER,
      reportedUserId: E8_OWNER,
      reason: "spam",
      createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 18, 15, 10, 0)),
    });
    // createdAt の無い通報（受け付けた時刻は、ほかの通報と同じく文書の作成時刻）
    batch.set(db.collection("reports").doc(), { postId: REPORTED, reporterId: STRANGER, reportedUserId: E8_OWNER, reason: "other" });
    // 作った後に書かれていない 2 項目を持つ通報（数えない側。作業 4.1a）
    batch.set(db.doc(`reports/e8-seeded-report-${RUN}`), {
      postId: SEEDED,
      reporterId: STRANGER,
      reportedUserId: E8_OWNER,
      reason: "spam",
      createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 18, 15, 0, 0)),
      reviewResult: "no_violation",
      reviewedAt: Timestamp.fromMillis(Date.UTC(2026, 11, 18, 15, 5, 0)),
    });
    // 別の投稿の通報（数えない）
    batch.set(db.collection("reports").doc(), {
      postId: `e8-other-${RUN}`,
      reporterId: STRANGER,
      reportedUserId: E8_OWNER,
      reason: "harassment",
      createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 18, 15, 0, 0)),
    });
    await batch.commit();
  });

  test("4.1 E8: 等式だけの問い合わせで、その投稿の通報 2 件を読む。受け付けた時刻は 2 件とも本物の文書の作成時刻", async () => {
    const { lines, exitCode } = await cmdShow(deps(), { postId: REPORTED });
    assert.equal(exitCode, 0);
    assert.ok(lines.includes("通報: 2 件"), lines.join("\n"));
    // 期待の時刻は、本物のスナップショットの作成時刻から作る（createdAt の 00:10 は出ない）
    const snaps = await db.collection("reports").where("postId", "==", REPORTED).get();
    const createdOf = (reason) => snaps.docs.find((doc) => doc.get("reason") === reason).createTime;
    assert.ok(lines.includes(`  - スパム・迷惑行為・受け付けた時刻: ${jstText(createdOf("spam"))}`), lines.join("\n"));
    assert.ok(lines.includes(`  - その他・受け付けた時刻: ${jstText(createdOf("other"))}`), lines.join("\n"));
    assert.equal(lines.some((line) => line.includes("2026-12-19 00:10")), false);
    assert.equal(lines.some((line) => line.includes("嫌がらせ")), false);
    assert.ok(lines.includes(`  - posts/${E8_OWNER}/public/e8.jpg`));
    assert.deepEqual(misuse, []);
  });

  test("4.1 E8: 通報が 0 件の投稿は、0 件と出して投稿の状態を出す", async () => {
    const { lines, exitCode } = await cmdShow(deps(), { postId: QUIET });
    assert.equal(exitCode, 0);
    assert.ok(lines.includes("通報: 0 件（この投稿への通報は無い）"));
    assert.ok(lines.includes("  公開範囲: public"));
    assert.deepEqual(misuse, []);
  });

  test("4.1 E8: show の後も、投稿と通報の文書は書き換わっていない（読むだけ）", async () => {
    const post = await db.doc(`posts/${REPORTED}`).get();
    assert.equal(post.updateTime.isEqual(post.createTime), true);
    const reports = await db.collection("reports").where("postId", "==", REPORTED).get();
    assert.equal(reports.size, 2);
    for (const report of reports.docs) assert.equal(report.updateTime.isEqual(report.createTime), true);
  });

  test("4.1a E8: 作った後に書かれていない 2 項目は、今の結果に数えず期限に数える（本物の作成時刻・更新時刻で）", async () => {
    // 前提: 置いたまま（作成時刻と更新時刻が同じ）
    const snap = await db.doc(`reports/e8-seeded-report-${RUN}`).get();
    assert.equal(snap.updateTime.isEqual(snap.createTime), true);
    const { lines, exitCode } = await cmdShow(deps(), { postId: SEEDED });
    assert.equal(exitCode, 0);
    assert.ok(lines.includes("今の結果: まだ無い"), lines.join("\n"));
    assert.ok(lines.some((line) => line.startsWith("期限: ") && line !== "期限: 結果の無い通報は無い"), lines.join("\n"));
    assert.deepEqual(misuse, []);
  });

  test("4.1a E8（対照）: 作った後に 2 項目を書くと、今の結果に数え、期限に数えない", async () => {
    await db.doc(`reports/e8-seeded-report-${RUN}`).update({ reviewResult: "violation", reviewedAt: FieldValue.serverTimestamp() });
    const snap = await db.doc(`reports/e8-seeded-report-${RUN}`).get();
    // 前提: 更新時刻が作成時刻より後（秒 → ナノ秒の順に比べる）
    const { updateTime: u, createTime: c } = snap;
    assert.equal(u.seconds > c.seconds || (u.seconds === c.seconds && u.nanoseconds > c.nanoseconds), true);
    const { lines, exitCode } = await cmdShow(deps(), { postId: SEEDED });
    assert.equal(exitCode, 0);
    assert.ok(lines.includes(`今の結果: violation（違反・${jstText(snap.get("reviewedAt"))}）`), lines.join("\n"));
    assert.ok(lines.includes("期限: 結果の無い通報は無い"), lines.join("\n"));
    assert.deepEqual(misuse, []);
  });
});

// MARK: - 4.2 E8 posts の問い合わせ（道具の cmdPosts で）
//
// posts は where userId == の等式だけで読む（並び順・上限なし）。作成日時の無い投稿も落ちずに先頭に並ぶ。
// 別の人の投稿は入らない。投稿の文書が無く控えだけが残る投稿 ID からも引ける（要件 5.3）。
// Auth・写真のゲートウェイ・書く口は、呼ばれたら投げる偽物（posts は Firestore を読むだけ）。

const { cmdPosts } = require("./post-admin");

describe("4.2 E8 posts の問い合わせ（cmdPosts）", () => {
  const OWNER_P = `e8p-owner-${RUN}`;
  const OTHER_P = `e8p-other-${RUN}`;
  /** 投稿の無い人 */
  const NOBODY = `e8p-nobody-${RUN}`;
  const NEWER = `e8p-newer-${RUN}`;
  const OLDER = `e8p-older-${RUN}`;
  /** 作成日時の欄が無い投稿 */
  const NO_TIME = `e8p-notime-${RUN}`;
  /** 公開範囲の欄が無い古い投稿 */
  const NO_VISIBILITY = `e8p-novis-${RUN}`;
  /** 控えだけが残る投稿 ID（投稿の文書は無い） */
  const GONE = `e8p-gone-${RUN}`;
  const OWN_POSTS = [NEWER, OLDER, NO_TIME, NO_VISIBILITY];
  /** 呼ばれてはいけない口の名前を残す */
  const misuse = [];
  const refuse = (name) => async () => {
    misuse.push(name);
    throw new Error(`E8: ${name} は posts では呼ばない口`);
  };
  const deps = () => ({
    db,
    auth: { getUser: refuse("getUser"), updateUser: refuse("updateUser") },
    photos: { stat: refuse("stat"), list: refuse("list"), copy: refuse("copy"), remove: refuse("remove") },
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: Date.now,
    serverTimestamp: refuse("serverTimestamp"),
  });
  /** 持ち主の一覧の行（作成日時の無い投稿が先頭、ほかは新しい順） */
  const ownLines = () => [
    `  - ${NO_TIME}・作成日時: （無い）・公開範囲: followers・写真: 1 枚`,
    `  - ${NEWER}・作成日時: 2026-12-19 01:00（日本時間）・公開範囲: private・写真: 2 枚`,
    `  - ${NO_VISIBILITY}・作成日時: 2026-12-19 00:00（日本時間）・公開範囲: （無い）（アプリは public と読む）・写真: 1 枚`,
    `  - ${OLDER}・作成日時: 2026-12-18 23:00（日本時間）・公開範囲: public・写真: 1 枚`,
  ];

  before(async () => {
    // 下ごしらえは firebase-admin で直に置く（ルールを通らない）
    const at = (hourUtc) => Timestamp.fromMillis(Date.UTC(2026, 11, 18, hourUtc, 0, 0));
    const image = (name) => ({ storagePath: `posts/${OWNER_P}/public/${name}.jpg` });
    const batch = db.batch();
    batch.set(db.doc(`posts/${NEWER}`), {
      userId: OWNER_P,
      visibility: "private",
      createdAt: at(16),
      images: [image("a"), image("b")],
    });
    batch.set(db.doc(`posts/${OLDER}`), { userId: OWNER_P, visibility: "public", createdAt: at(14), images: [image("c")] });
    batch.set(db.doc(`posts/${NO_TIME}`), { userId: OWNER_P, visibility: "followers", images: [image("d")] });
    batch.set(db.doc(`posts/${NO_VISIBILITY}`), { userId: OWNER_P, createdAt: at(15), images: [image("e")] });
    batch.set(db.doc(`posts/e8p-others-${RUN}`), { userId: OTHER_P, visibility: "public", createdAt: at(17), images: [] });
    batch.set(db.doc(`moderationRecords/${GONE}`), { postId: GONE, ownerId: OWNER_P, originalVisibility: "public", photos: [] });
    await batch.commit();
  });

  test("4.2 E8: 等式だけの問い合わせで、持ち主の投稿 4 件を出す。作成日時の無い投稿も先頭に並び、別の人の投稿は出ない", async () => {
    const { lines, exitCode } = await cmdPosts(deps(), { postId: NEWER, uid: null });
    assert.equal(exitCode, 0);
    assert.deepEqual(lines, [`投稿 ID: ${NEWER}`, `相手（uid）: ${OWNER_P}（投稿の文書の持ち主）`, ...ownLines(), "合計: 4 件"]);
    assert.deepEqual(misuse, []);
  });

  test("4.2 E8（要件 5.3）: 投稿の文書が無く控えだけが残る投稿 ID からも、控えの持ち主の一覧を出す", async () => {
    const { lines, exitCode } = await cmdPosts(deps(), { postId: GONE, uid: null });
    assert.equal(exitCode, 0);
    assert.deepEqual(lines, [
      `投稿 ID: ${GONE}`,
      `相手（uid）: ${OWNER_P}（控えの持ち主（投稿の文書は無い））`,
      ...ownLines(),
      "合計: 4 件",
    ]);
    assert.deepEqual(misuse, []);
  });

  test("4.2 E8: --uid で渡した、投稿の無い人は「合計: 0 件」で 0", async () => {
    const { lines, exitCode } = await cmdPosts(deps(), { postId: null, uid: NOBODY });
    assert.equal(exitCode, 0);
    assert.deepEqual(lines, [`相手（uid）: ${NOBODY}（渡した uid）`, "合計: 0 件"]);
    assert.deepEqual(misuse, []);
  });

  test("4.2 E8: posts の後も、投稿の文書は書き換わっていない（読むだけ）", async () => {
    for (const postId of OWN_POSTS) {
      const snap = await db.doc(`posts/${postId}`).get();
      assert.equal(snap.updateTime.isEqual(snap.createTime), true, postId);
    }
  });
});

// MARK: - 5.2 E4 の土台 隠すトランザクション（道具の hideInTransaction で）
//
// 控えを書くのと、投稿を非公開にするのを、本物のトランザクションで 1 つにする（要件 3.2）。
// 投稿は visibility だけが変わる（createdAt・updatedAt を含むほかの項目は前と同じ・要件 3.5）。
// もう一度流しても、控えにも投稿にも書かない（文書の更新時刻が変わらない・要件 2.8, 3.3）。
// 片方の書き込みが失敗したら、投稿も控えも変わらない。トランザクションの書く口を包んで失敗を差し込む
// （文書の口はそのまま本物に渡すので、トランザクションの外で書いた分は残り、赤になる）。

const { hideInTransaction, ORIGINAL_VISIBILITY_ABSENT } = require("./post-admin");
const { recordFingerprints } = require("./postModerationCore");

describe("5.2 E4 の土台 隠すトランザクション（hideInTransaction）", () => {
  const OWNER_H = `e4h-owner-${RUN}`;
  /** 今の形・公開の投稿 */
  const CURRENT = `e4h-current-${RUN}`;
  /** 公開範囲の欄が無い古い投稿（古い形＝3 段の写真） */
  const OLD = `e4h-old-${RUN}`;
  /** 投稿の書き込みを失敗させる投稿 */
  const FAIL_POST = `e4h-failpost-${RUN}`;
  /** 控えの書き込みを失敗させる投稿 */
  const FAIL_RECORD = `e4h-failrecord-${RUN}`;
  /** restoredAt のある控えが残る投稿（戻した後・後始末の前） */
  const RESTORED = `e4h-restored-${RUN}`;
  /** 差し込む失敗（この試験の中で作った物だけ） */
  const INJECTED = Object.assign(new Error("E4: 差し込んだ失敗"), { code: "e4-injected" });
  /** 呼ばれてはいけない口の名前を残す */
  const misuse = [];
  const refuse = (name) => async () => {
    misuse.push(name);
    throw new Error(`E4: ${name} は隠すトランザクションでは呼ばない口`);
  };
  const deps = (database = db) => ({
    db: database,
    auth: { getUser: refuse("getUser"), updateUser: refuse("updateUser") },
    photos: { stat: refuse("stat"), list: refuse("list"), copy: refuse("copy"), remove: refuse("remove") },
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: () => {
      misuse.push("nowMs");
      return 0;
    },
    serverTimestamp: () => FieldValue.serverTimestamp(),
  });
  /**
   * トランザクションの書く口の 1 つを失敗させる db。読む口と、トランザクションの外の口（collection から先）は本物のまま。
   * @param {(op: string, path: string) => boolean} shouldFail
   */
  const failingDb = (shouldFail) => ({
    collection: (name) => db.collection(name),
    runTransaction: (fn) =>
      db.runTransaction((tx) => {
        const wrapped = {
          get: (ref) => tx.get(ref),
          create: (ref, data) => pass("create", ref, () => tx.create(ref, data)),
          set: (ref, data, ...rest) => pass("set", ref, () => tx.set(ref, data, ...rest)),
          update: (ref, data, ...rest) => pass("update", ref, () => tx.update(ref, data, ...rest)),
        };
        const pass = (op, ref, write) => {
          if (shouldFail(op, ref.path)) throw INJECTED;
          write();
          return wrapped;
        };
        return fn(wrapped);
      }),
  });
  const at = (hourUtc) => Timestamp.fromMillis(Date.UTC(2026, 11, 18, hourUtc, 0, 0));
  /** 今の形・公開の投稿の中身（写真は本体とサムネイル） */
  const currentPost = (postId) => ({
    userId: OWNER_H,
    visibility: "public",
    caption: "E4 の種",
    createdAt: at(14),
    updatedAt: at(15),
    likesCount: 2,
    commentsCount: 1,
    images: [
      { storagePath: `posts/${OWNER_H}/public/${postId}.jpg`, thumbnailStoragePath: `thumbnails/${OWNER_H}/public/${postId}.jpg` },
    ],
  });
  /** 文書の中身から、visibility だけを外した物 */
  const withoutVisibility = (data) => {
    const { visibility: _visibility, ...rest } = data;
    return rest;
  };
  /** 種を置いた後の文書（中身と更新時刻） */
  const seeded = {};

  before(async () => {
    // 下ごしらえは firebase-admin で直に置く（ルールを通らない）
    const batch = db.batch();
    for (const postId of [CURRENT, FAIL_POST, FAIL_RECORD]) batch.set(db.doc(`posts/${postId}`), currentPost(postId));
    batch.set(db.doc(`posts/${OLD}`), {
      userId: OWNER_H,
      caption: "E4 の古い種",
      createdAt: at(13),
      images: [{ storagePath: `posts/${OWNER_H}/${OLD}.jpg`, thumbnailStoragePath: `thumbnails/${OWNER_H}/${OLD}.jpg` }],
    });
    batch.set(db.doc(`posts/${RESTORED}`), { ...currentPost(RESTORED), visibility: "followers" });
    batch.set(db.doc(`moderationRecords/${RESTORED}`), {
      postId: RESTORED,
      ownerId: OWNER_H,
      originalVisibility: "followers",
      hiddenAt: at(16),
      fieldHashes: { caption: "前の指紋の種" },
      photos: [{ path: `posts/${OWNER_H}/public/${RESTORED}.jpg`, state: "moved" }],
      skippedCount: 0,
      restoredAt: at(17),
      reviewResult: "no_violation",
      reviewedAt: at(16),
    });
    await batch.commit();
    for (const postId of [CURRENT, OLD, FAIL_POST, FAIL_RECORD, RESTORED]) {
      const snap = await db.doc(`posts/${postId}`).get();
      seeded[postId] = { data: snap.data(), updateTime: snap.updateTime };
    }
  });

  test("5.2 E4: 控えなし・公開の投稿は、控えを作り、投稿は visibility だけが private になる（createdAt・updatedAt を含むほかは同じ）", async () => {
    const result = await hideInTransaction(deps(), CURRENT);
    assert.equal(result.outcome, "hidden");
    assert.equal(result.record, "created");
    assert.equal(result.madePrivate, true);
    const record = (await db.doc(`moderationRecords/${CURRENT}`).get()).data();
    assert.ok(record.hiddenAt instanceof Timestamp, "hiddenAt がサーバーの時刻でない");
    const { hiddenAt: _hiddenAt, ...rest } = record;
    assert.deepEqual(rest, {
      postId: CURRENT,
      ownerId: OWNER_H,
      originalVisibility: "public",
      fieldHashes: recordFingerprints(seeded[CURRENT].data),
      photos: [
        { path: `posts/${OWNER_H}/public/${CURRENT}.jpg`, state: "planned" },
        { path: `thumbnails/${OWNER_H}/public/${CURRENT}.jpg`, state: "planned" },
      ],
      skippedCount: 0,
    });
    const post = (await db.doc(`posts/${CURRENT}`).get()).data();
    assert.equal(post.visibility, "private");
    assert.deepEqual(withoutVisibility(post), withoutVisibility(seeded[CURRENT].data));
    assert.deepEqual(misuse, []);
  });

  test("5.2 E4（作業 5.2 の決定）: 公開範囲の欄が無い古い投稿は、元の公開範囲を absent と控え、投稿に private を足す。ほかは同じ", async () => {
    const result = await hideInTransaction(deps(), OLD);
    assert.equal(result.record, "created");
    const record = (await db.doc(`moderationRecords/${OLD}`).get()).data();
    assert.equal(record.originalVisibility, ORIGINAL_VISIBILITY_ABSENT);
    assert.deepEqual(record.photos, [
      { path: `posts/${OWNER_H}/${OLD}.jpg`, state: "planned" },
      { path: `thumbnails/${OWNER_H}/${OLD}.jpg`, state: "planned" },
    ]);
    const post = (await db.doc(`posts/${OLD}`).get()).data();
    assert.deepEqual(post, { ...seeded[OLD].data, visibility: "private" });
    assert.deepEqual(misuse, []);
  });

  test("5.2 E4（要件 2.8, 3.3）: もう一度流しても、トランザクションの書く口を 1 回も呼ばない（呼べば失敗する包みで通る）。中身も同じ", async () => {
    // ⚠️ 更新時刻では「書かない」を測れない: エミュレーターでは、同じ値を書き直しても文書の更新時刻が変わらなかった
    //    （2026-12-20 に、もう private でも投稿に書く・変わらなくても控えに書く、の 2 通りに壊して流し、緑のままだった）。
    //    だから、書く口を呼んだら失敗させる包みで流す
    const postBefore = await db.doc(`posts/${CURRENT}`).get();
    const recordBefore = await db.doc(`moderationRecords/${CURRENT}`).get();
    const result = await hideInTransaction(deps(failingDb(() => true)), CURRENT);
    assert.equal(result.record, "kept");
    assert.equal(result.madePrivate, false);
    assert.deepEqual((await db.doc(`posts/${CURRENT}`).get()).data(), postBefore.data());
    assert.deepEqual((await db.doc(`moderationRecords/${CURRENT}`).get()).data(), recordBefore.data());
    assert.deepEqual(misuse, []);
  });

  test("5.2 E4（要件 3.2）: 投稿の書き込みが失敗したら、控えは作られず、投稿も変わらない", async () => {
    const database = failingDb((op, path) => op === "update" && path === `posts/${FAIL_POST}`);
    await assert.rejects(hideInTransaction(deps(database), FAIL_POST), (err) => err === INJECTED);
    assert.equal((await db.doc(`moderationRecords/${FAIL_POST}`).get()).exists, false, "控えだけが残った");
    const post = await db.doc(`posts/${FAIL_POST}`).get();
    assert.equal(post.updateTime.isEqual(seeded[FAIL_POST].updateTime), true, "投稿が書き換わった");
    assert.deepEqual(post.data(), seeded[FAIL_POST].data);
    assert.deepEqual(misuse, []);
  });

  test("5.2 E4（要件 3.2）: 控えの書き込みが失敗したら、投稿は変わらない（控えも無い）", async () => {
    const database = failingDb((op, path) => op !== "update" && path === `moderationRecords/${FAIL_RECORD}`);
    await assert.rejects(hideInTransaction(deps(database), FAIL_RECORD), (err) => err === INJECTED);
    assert.equal((await db.doc(`moderationRecords/${FAIL_RECORD}`).get()).exists, false);
    const post = await db.doc(`posts/${FAIL_RECORD}`).get();
    assert.equal(post.updateTime.isEqual(seeded[FAIL_RECORD].updateTime), true, "投稿だけが書き換わった");
    assert.deepEqual(post.data(), seeded[FAIL_RECORD].data);
    // 対照: 失敗を差し込まなければ、同じ包みでも両方書ける（包みが書く口を落としていない）
    const control = failingDb(() => false);
    assert.equal((await hideInTransaction(deps(control), FAIL_RECORD)).record, "created");
    assert.equal((await db.doc(`moderationRecords/${FAIL_RECORD}`).get()).exists, true);
    assert.equal((await db.doc(`posts/${FAIL_RECORD}`).get()).get("visibility"), "private");
    assert.deepEqual(misuse, []);
  });

  test("5.2 E4: restoredAt のある控えは、新しく隠すものとして書き直す（restoredAt は無くなり、結果の 2 項目は残る。前の写真は置き場所を残して planned に戻す）", async () => {
    const before = (await db.doc(`moderationRecords/${RESTORED}`).get()).data();
    const result = await hideInTransaction(deps(), RESTORED);
    assert.equal(result.record, "rewritten");
    assert.equal(result.madePrivate, true);
    const record = (await db.doc(`moderationRecords/${RESTORED}`).get()).data();
    assert.equal(Object.hasOwn(record, "restoredAt"), false);
    assert.equal(record.reviewResult, "no_violation");
    assert.equal(record.reviewedAt.isEqual(before.reviewedAt), true);
    assert.equal(record.originalVisibility, "followers");
    assert.equal(record.hiddenAt.isEqual(before.hiddenAt), false, "hiddenAt が新しくなっていない");
    assert.deepEqual(record.fieldHashes, recordFingerprints(seeded[RESTORED].data));
    assert.deepEqual(record.photos, [
      { path: `posts/${OWNER_H}/public/${RESTORED}.jpg`, state: "planned" },
      { path: `thumbnails/${OWNER_H}/public/${RESTORED}.jpg`, state: "planned" },
    ]);
    const post = (await db.doc(`posts/${RESTORED}`).get()).data();
    assert.deepEqual(post, { ...seeded[RESTORED].data, visibility: "private" });
    assert.deepEqual(misuse, []);
  });
});

// MARK: - 5.2a E4 の土台 項目の多い投稿でも隠せる（道具の hideInTransaction で）
//
// 控えの指紋は、知っている項目は 1 つずつ、ほかの項目はまとめて 1 つにする（控えを小さく保つため・作業 5.2a）。
// 小さな項目をたくさん持つ投稿でも、控えを作って非公開にできることを、本物のトランザクションで見る。

describe("5.2a E4 の土台 項目の多い投稿でも隠せる（hideInTransaction）", () => {
  const OWNER_M = `e4m-owner-${RUN}`;
  const MANY = `e4m-many-${RUN}`;
  /** 足す小さな項目の数 */
  const EXTRA_FIELDS = 16000;
  const misuse = [];
  const refuse = (name) => async () => {
    misuse.push(name);
    throw new Error(`E4: ${name} は隠すトランザクションでは呼ばない口`);
  };
  const deps = () => ({
    db,
    auth: { getUser: refuse("getUser"), updateUser: refuse("updateUser") },
    photos: { stat: refuse("stat"), list: refuse("list"), copy: refuse("copy"), remove: refuse("remove") },
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: () => {
      misuse.push("nowMs");
      return 0;
    },
    serverTimestamp: () => FieldValue.serverTimestamp(),
  });
  let seededData;

  before(async () => {
    // 下ごしらえは firebase-admin で直に置く（ルールを通らない）
    const data = {
      userId: OWNER_M,
      visibility: "public",
      caption: "E4 の項目の多い種",
      createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 18, 14, 0, 0)),
      images: [{ storagePath: `posts/${OWNER_M}/public/${MANY}.jpg` }],
    };
    for (let i = 0; i < EXTRA_FIELDS; i++) data[`x${String(i).padStart(5, "0")}`] = true;
    await db.doc(`posts/${MANY}`).set(data);
    seededData = (await db.doc(`posts/${MANY}`).get()).data();
  });

  test("5.2a E4: 小さな項目を 16,000 個持つ投稿でも、控えを作って非公開にできる。控えの指紋は、知っている項目とまとめた 1 つだけ", async () => {
    const result = await hideInTransaction(deps(), MANY);
    assert.equal(result.outcome, "hidden");
    assert.equal(result.record, "created");
    const record = (await db.doc(`moderationRecords/${MANY}`).get()).data();
    assert.ok(Object.keys(record.fieldHashes).length <= 26, "控えの指紋が、項目の数だけ増えた");
    const post = (await db.doc(`posts/${MANY}`).get()).data();
    assert.equal(post.visibility, "private");
    assert.equal(Object.keys(post).length, Object.keys(seededData).length);
    assert.deepEqual(misuse, []);
  });
});

// MARK: - 5.3 E4 の土台 hide の仕上げ（道具の cmdHide で）
//
// 本物の Firestore と Storage で、隠す → 写真を移す → 控えの state を書く → 読み直す → 数え直す、を通す（作業 5.3）。
// 数え直しは隠した後に流れるので、publicProfiles の postsCount は、隠した投稿を公開に数えない値になる。
// もう一度流しても、トランザクションの書く口と、写真の写す・消す口を 1 回も呼ばない（呼べば失敗する包みで通る）。
// ⚠️ 更新時刻では「書かない」を測れない（エミュレーターは、同じ値を書き直しても更新時刻が変わらない）ので、包みで見る。

const { cmdHide } = require("./post-admin");

describe("5.3 E4 の土台 hide の仕上げ（cmdHide）", () => {
  const OWNER_D = `e4d-owner-${RUN}`;
  /** 隠す投稿（今の形の写真 2 枚＝本体とサムネイル・公開） */
  const HIDE_D = `e4d-hide-${RUN}`;
  /** 同じ持ち主の、もう 1 件の公開の投稿（隠さない） */
  const OTHER_D = `e4d-other-${RUN}`;
  const PATHS = [`posts/${OWNER_D}/public/${HIDE_D}.jpg`, `thumbnails/${OWNER_D}/public/${HIDE_D}.jpg`];
  /** 元の場所 → 運営だけの場所（uid の段を抜いて moderation/{uid}/{postId}/ の下へ） */
  const heldOf = (path) => `moderation/${OWNER_D}/${HIDE_D}/${path.replace(`/${OWNER_D}/`, "/")}`;
  /** 差し込む失敗（この試験の中で作った物だけ） */
  const INJECTED = Object.assign(new Error("5.3: 差し込んだ失敗"), { code: "e4d-injected" });
  const misuse = [];
  const refuse = (name) => async () => {
    misuse.push(name);
    throw new Error(`5.3: ${name} は hide では呼ばない口`);
  };
  const gateway = createPostPhotoGateway({ bucket });
  const deps = ({ database = db, photos = gateway } = {}) => ({
    db: database,
    auth: { getUser: refuse("getUser"), updateUser: refuse("updateUser") },
    photos,
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: () => {
      misuse.push("nowMs");
      return 0;
    },
    serverTimestamp: () => FieldValue.serverTimestamp(),
  });
  /** トランザクションの書く口を呼んだら失敗させる db（読む口と、トランザクションの外の口は本物のまま） */
  const noTxWriteDb = {
    collection: (name) => db.collection(name),
    runTransaction: (fn) =>
      db.runTransaction((tx) => {
        const fail = () => {
          throw INJECTED;
        };
        return fn({ get: (ref) => tx.get(ref), create: fail, set: fail, update: fail });
      }),
  };
  /** 写す・消す口を呼んだら失敗させるゲートウェイ（読む口は本物のまま） */
  const readOnlyGateway = {
    stat: (path) => gateway.stat(path),
    list: refuse("list"),
    copy: async () => {
      throw INJECTED;
    },
    remove: async () => {
      throw INJECTED;
    },
  };
  /** 種を置いた後の投稿の中身 */
  let seededPost;

  before(async () => {
    // 写真は、アプリが置いた写真に見立てる（鍵つき）
    for (const path of PATHS) {
      await bucket.file(path).save(JPEG, {
        resumable: false,
        contentType: "image/jpeg",
        metadata: { metadata: { firebaseStorageDownloadTokens: TOKEN } },
      });
    }
    // 文書は firebase-admin で直に置く（ルールを通らない）
    const batch = db.batch();
    batch.set(db.doc(`posts/${HIDE_D}`), {
      userId: OWNER_D,
      visibility: "public",
      caption: "5.3 の種",
      createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 18, 14, 0, 0)),
      images: [{ storagePath: PATHS[0], thumbnailStoragePath: PATHS[1] }],
    });
    batch.set(db.doc(`posts/${OTHER_D}`), { userId: OWNER_D, visibility: "public", caption: "5.3 の隠さない種" });
    batch.set(db.doc(`users/${OWNER_D}`), { postsCount: 40, bio: "5.3 の種" });
    batch.set(db.doc(`publicProfiles/${OWNER_D}`), { postsCount: 41, displayName: "5.3 の種" });
    await batch.commit();
    seededPost = (await db.doc(`posts/${HIDE_D}`).get()).data();
  });

  test("5.3 E4: 隠して写真 2 枚を運営だけの場所へ移し、控えに moved と書き、投稿数を隠した後の公開範囲で数え直して 0", async () => {
    const { lines, exitCode } = await cmdHide(deps(), { postId: HIDE_D });
    assert.equal(exitCode, 0, lines.join("\n"));
    assert.ok(lines.includes("まだのこと: 無い"));
    assert.ok(
      lines.includes(
        "読み直した結果（元の場所と運営だけの場所を、もう一度読んだ）: 運営だけの場所にある 2 枚・元の場所に残っている 0 枚・どちらにも無い 0 枚"
      )
    );
    // 投稿は visibility だけが変わる
    assert.deepEqual((await db.doc(`posts/${HIDE_D}`).get()).data(), { ...seededPost, visibility: "private" });
    // 控えは写真ごとに moved
    const record = (await db.doc(`moderationRecords/${HIDE_D}`).get()).data();
    assert.deepEqual(
      record.photos,
      PATHS.map((path) => ({ path, state: "moved" }))
    );
    // 写真: 元の場所に無く、運営だけの場所にある（生の鍵は付いていない）
    for (const path of PATHS) {
      assert.equal((await bucket.file(path).exists())[0], false, path);
      const [meta] = await bucket.file(heldOf(path)).getMetadata();
      assert.equal(meta.metadata?.firebaseStorageDownloadTokens, undefined, path);
      assert.equal(meta.metadata?.heldDownloadTokens, TOKEN, path);
    }
    // 投稿数: 全部 2・公開だけ 1（隠した投稿は公開に数えない＝数え直しが隠した後に流れた）
    assert.deepEqual((await db.doc(`users/${OWNER_D}`).get()).data(), { postsCount: 2, bio: "5.3 の種" });
    assert.deepEqual((await db.doc(`publicProfiles/${OWNER_D}`).get()).data(), { postsCount: 1, displayName: "5.3 の種" });
    assert.deepEqual(misuse, []);
  });

  test("5.3 E4（要件 2.8）: もう一度流しても、トランザクションの書く口も、写真の写す・消す口も呼ばずに 0。中身も同じ", async () => {
    const postBefore = (await db.doc(`posts/${HIDE_D}`).get()).data();
    const recordBefore = (await db.doc(`moderationRecords/${HIDE_D}`).get()).data();
    const { lines, exitCode } = await cmdHide(deps({ database: noTxWriteDb, photos: readOnlyGateway }), { postId: HIDE_D });
    assert.equal(exitCode, 0, lines.join("\n"));
    assert.ok(lines.includes("  - 控えの写真ごとの状態: 書くものは無かった"));
    assert.deepEqual((await db.doc(`posts/${HIDE_D}`).get()).data(), postBefore);
    assert.deepEqual((await db.doc(`moderationRecords/${HIDE_D}`).get()).data(), recordBefore);
    assert.equal((await db.doc(`publicProfiles/${OWNER_D}`).get()).get("postsCount"), 1);
    assert.deepEqual(misuse, []);
  });

  test("5.3 E4（対照）: 写真が元の場所に戻されていれば、同じ包みでは写せずに「まだ」で 1（包みが写す口を落としていない）", async () => {
    // 1 枚目を元の場所に置き直す（運営だけの場所にも残っている＝中身は同じ・元の鍵つき）
    await bucket.file(PATHS[0]).save(JPEG, {
      resumable: false,
      contentType: "image/jpeg",
      metadata: { metadata: { firebaseStorageDownloadTokens: TOKEN } },
    });
    const { lines, exitCode } = await cmdHide(deps({ photos: readOnlyGateway }), { postId: HIDE_D });
    assert.equal(exitCode, 1);
    assert.ok(lines.some((line) => line.startsWith(`  - ${PATHS[0]}: `)), lines.join("\n"));
    // 包みを外せば、続きから移して 0
    const again = await cmdHide(deps(), { postId: HIDE_D });
    assert.equal(again.exitCode, 0, again.lines.join("\n"));
    assert.equal((await bucket.file(PATHS[0]).exists())[0], false);
    assert.deepEqual(misuse, []);
  });
});

// MARK: - 5.4 E4 の前半 takedown（道具の cmdTakedown で）
//
// 本物の Firestore と Storage で、隠す → 止める → 写真を移す → 数え直す → 通報を読む、を通す（作業 5.4）。
// Auth は偽物（エミュレーターに Auth は立てない・design.md の「エミュレーター」）。
// 止める書き込みと写真を写す口を失敗させてから同じ 1 行をもう一度流し、まだのこと（止める・写真）だけを行うことを見る。
// 済んだ後にもう一度流しても、トランザクションの書く口・写真の写す・消す口・updateUser を 1 回も呼ばない（呼べば失敗する包みで通る）。
// ⚠️ 更新時刻では「書かない」を測れない（エミュレーターは、同じ値を書き直しても更新時刻が変わらない）ので、包みで見る。

const { cmdTakedown } = require("./post-admin");

describe("5.4 E4 の前半 takedown（cmdTakedown）", () => {
  const OWNER_T = `e4t-owner-${RUN}`;
  /** 隠して止める投稿（今の形の写真 2 枚＝本体とサムネイル・公開） */
  const TAKE_T = `e4t-take-${RUN}`;
  /** 同じ持ち主の、もう 1 件の公開の投稿（隠さない） */
  const OTHER_T = `e4t-other-${RUN}`;
  /** 文書の無い投稿 ID（通報だけがある＝断る側の落ち先） */
  const MISSING_T = `e4t-missing-${RUN}`;
  /** 通報に書かれた、持ち主と違う投稿者（出力に出ないことを見る） */
  const REPORTED_OTHER = `e4t-reported-${RUN}`;
  const PATHS = [`posts/${OWNER_T}/public/${TAKE_T}.jpg`, `thumbnails/${OWNER_T}/public/${TAKE_T}.jpg`];
  /** 元の場所 → 運営だけの場所（uid の段を抜いて moderation/{uid}/{postId}/ の下へ） */
  const heldOf = (path) => `moderation/${OWNER_T}/${TAKE_T}/${path.replace(`/${OWNER_T}/`, "/")}`;
  /** 差し込む失敗（この試験の中で作った物だけ） */
  const INJECTED = Object.assign(new Error("5.4: 差し込んだ失敗"), { code: "e4t-injected" });
  const misuse = [];
  const refuse = (name) => async () => {
    misuse.push(name);
    throw new Error(`5.4: ${name} は takedown では呼ばない口`);
  };
  const gateway = createPostPhotoGateway({ bucket });

  /** 偽の Auth のアカウント（持ち主のものだけ）と、口の呼ばれた記録 */
  const account = { disabled: false };
  const authCalls = [];
  const userNotFound = () => Object.assign(new Error("5.4: 無いアカウント"), { code: "auth/user-not-found" });
  const fakeAuth = {
    async getUser(uid) {
      authCalls.push(`getUser ${uid}`);
      if (uid !== OWNER_T) throw userNotFound();
      return { uid, disabled: account.disabled };
    },
    async updateUser(uid, props) {
      authCalls.push(`updateUser ${uid} ${JSON.stringify(props)}`);
      if (uid !== OWNER_T) throw userNotFound();
      account.disabled = props.disabled;
      return { uid };
    },
  };
  /** updateUser を呼んだら失敗させる Auth（読む口は fakeAuth のまま） */
  const noUpdateAuth = {
    getUser: (uid) => fakeAuth.getUser(uid),
    async updateUser(uid, props) {
      authCalls.push(`updateUser ${uid} ${JSON.stringify(props)}`);
      throw INJECTED;
    },
  };
  /** トランザクションの書く口を呼んだら失敗させる db（読む口と、トランザクションの外の口は本物のまま） */
  const noTxWriteDb = {
    collection: (name) => db.collection(name),
    runTransaction: (fn) =>
      db.runTransaction((tx) => {
        const fail = () => {
          throw INJECTED;
        };
        return fn({ get: (ref) => tx.get(ref), create: fail, set: fail, update: fail });
      }),
  };
  /** 写す・消す口を呼んだら失敗させるゲートウェイ（読む口は本物のまま） */
  const readOnlyGateway = {
    stat: (path) => gateway.stat(path),
    list: refuse("list"),
    copy: async () => {
      throw INJECTED;
    },
    remove: async () => {
      throw INJECTED;
    },
  };
  const deps = ({ database = db, photos = gateway, auth = fakeAuth } = {}) => ({
    db: database,
    auth,
    photos,
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: () => Date.UTC(2026, 11, 20, 3, 0, 0),
    serverTimestamp: () => FieldValue.serverTimestamp(),
  });
  /** 種を置いた後の投稿の中身 */
  let seededPost;

  before(async () => {
    // 写真は、アプリが置いた写真に見立てる（鍵つき）
    for (const path of PATHS) {
      await bucket.file(path).save(JPEG, {
        resumable: false,
        contentType: "image/jpeg",
        metadata: { metadata: { firebaseStorageDownloadTokens: TOKEN } },
      });
    }
    // 文書と通報は firebase-admin で直に置く（ルールを通らない）
    const batch = db.batch();
    batch.set(db.doc(`posts/${TAKE_T}`), {
      userId: OWNER_T,
      visibility: "public",
      caption: "5.4 の種",
      createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 19, 14, 0, 0)),
      images: [{ storagePath: PATHS[0], thumbnailStoragePath: PATHS[1] }],
    });
    batch.set(db.doc(`posts/${OTHER_T}`), { userId: OWNER_T, visibility: "public", caption: "5.4 の隠さない種" });
    batch.set(db.doc(`users/${OWNER_T}`), { postsCount: 40, bio: "5.4 の種" });
    batch.set(db.doc(`publicProfiles/${OWNER_T}`), { postsCount: 41, displayName: "5.4 の種" });
    batch.set(db.doc(`reports/e4t-report-same-${RUN}`), { postId: TAKE_T, reportedUserId: OWNER_T, reason: "spam" });
    batch.set(db.doc(`reports/e4t-report-other-${RUN}`), { postId: TAKE_T, reportedUserId: REPORTED_OTHER, reason: "spam" });
    // 文書の無い投稿への通報（持ち主を書いてある＝通報から相手を決めれば、持ち主のアカウントに触れる）
    batch.set(db.doc(`reports/e4t-report-missing-${RUN}`), { postId: MISSING_T, reportedUserId: OWNER_T, reason: "spam" });
    await batch.commit();
    seededPost = (await db.doc(`posts/${TAKE_T}`).get()).data();
  });

  test("5.4 E4（途中で失敗させる・要件 2.3, 2.7）: 止める書き込みと写真を写す口が失敗しても、隠して控えを作り、「まだ」と続きからの 1 行を出して 1", async () => {
    const { lines, exitCode } = await cmdTakedown(deps({ photos: readOnlyGateway, auth: noUpdateAuth }), { postId: TAKE_T });
    assert.equal(exitCode, 1, lines.join("\n"));
    assert.ok(lines.some((line) => line.startsWith("  - アカウント: 止められなかった（")), lines.join("\n"));
    assert.ok(lines.includes(`  続きから（同じ 1 行をもう一度）: node scripts/post-admin.js takedown ${TAKE_T}`));
    // 投稿は visibility だけが変わる・控えは作られて写真は planned のまま・写真は元の場所・アカウントは使えるまま
    assert.deepEqual((await db.doc(`posts/${TAKE_T}`).get()).data(), { ...seededPost, visibility: "private" });
    const record = (await db.doc(`moderationRecords/${TAKE_T}`).get()).data();
    assert.deepEqual(
      record.photos,
      PATHS.map((path) => ({ path, state: "planned" }))
    );
    for (const path of PATHS) {
      assert.equal((await bucket.file(path).exists())[0], true, path);
      assert.equal((await bucket.file(heldOf(path)).exists())[0], false, path);
    }
    assert.equal(account.disabled, false);
    // 通報に書かれた投稿者との食い違いは、件数だけ（値は出さない・要件 2.6）。止めようとした相手は持ち主
    assert.ok(
      // 止められなかった回でも、止めた体の文にしない
      lines.includes("⚠️ 通報に書かれた投稿者が、持ち主と違う通報: 1 件（値は出さない。相手にしたのは投稿の文書の持ち主だけ）"),
      lines.join("\n")
    );
    assert.equal(
      lines.some((line) => line.includes(REPORTED_OTHER)),
      false
    );
    assert.deepEqual(authCalls, [`getUser ${OWNER_T}`, `updateUser ${OWNER_T} {"disabled":true}`]);
    assert.deepEqual(misuse, []);
  });

  test("5.4 E4（同じ 1 行をもう一度・要件 2.8）: まだのこと（止める・写真を移す）だけを行って 0。控えの最初の値は変わらない", async () => {
    const recordBefore = (await db.doc(`moderationRecords/${TAKE_T}`).get()).data();
    const callsBefore = authCalls.length;
    const { lines, exitCode } = await cmdTakedown(deps(), { postId: TAKE_T });
    assert.equal(exitCode, 0, lines.join("\n"));
    assert.ok(lines.includes("  - 控え: もうあった（最初の控えは書き換えていない）"));
    assert.ok(lines.includes("  - アカウント: 止めた"));
    assert.ok(lines.includes("まだのこと: 無い"));
    assert.deepEqual(authCalls.slice(callsBefore), [`getUser ${OWNER_T}`, `updateUser ${OWNER_T} {"disabled":true}`]);
    assert.equal(account.disabled, true);
    // 控え: 最初の値（元の公開範囲・隠した日時・指紋）はそのまま、写真は moved
    assert.deepEqual((await db.doc(`moderationRecords/${TAKE_T}`).get()).data(), {
      ...recordBefore,
      photos: PATHS.map((path) => ({ path, state: "moved" })),
    });
    // 写真: 元の場所に無く、運営だけの場所にある（生の鍵は付いていない）
    for (const path of PATHS) {
      assert.equal((await bucket.file(path).exists())[0], false, path);
      const [meta] = await bucket.file(heldOf(path)).getMetadata();
      assert.equal(meta.metadata?.firebaseStorageDownloadTokens, undefined, path);
      assert.equal(meta.metadata?.heldDownloadTokens, TOKEN, path);
    }
    // 投稿は visibility だけ・投稿数は全部 2・公開だけ 1（隠した投稿は公開に数えない）
    assert.deepEqual((await db.doc(`posts/${TAKE_T}`).get()).data(), { ...seededPost, visibility: "private" });
    assert.deepEqual((await db.doc(`users/${OWNER_T}`).get()).data(), { postsCount: 2, bio: "5.4 の種" });
    assert.deepEqual((await db.doc(`publicProfiles/${OWNER_T}`).get()).data(), { postsCount: 1, displayName: "5.4 の種" });
    assert.deepEqual(misuse, []);
  });

  test("5.4 E4（済んだ後にもう一度・要件 2.8）: トランザクションの書く口・写す・消す口・updateUser を呼ばずに 0。中身も同じ", async () => {
    const postBefore = (await db.doc(`posts/${TAKE_T}`).get()).data();
    const recordBefore = (await db.doc(`moderationRecords/${TAKE_T}`).get()).data();
    const callsBefore = authCalls.length;
    const { lines, exitCode } = await cmdTakedown(
      deps({ database: noTxWriteDb, photos: readOnlyGateway, auth: noUpdateAuth }),
      { postId: TAKE_T }
    );
    assert.equal(exitCode, 0, lines.join("\n"));
    assert.ok(lines.includes("  - アカウント: もう止めてあった（書いていない）"));
    assert.ok(lines.includes("  - 控えの写真ごとの状態: 書くものは無かった"));
    assert.deepEqual(authCalls.slice(callsBefore), [`getUser ${OWNER_T}`]);
    assert.deepEqual((await db.doc(`posts/${TAKE_T}`).get()).data(), postBefore);
    assert.deepEqual((await db.doc(`moderationRecords/${TAKE_T}`).get()).data(), recordBefore);
    assert.equal((await db.doc(`publicProfiles/${OWNER_T}`).get()).get("postsCount"), 1);
    assert.deepEqual(misuse, []);
  });

  test("5.4 E4（対照）: アカウントを使える状態に戻すと、同じ包みでは止められずに 1（包みが updateUser を落としていない）。包みを外せば止めて 0", async () => {
    account.disabled = false;
    const wrapped = await cmdTakedown(deps({ database: noTxWriteDb, photos: readOnlyGateway, auth: noUpdateAuth }), {
      postId: TAKE_T,
    });
    assert.equal(wrapped.exitCode, 1);
    assert.ok(wrapped.lines.some((line) => line.startsWith("  - アカウント: 止められなかった（")), wrapped.lines.join("\n"));
    assert.equal(account.disabled, false);
    const again = await cmdTakedown(deps(), { postId: TAKE_T });
    assert.equal(again.exitCode, 0, again.lines.join("\n"));
    assert.equal(account.disabled, true);
    assert.deepEqual(misuse, []);
  });

  test("5.4（断る側・投稿が無い・要件 2.5, 11.8）: 通報に持ち主が書かれていても、隠さず止めず（getUser・updateUser 0 回）、控えも作らずに 1。対照は上の 2 本目", async () => {
    const callsBefore = authCalls.length;
    const { lines, exitCode } = await cmdTakedown(deps(), { postId: MISSING_T });
    assert.equal(exitCode, 1);
    assert.deepEqual(lines, [
      `投稿 ID: ${MISSING_T}`,
      "投稿の文書が無いので、何も隠さず、何も止めない（隠すのも止めるのも、投稿の文書の持ち主だけから決める）",
      "  投稿 ID を確かめる",
    ]);
    assert.deepEqual(authCalls.slice(callsBefore), []);
    assert.equal((await db.doc(`moderationRecords/${MISSING_T}`).get()).exists, false);
    assert.equal((await db.doc(`posts/${MISSING_T}`).get()).exists, false);
    assert.deepEqual(misuse, []);
  });
});

// MARK: - 6.2 E4 の後半 restore（道具の cmdRestore で）
//
// 本物の Firestore と Storage で、takedown → もう一度 → restore を通し、文書が隠す前と全部同じ（createdAt・updatedAt を含む）・
// 控えと運営だけの場所が 0 になることを見る（作業 6.2・E4）。途中（公開範囲のトランザクション・後始末の消す口）で失敗させてから、
// 同じ 1 行で続きから動くことも見る。visibility の欄が無い古い投稿（古い形の写真）は、hide → restore で欄の無いまま戻る。
// Auth は偽物。restore は Auth に 1 回も触れない（呼べば失敗する偽物で通る）。
// ⚠️ 更新時刻では「書かない」を測れない（エミュレーターは、同じ値を書き直しても更新時刻が変わらない）ので、包みで見る。

const { cmdRestore } = require("./post-admin");

describe("6.2 E4 の後半 restore（cmdRestore）", () => {
  const OWNER_R = `e4r-owner-${RUN}`;
  /** takedown → restore する投稿（今の形の写真 2 枚＝本体とサムネイル・公開・createdAt と updatedAt つき） */
  const TAKE_R = `e4r-take-${RUN}`;
  /** visibility の欄が無い古い投稿（古い形の写真 1 枚）。hide → restore で欄の無いまま戻る */
  const OLD_R = `e4r-old-${RUN}`;
  /** 同じ持ち主の、もう 1 件の公開の投稿（隠さない） */
  const OTHER_R = `e4r-other-${RUN}`;
  const PATHS = [`posts/${OWNER_R}/public/${TAKE_R}.jpg`, `thumbnails/${OWNER_R}/public/${TAKE_R}.jpg`];
  /** 古い形（公開範囲の段が無い 3 段） */
  const OLD_PATH = `posts/${OWNER_R}/${OLD_R}.jpg`;
  /** 元の場所 → 運営だけの場所（uid の段を抜いて moderation/{uid}/{postId}/ の下へ） */
  const heldOf = (postId, path) => `moderation/${OWNER_R}/${postId}/${path.replace(`/${OWNER_R}/`, "/")}`;
  /** 差し込む失敗（この試験の中で作った物だけ） */
  const INJECTED = Object.assign(new Error("6.2: 差し込んだ失敗"), { code: "e4r-injected" });
  const gateway = createPostPhotoGateway({ bucket });

  /** 偽の Auth（takedown の止める手だけが使う）と、口の呼ばれた記録 */
  const account = { disabled: false };
  const authCalls = [];
  const fakeAuth = {
    async getUser(uid) {
      authCalls.push(`getUser ${uid}`);
      return { uid, disabled: account.disabled };
    },
    async updateUser(uid, props) {
      authCalls.push(`updateUser ${uid} ${JSON.stringify(props)}`);
      account.disabled = props.disabled;
      return { uid };
    },
  };
  /** 呼んだら記録して失敗する Auth（restore は Auth に触れない） */
  const noAuth = {
    async getUser(uid) {
      authCalls.push(`restore が getUser ${uid}`);
      throw INJECTED;
    },
    async updateUser(uid) {
      authCalls.push(`restore が updateUser ${uid}`);
      throw INJECTED;
    },
  };
  /** トランザクションの書く口を呼んだら失敗させる db（読む口と、トランザクションの外の口は本物のまま） */
  const txFailDb = (failOps) => ({
    collection: (name) => db.collection(name),
    runTransaction: (fn) =>
      db.runTransaction((tx) => {
        const pass = (op) => (...args) => {
          if (failOps.includes(op)) throw INJECTED;
          return tx[op](...args);
        };
        return fn({ get: (ref) => tx.get(ref), create: pass("create"), set: pass("set"), update: pass("update"), delete: pass("delete") });
      }),
  });
  /** 写す・消す口を呼んだら失敗させるゲートウェイ（読む口と一覧は本物のまま） */
  const gatewayFailing = (failOps) => ({
    stat: (path) => gateway.stat(path),
    list: (prefix) => gateway.list(prefix),
    copy: (...args) => (failOps.includes("copy") ? Promise.reject(INJECTED) : gateway.copy(...args)),
    remove: (...args) => (failOps.includes("remove") ? Promise.reject(INJECTED) : gateway.remove(...args)),
  });
  const deps = ({ database = db, photos = gateway, auth = noAuth } = {}) => ({
    db: database,
    auth,
    photos,
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: () => Date.UTC(2026, 11, 25, 3, 0, 0),
    serverTimestamp: () => FieldValue.serverTimestamp(),
    deleteField: () => FieldValue.delete(),
  });
  /** 運営だけの場所の、その投稿の分の件数 */
  const heldCount = async (postId) => (await bucket.getFiles({ prefix: `moderation/${OWNER_R}/${postId}/` }))[0].length;
  /** 写真が元の場所にあり、前の鍵（生の鍵・前の値）で同じ中身が読めることを確かめる */
  const assertReadableAgain = async (path) => {
    const [meta] = await bucket.file(path).getMetadata();
    assert.equal(meta.metadata?.firebaseStorageDownloadTokens, TOKEN, path);
    assert.equal(meta.metadata?.heldDownloadTokens, undefined, path);
    const opened = await openUrl(path, TOKEN);
    assert.equal(opened.status, 200, path);
    assert.deepEqual(opened.body, JPEG, path);
  };
  /** 種を置いた後の投稿の中身 */
  let seededPost;
  let seededOld;

  before(async () => {
    // 写真は、アプリが置いた写真に見立てる（鍵つき）
    for (const path of [...PATHS, OLD_PATH]) {
      await bucket.file(path).save(JPEG, {
        resumable: false,
        contentType: "image/jpeg",
        metadata: { metadata: { firebaseStorageDownloadTokens: TOKEN } },
      });
    }
    // 文書と通報は firebase-admin で直に置く（ルールを通らない）
    const batch = db.batch();
    batch.set(db.doc(`posts/${TAKE_R}`), {
      userId: OWNER_R,
      visibility: "public",
      caption: "6.2 の種",
      createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 24, 14, 0, 0)),
      updatedAt: Timestamp.fromMillis(Date.UTC(2026, 11, 24, 15, 30, 0)),
      likesCount: 3,
      images: [{ storagePath: PATHS[0], thumbnailStoragePath: PATHS[1] }],
    });
    batch.set(db.doc(`posts/${OLD_R}`), {
      userId: OWNER_R,
      caption: "6.2 の古い種",
      createdAt: Timestamp.fromMillis(Date.UTC(2025, 11, 1, 3, 0, 0)),
      images: [{ storagePath: OLD_PATH }],
    });
    batch.set(db.doc(`posts/${OTHER_R}`), { userId: OWNER_R, visibility: "public", caption: "6.2 の隠さない種" });
    batch.set(db.doc(`users/${OWNER_R}`), { postsCount: 40, bio: "6.2 の種" });
    batch.set(db.doc(`publicProfiles/${OWNER_R}`), { postsCount: 41, displayName: "6.2 の種" });
    batch.set(db.doc(`reports/e4r-report-${RUN}`), { postId: TAKE_R, reportedUserId: OWNER_R, reason: "spam" });
    await batch.commit();
    seededPost = (await db.doc(`posts/${TAKE_R}`).get()).data();
    seededOld = (await db.doc(`posts/${OLD_R}`).get()).data();
  });

  test("6.2 E4（隠す）: takedown → もう一度 で、写真 2 枚が運営だけの場所へ移り、投稿は private・アカウントは止まる（restore の前提）", async () => {
    const first = await cmdTakedown(deps({ auth: fakeAuth }), { postId: TAKE_R });
    assert.equal(first.exitCode, 0, first.lines.join("\n"));
    const again = await cmdTakedown(deps({ auth: fakeAuth }), { postId: TAKE_R });
    assert.equal(again.exitCode, 0, again.lines.join("\n"));
    assert.deepEqual((await db.doc(`posts/${TAKE_R}`).get()).data(), { ...seededPost, visibility: "private" });
    assert.equal(await heldCount(TAKE_R), 2);
    for (const path of PATHS) assert.equal((await bucket.file(path).exists())[0], false, path);
    assert.equal(account.disabled, true);
  });

  test("6.2 E4（公開範囲のトランザクションの失敗）: 写真は元の場所へ戻すが、公開範囲は変えずに「まだ」で 1。先と控えは残る", async () => {
    const callsBefore = authCalls.length;
    const { lines, exitCode } = await cmdRestore(deps({ database: txFailDb(["update"]) }), { postId: TAKE_R, accept: null });
    assert.equal(exitCode, 1, lines.join("\n"));
    assert.ok(lines.includes("  - 公開範囲: 戻せなかった（e4r-injected。写真は元の場所にそろっている）"), lines.join("\n"));
    assert.ok(lines.includes(`  続きから（同じ 1 行をもう一度）: node scripts/post-admin.js restore ${TAKE_R}`));
    // 投稿は隠したまま・控えに restoredAt は無い・写真は元の場所にも先にもある
    assert.deepEqual((await db.doc(`posts/${TAKE_R}`).get()).data(), { ...seededPost, visibility: "private" });
    assert.equal((await db.doc(`moderationRecords/${TAKE_R}`).get()).get("restoredAt"), undefined);
    for (const path of PATHS) await assertReadableAgain(path);
    assert.equal(await heldCount(TAKE_R), 2);
    assert.deepEqual(authCalls.slice(callsBefore), []);
  });

  test("6.2 E4（後始末の消す口の失敗）: 公開範囲と restoredAt は書けたが、先を消せずに控えを残して 1。投稿は隠す前と全部同じ", async () => {
    const callsBefore = authCalls.length;
    const { lines, exitCode } = await cmdRestore(deps({ photos: gatewayFailing(["copy", "remove"]) }), {
      postId: TAKE_R,
      accept: null,
    });
    assert.equal(exitCode, 1, lines.join("\n"));
    assert.ok(lines.includes("  - 公開範囲: public に戻した"), lines.join("\n"));
    assert.ok(
      lines.includes(
        "読み直した結果（運営だけの場所と控えを、もう一度読んだ）: 運営だけの場所に残っている 2 件・控え: ある（「まだ」が済むまで消さない）"
      ),
      lines.join("\n")
    );
    // 写真は前の回で元の場所にそろっていた（写す口を失敗させても通った＝写していない）
    assert.deepEqual((await db.doc(`posts/${TAKE_R}`).get()).data(), seededPost);
    const record = (await db.doc(`moderationRecords/${TAKE_R}`).get()).data();
    assert.ok(record.restoredAt instanceof Timestamp);
    assert.equal(await heldCount(TAKE_R), 2);
    // 投稿数は戻した後の公開範囲で数え直した（全部 3・公開だけ 2。古い投稿は欄が無いので公開に数えない）
    assert.deepEqual((await db.doc(`users/${OWNER_R}`).get()).data(), { postsCount: 3, bio: "6.2 の種" });
    assert.deepEqual((await db.doc(`publicProfiles/${OWNER_R}`).get()).data(), { postsCount: 2, displayName: "6.2 の種" });
    assert.deepEqual(authCalls.slice(callsBefore), []);
  });

  test("6.2 E4（同じ 1 行をもう一度＝後始末だけ）: 投稿にも公開範囲にも書かず、先と控えを消して 0。文書は隠す前と全部同じ・控えと運営だけの場所は 0", async () => {
    const callsBefore = authCalls.length;
    const { lines, exitCode } = await cmdRestore(deps({ database: txFailDb(["create", "set", "update"]), photos: gatewayFailing(["copy"]) }), {
      postId: TAKE_R,
      accept: null,
    });
    assert.equal(exitCode, 0, lines.join("\n"));
    assert.ok(lines.includes("  - 公開範囲: もう戻してあった（戻した後の後始末の続き）"));
    assert.ok(lines.includes("  - 控え: 消した"));
    assert.deepEqual((await db.doc(`posts/${TAKE_R}`).get()).data(), seededPost);
    assert.equal((await db.doc(`moderationRecords/${TAKE_R}`).get()).exists, false);
    assert.equal(await heldCount(TAKE_R), 0);
    for (const path of PATHS) await assertReadableAgain(path);
    // アカウントは止めたまま（restore と unstop は別・要件 3.8）
    assert.equal(account.disabled, true);
    assert.deepEqual(authCalls.slice(callsBefore), []);
  });

  test("6.2 E4（済んだ後にもう一度）: 控えが無いので、何も書かず・写さず・消さずに「戻すものは無い」で 0", async () => {
    const { lines, exitCode } = await cmdRestore(
      deps({ database: txFailDb(["create", "set", "update", "delete"]), photos: gatewayFailing(["copy", "remove"]) }),
      { postId: TAKE_R, accept: null }
    );
    assert.equal(exitCode, 0, lines.join("\n"));
    assert.ok(lines.some((line) => line.startsWith("控えが無いので、戻すものは無い")), lines.join("\n"));
    assert.deepEqual((await db.doc(`posts/${TAKE_R}`).get()).data(), seededPost);
  });

  test("6.2 E4（欄の無い古い投稿・作業 5.2 の決定）: hide → restore で、visibility の欄が無いまま隠す前と全部同じに戻る。古い形の写真も元の場所で読める", async () => {
    const hidden = await cmdHide(deps(), { postId: OLD_R });
    assert.equal(hidden.exitCode, 0, hidden.lines.join("\n"));
    assert.equal((await db.doc(`moderationRecords/${OLD_R}`).get()).get("originalVisibility"), ORIGINAL_VISIBILITY_ABSENT);
    assert.equal((await db.doc(`posts/${OLD_R}`).get()).get("visibility"), "private");
    assert.equal((await bucket.file(heldOf(OLD_R, OLD_PATH)).exists())[0], true);
    const { lines, exitCode } = await cmdRestore(deps(), { postId: OLD_R, accept: null });
    assert.equal(exitCode, 0, lines.join("\n"));
    assert.ok(lines.includes("  - 公開範囲: 欄を消した（隠す前は欄が無かった。アプリは public と読む）"));
    const data = (await db.doc(`posts/${OLD_R}`).get()).data();
    assert.equal(Object.hasOwn(data, "visibility"), false);
    assert.deepEqual(data, seededOld);
    assert.equal((await db.doc(`moderationRecords/${OLD_R}`).get()).exists, false);
    assert.equal(await heldCount(OLD_R), 0);
    await assertReadableAgain(OLD_PATH);
  });
});

// MARK: - 6.3 restore --accept（道具の cmdRestore で・判断 A）
//
// 本物の Firestore と Storage で、hide → 投稿者が中身を書き換えた（キャプション・サムネイルを外した）→ restore（合言葉を出す）
// → restore --accept（合言葉）を通す。文書は書き換えた後の中身に元の公開範囲を戻したものになり、控えと運営だけの場所は 0・
// 使われなくなった写真は元の場所にも戻らない・今の文書が使う写真は前の鍵で読めることを見る（作業 6.3）。
// 合言葉を出す回と、合言葉が違う回は、書く口・写す口・消す口を失敗させる包みで通す（呼べば赤になる）。
// ⚠️ 更新時刻では「書かない」を測れない（エミュレーターは、同じ値を書き直しても更新時刻が変わらない）ので、包みで見る。

describe("6.3 restore --accept（cmdRestore）", () => {
  const OWNER_A = `e63-owner-${RUN}`;
  /** hide → 書き換え → restore --accept する投稿（今の形の写真 2 枚＝本体とサムネイル・公開） */
  const POST_A = `e63-post-${RUN}`;
  const PATHS_A = [`posts/${OWNER_A}/public/${POST_A}.jpg`, `thumbnails/${OWNER_A}/public/${POST_A}.jpg`];
  /** 元の場所 → 運営だけの場所 */
  const heldOfA = (path) => `moderation/${OWNER_A}/${POST_A}/${path.replace(`/${OWNER_A}/`, "/")}`;
  /** 差し込む失敗（この試験の中で作った物だけ） */
  const INJECTED = Object.assign(new Error("6.3: 差し込んだ失敗"), { code: "e63-injected" });
  const gateway = createPostPhotoGateway({ bucket });
  /** 呼んだら記録して失敗する Auth（hide と restore は Auth に触れない） */
  const authCalls = [];
  const noAuth = {
    async getUser(uid) {
      authCalls.push(`getUser ${uid}`);
      throw INJECTED;
    },
    async updateUser(uid) {
      authCalls.push(`updateUser ${uid}`);
      throw INJECTED;
    },
  };
  /** トランザクションの書く口と、トランザクションの外の書く口を呼んだら失敗させる db（読む口は本物のまま） */
  const writeFailDb = {
    collection: (name) => {
      const base = db.collection(name);
      return {
        doc: (id) => {
          const ref = base.doc(id);
          return { get: () => ref.get(), update: () => Promise.reject(INJECTED), set: () => Promise.reject(INJECTED), delete: () => Promise.reject(INJECTED) };
        },
        where: (...args) => base.where(...args),
      };
    },
    runTransaction: (fn) =>
      db.runTransaction((tx) => {
        const fail = () => {
          throw INJECTED;
        };
        return fn({ get: (ref) => tx.get(ref), create: fail, set: fail, update: fail, delete: fail });
      }),
  };
  /** 写す・消す口を呼んだら失敗させるゲートウェイ（読む口と一覧は本物のまま） */
  const readOnlyGateway = {
    stat: (path) => gateway.stat(path),
    list: (prefix) => gateway.list(prefix),
    copy: () => Promise.reject(INJECTED),
    remove: () => Promise.reject(INJECTED),
  };
  const deps = ({ database = db, photos = gateway } = {}) => ({
    db: database,
    auth: noAuth,
    photos,
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: () => Date.UTC(2026, 11, 25, 3, 0, 0),
    serverTimestamp: () => FieldValue.serverTimestamp(),
    deleteField: () => FieldValue.delete(),
  });
  /** --accept の 1 行の頭（この後に合言葉が続く） */
  const acceptHead = `  今の中身のまま戻す: node scripts/post-admin.js restore ${POST_A} --accept `;
  const wordOf = (lines) => {
    const line = lines.find((text) => text.startsWith(acceptHead));
    return line === undefined ? null : line.slice(acceptHead.length);
  };
  const heldCount = async () => (await bucket.getFiles({ prefix: `moderation/${OWNER_A}/${POST_A}/` }))[0].length;
  /** 書き換えた後の投稿の中身（hide の後に投稿者が書き換えた分を含む） */
  let editedPost;
  /** 最初の回で出た合言葉 */
  let word;

  before(async () => {
    for (const path of PATHS_A) {
      await bucket.file(path).save(JPEG, {
        resumable: false,
        contentType: "image/jpeg",
        metadata: { metadata: { firebaseStorageDownloadTokens: TOKEN } },
      });
    }
    const batch = db.batch();
    batch.set(db.doc(`posts/${POST_A}`), {
      userId: OWNER_A,
      visibility: "public",
      caption: "6.3 の種",
      createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 24, 14, 0, 0)),
      updatedAt: Timestamp.fromMillis(Date.UTC(2026, 11, 24, 15, 30, 0)),
      likesCount: 3,
      images: [{ storagePath: PATHS_A[0], thumbnailStoragePath: PATHS_A[1] }],
    });
    batch.set(db.doc(`users/${OWNER_A}`), { postsCount: 40, bio: "6.3 の種" });
    batch.set(db.doc(`publicProfiles/${OWNER_A}`), { postsCount: 41, displayName: "6.3 の種" });
    batch.set(db.doc(`reports/e63-report-${RUN}`), { postId: POST_A, reportedUserId: OWNER_A, reason: "spam" });
    await batch.commit();
  });

  test("6.3（前提）: hide で写真 2 枚が運営だけの場所へ移った後に、投稿者がキャプションを書き換え、サムネイルを外した", async () => {
    const hidden = await cmdHide(deps(), { postId: POST_A });
    assert.equal(hidden.exitCode, 0, hidden.lines.join("\n"));
    assert.equal(await heldCount(), 2);
    await db.doc(`posts/${POST_A}`).update({
      caption: "6.3 の隠した後に書き換えた",
      images: [{ storagePath: PATHS_A[0] }],
      updatedAt: Timestamp.fromMillis(Date.UTC(2026, 11, 25, 1, 0, 0)),
    });
    editedPost = (await db.doc(`posts/${POST_A}`).get()).data();
    assert.equal(editedPost.visibility, "private");
  });

  test("6.3（中身が違う）: restore は、書く口・写す口・消す口を失敗させる包みでも、違う項目と合言葉と使われなくなった枚数を出して 1", async () => {
    const { lines, exitCode } = await cmdRestore(deps({ database: writeFailDb, photos: readOnlyGateway }), { postId: POST_A, accept: null });
    assert.equal(exitCode, 1, lines.join("\n"));
    assert.ok(lines.includes("  違う項目: caption・images・updatedAt"), lines.join("\n"));
    assert.ok(lines.some((line) => line.includes("使われなくなった 1 枚")), lines.join("\n"));
    word = wordOf(lines);
    assert.match(word ?? "", /^[0-9a-f]{8}$/, lines.join("\n"));
    assert.deepEqual((await db.doc(`posts/${POST_A}`).get()).data(), editedPost);
    assert.equal((await db.doc(`moderationRecords/${POST_A}`).get()).get("restoredAt"), undefined);
    assert.equal(await heldCount(), 2);
  });

  test("6.3（断る・合言葉が違う）: 同じ包みのまま、合言葉が違えば書かずに 1。出し直す合言葉は前の回と同じ", async () => {
    const wrong = word === "0123abcd" ? "0123abce" : "0123abcd";
    const { lines, exitCode } = await cmdRestore(deps({ database: writeFailDb, photos: readOnlyGateway }), { postId: POST_A, accept: wrong });
    assert.equal(exitCode, 1, lines.join("\n"));
    assert.ok(lines.some((line) => line.startsWith("渡された合言葉が、今の中身と写真に合わないので、戻さない")), lines.join("\n"));
    assert.equal(wordOf(lines), word);
    assert.deepEqual((await db.doc(`posts/${POST_A}`).get()).data(), editedPost);
    assert.equal(await heldCount(), 2);
  });

  test("6.3（通す）: restore --accept で、書き換えた後の中身のまま公開範囲だけが戻り、控えと運営だけの場所は 0。外したサムネイルは元の場所に戻らない", async () => {
    const { lines, exitCode } = await cmdRestore(deps(), { postId: POST_A, accept: word });
    assert.equal(exitCode, 0, lines.join("\n"));
    assert.ok(lines.includes("今の中身のまま戻す（--accept の合言葉が合った・判断 A）"), lines.join("\n"));
    assert.deepEqual((await db.doc(`posts/${POST_A}`).get()).data(), { ...editedPost, visibility: "public" });
    assert.equal((await db.doc(`moderationRecords/${POST_A}`).get()).exists, false);
    assert.equal(await heldCount(), 0);
    // 今の文書が使う本体は、前の鍵で同じ中身が読める
    const [meta] = await bucket.file(PATHS_A[0]).getMetadata();
    assert.equal(meta.metadata?.firebaseStorageDownloadTokens, TOKEN);
    assert.equal(meta.metadata?.heldDownloadTokens, undefined);
    const opened = await openUrl(PATHS_A[0], TOKEN);
    assert.equal(opened.status, 200);
    assert.deepEqual(opened.body, JPEG);
    // 使われなくなったサムネイルは、元の場所にも運営だけの場所にも無い
    assert.equal((await bucket.file(PATHS_A[1]).exists())[0], false);
    assert.equal((await bucket.file(heldOfA(PATHS_A[1])).exists())[0], false);
    assert.deepEqual(authCalls, []);
  });
});

// MARK: - 7.1 E9 review（道具の cmdReview で）
//
// review は、その投稿への通報の全件と控えに、同じ結果と同じ時刻（サーバーの時刻）を、1 つの batch で書く。
// アプリが書いた 5 項目・文書の数・別の投稿の通報は変わらない。投稿の文書が無くても書ける（要件 7.3）。
// 通報の無い隠した投稿にも保全中を付けられ、restore の判定が断る側になる（要件 7.5）。
// ⚠️ 「書かない」は更新時刻で見ない（エミュレーターは同じ値の書き直しで更新時刻を変えない）。中身（2 項目の有無）と、
//    batch を呼べば失敗する包みで見る。
// ⚠️ 「半分だけ書けた状態を作らない」は、commit の直前に通報か控えを 1 つ消して、丸ごと失敗することで見る
//    （1 件ずつ書く・batch を分ける・set(merge) で書く、のどれに壊しても赤になる形）。

const { cmdReview, checkRestorable } = require("./post-admin");

describe("7.1 E9 review（cmdReview）", () => {
  const OWNER9 = `e9-owner-${RUN}`;
  /** 投稿・控え・通報 2 件がある投稿 */
  const BOTH9 = `e9-both-${RUN}`;
  /** 投稿の文書が無く、通報 1 件だけがある投稿 */
  const NOPOST9 = `e9-nopost-${RUN}`;
  /** 隠していて、通報が 1 件も無い投稿（控えだけ） */
  const HIDDEN9 = `e9-hidden-${RUN}`;
  /** 投稿の文書だけがある（通報も控えも無い）投稿 */
  const NONE9 = `e9-none-${RUN}`;
  /** commit の前に通報が 1 件消える投稿 */
  const LOST_REPORT9 = `e9-lostreport-${RUN}`;
  /** commit の前に控えが消える投稿 */
  const LOST_RECORD9 = `e9-lostrecord-${RUN}`;
  /** 差し込む失敗（この試験の中で作った物だけ） */
  const INJECTED = Object.assign(new Error("E9: 差し込んだ失敗"), { code: "e9-injected" });
  /** 呼ばれてはいけない口の名前を残す */
  const misuse = [];
  const refuse = (name) => async () => {
    misuse.push(name);
    throw new Error(`E9: ${name} は review では呼ばない口`);
  };
  const deps = (database = db) => ({
    db: database,
    auth: { getUser: refuse("getUser"), updateUser: refuse("updateUser") },
    photos: { stat: refuse("stat"), list: refuse("list"), copy: refuse("copy"), remove: refuse("remove") },
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: () => {
      misuse.push("nowMs");
      return 0;
    },
    serverTimestamp: () => FieldValue.serverTimestamp(),
    deleteField: refuse("deleteField"),
  });
  /** show で確かめるときの deps（アカウントは読むだけ） */
  const showDeps = () => ({ ...deps(), auth: { getUser: async () => ({ disabled: false }), updateUser: refuse("updateUser") } });
  /** batch を呼んだら記録して失敗する db（読む口は本物のまま） */
  const noBatchDb = {
    collection: (name) => db.collection(name),
    batch: () => {
      misuse.push("batch");
      throw INJECTED;
    },
  };
  /**
   * commit の直前に beforeCommit を流す db。batch の口は本物にそのまま渡す（update・set・create・delete・commit）。
   * 1 件ずつ書く・batch を分ける・set(merge) で書く、のどれに壊しても、本物の動きで赤になるようにするため
   */
  const sabotagedDb = (beforeCommit) => ({
    collection: (name) => db.collection(name),
    batch: () => {
      const real = db.batch();
      const wrapped = {};
      for (const op of ["update", "set", "create", "delete"]) {
        wrapped[op] = (...args) => {
          real[op](...args);
          return wrapped;
        };
      }
      wrapped.commit = async () => {
        await beforeCommit();
        return real.commit();
      };
      return wrapped;
    },
  });
  const at = (hourUtc) => Timestamp.fromMillis(Date.UTC(2026, 11, 24, hourUtc, 0, 0));
  /** その投稿の通報（id 順） */
  const reportsOf = async (postId) =>
    (await db.collection("reports").where("postId", "==", postId).get()).docs.sort((a, b) => (a.id < b.id ? -1 : 1));
  /** 中身から結果の 2 項目を外した物 */
  const withoutReview = (data) => {
    const { reviewResult: _result, reviewedAt: _at, ...rest } = data;
    return rest;
  };
  /** 隠した投稿の中身（HIDDEN9。控えの指紋はこの中身から作る） */
  const hiddenPost = { userId: OWNER9, visibility: "private", caption: "E9 の隠した種", createdAt: at(10), images: [] };
  /** 種を置いた後の文書の中身 */
  const seeded = {};

  before(async () => {
    // 下ごしらえは firebase-admin で直に置く（ルールを通らない）
    const batch = db.batch();
    const report = (id, postId, extra = {}) =>
      batch.set(db.doc(`reports/${id}`), { postId, reporterId: STRANGER, reportedUserId: OWNER9, reason: "spam", ...extra });
    for (const postId of [BOTH9, NONE9]) {
      batch.set(db.doc(`posts/${postId}`), { userId: OWNER9, visibility: "private", caption: "E9 の種", createdAt: at(9) });
    }
    for (const postId of [BOTH9, LOST_REPORT9, LOST_RECORD9]) {
      batch.set(db.doc(`moderationRecords/${postId}`), {
        postId,
        ownerId: OWNER9,
        originalVisibility: "public",
        hiddenAt: at(11),
        fieldHashes: { caption: "E9 の指紋の種" },
        photos: [],
        skippedCount: 0,
      });
    }
    report(`e9-both-a-${RUN}`, BOTH9, { createdAt: at(12) });
    report(`e9-both-b-${RUN}`, BOTH9, { reason: "other" });
    report(`e9-other-${RUN}`, `e9-otherpost-${RUN}`);
    report(`e9-nopost-a-${RUN}`, NOPOST9);
    report(`e9-lostreport-a-${RUN}`, LOST_REPORT9);
    report(`e9-lostreport-b-${RUN}`, LOST_REPORT9);
    report(`e9-lostrecord-a-${RUN}`, LOST_RECORD9);
    batch.set(db.doc(`posts/${HIDDEN9}`), hiddenPost);
    batch.set(db.doc(`moderationRecords/${HIDDEN9}`), {
      postId: HIDDEN9,
      ownerId: OWNER9,
      originalVisibility: "public",
      hiddenAt: at(11),
      fieldHashes: recordFingerprints(hiddenPost),
      photos: [],
      skippedCount: 0,
    });
    await batch.commit();
    for (const path of [
      `posts/${BOTH9}`,
      `moderationRecords/${BOTH9}`,
      `reports/e9-both-a-${RUN}`,
      `reports/e9-both-b-${RUN}`,
      `reports/e9-other-${RUN}`,
      `moderationRecords/${LOST_REPORT9}`,
      `reports/e9-lostreport-a-${RUN}`,
      `reports/e9-lostrecord-a-${RUN}`,
    ]) {
      seeded[path] = (await db.doc(path).get()).data();
    }
  });

  test("7.1 E9: 通報の全件と控えに、同じ結果と同じサーバーの時刻を書く。アプリが書いた 5 項目・文書の数・投稿・別の投稿の通報は変わらない", async () => {
    const { lines, exitCode } = await cmdReview(deps(), { postId: BOTH9, result: "violation" });
    assert.equal(exitCode, 0, lines.join("\n"));
    assert.ok(lines.includes("  通報: 2 件に書いた"), lines.join("\n"));
    assert.ok(lines.includes("  控え: 書いた"), lines.join("\n"));
    const reports = await reportsOf(BOTH9);
    assert.deepEqual(
      reports.map((doc) => doc.id),
      [`e9-both-a-${RUN}`, `e9-both-b-${RUN}`]
    );
    const record = (await db.doc(`moderationRecords/${BOTH9}`).get()).data();
    const written = [...reports.map((doc) => [doc.ref.path, doc.data()]), [`moderationRecords/${BOTH9}`, record]];
    for (const [path, data] of written) {
      assert.equal(data.reviewResult, "violation", path);
      assert.ok(data.reviewedAt instanceof Timestamp, `${path} の reviewedAt がサーバーの時刻でない`);
      // 2 項目のほかは、置いたときのまま（通報はアプリが書いた 5 項目・控えは隠したときの項目）
      assert.deepEqual(withoutReview(data), seeded[path], path);
    }
    // 同じ時刻（通報の全件と控えで、秒とナノ秒まで同じ）
    for (const [path, data] of written) assert.equal(data.reviewedAt.isEqual(record.reviewedAt), true, path);
    // 投稿と、別の投稿の通報は変わらない（中身で見る）
    assert.deepEqual((await db.doc(`posts/${BOTH9}`).get()).data(), seeded[`posts/${BOTH9}`]);
    assert.deepEqual((await db.doc(`reports/e9-other-${RUN}`).get()).data(), seeded[`reports/e9-other-${RUN}`]);
    // 書いた結果は、作った後に書かれた 2 項目として、show の今の結果に数えられる
    const shown = await cmdShow(showDeps(), { postId: BOTH9 });
    assert.ok(shown.lines.includes(`今の結果: violation（違反・${jstText(record.reviewedAt)}）`), shown.lines.join("\n"));
    assert.ok(shown.lines.includes("期限: 結果の無い通報は無い"), shown.lines.join("\n"));
    assert.deepEqual(misuse, []);
  });

  test("7.1 E9（同じ結果をもう一度・2026-12-25 の決定）: 通報の全件と控えを、新しい同じ時刻で書き直す", async () => {
    const before = (await db.doc(`moderationRecords/${BOTH9}`).get()).get("reviewedAt");
    const { lines, exitCode } = await cmdReview(deps(), { postId: BOTH9, result: "violation" });
    assert.equal(exitCode, 0, lines.join("\n"));
    assert.ok(lines.some((line) => line.startsWith("書く前の今の結果: violation（違反・")), lines.join("\n"));
    const after = (await db.doc(`moderationRecords/${BOTH9}`).get()).get("reviewedAt");
    assert.ok(after.valueOf() > before.valueOf(), "控えの時刻が新しくなっていない");
    for (const doc of await reportsOf(BOTH9)) assert.equal(doc.get("reviewedAt").isEqual(after), true, doc.id);
    assert.deepEqual(misuse, []);
  });

  test("7.1 E9（要件 7.3）: 投稿の文書が無くても、通報に結果を書ける", async () => {
    const { lines, exitCode } = await cmdReview(deps(), { postId: NOPOST9, result: "no_violation" });
    assert.equal(exitCode, 0, lines.join("\n"));
    assert.ok(lines.includes("  控え: 無い（書いていない）"), lines.join("\n"));
    const [report] = await reportsOf(NOPOST9);
    assert.equal(report.get("reviewResult"), "no_violation");
    assert.ok(report.get("reviewedAt") instanceof Timestamp);
    // 控えは作らない
    assert.equal((await db.doc(`moderationRecords/${NOPOST9}`).get()).exists, false);
    assert.deepEqual(misuse, []);
  });

  test("7.1 E9（控えだけ・要件 7.5）: 通報の無い隠した投稿に保全中を付けると restore の判定が断る側になり、別の結果を書くと進む側に戻る", async () => {
    // 前提: 結果が無いうちは、判定は進む側
    assert.equal((await checkRestorable(deps(), HIDDEN9)).outcome, "proceed");
    const held = await cmdReview(deps(), { postId: HIDDEN9, result: "hold" });
    assert.equal(held.exitCode, 0, held.lines.join("\n"));
    assert.equal((await db.doc(`moderationRecords/${HIDDEN9}`).get()).get("reviewResult"), "hold");
    assert.equal((await checkRestorable(deps(), HIDDEN9)).outcome, "held");
    // 別の結果を書くと、保全中が外れる（要件 7.4）
    const released = await cmdReview(deps(), { postId: HIDDEN9, result: "no_violation" });
    assert.equal(released.exitCode, 0, released.lines.join("\n"));
    assert.ok(released.lines.includes("⚠️ 保全中を外した（書く前の今の結果が保全中だった）"), released.lines.join("\n"));
    assert.equal((await checkRestorable(deps(), HIDDEN9)).outcome, "proceed");
    // 通報は作らない・投稿は変わらない
    assert.equal((await reportsOf(HIDDEN9)).length, 0);
    assert.deepEqual((await db.doc(`posts/${HIDDEN9}`).get()).data(), hiddenPost);
    assert.deepEqual(misuse, []);
  });

  test("7.1 E9（断る側・どちらも無い）: 通報も控えも無ければ、batch を呼べば失敗する包みでも 1 で、控えも通報も作らない。対照は 1 本目", async () => {
    const { lines, exitCode } = await cmdReview(deps(noBatchDb), { postId: NONE9, result: "violation" });
    assert.equal(exitCode, 1, lines.join("\n"));
    assert.ok(lines.some((line) => line.includes("結果を書く所が無い")), lines.join("\n"));
    assert.equal((await db.doc(`moderationRecords/${NONE9}`).get()).exists, false);
    assert.equal((await reportsOf(NONE9)).length, 0);
    assert.deepEqual(misuse, []);
  });

  test("7.1 E9（半分だけ書けた状態を作らない・要件 7.1）: commit の前に通報が 1 件消えたら丸ごと失敗し、残りの通報と控えに 2 項目が無く、消えた通報も作り直されない", async () => {
    const lost = `reports/e9-lostreport-b-${RUN}`;
    const sabotage = sabotagedDb(() => db.doc(lost).delete());
    await assert.rejects(cmdReview(deps(sabotage), { postId: LOST_REPORT9, result: "violation" }));
    assert.equal((await db.doc(lost).get()).exists, false, "消えた通報が作り直された");
    assert.deepEqual((await db.doc(`reports/e9-lostreport-a-${RUN}`).get()).data(), seeded[`reports/e9-lostreport-a-${RUN}`]);
    assert.deepEqual((await db.doc(`moderationRecords/${LOST_REPORT9}`).get()).data(), seeded[`moderationRecords/${LOST_REPORT9}`]);
    assert.deepEqual(misuse, []);
  });

  test("7.1 E9（半分だけ書けた状態を作らない・要件 7.1）: commit の前に控えが消えたら丸ごと失敗し、通報に 2 項目が無く、控えも作り直されない", async () => {
    const sabotage = sabotagedDb(() => db.doc(`moderationRecords/${LOST_RECORD9}`).delete());
    await assert.rejects(cmdReview(deps(sabotage), { postId: LOST_RECORD9, result: "hold" }));
    assert.equal((await db.doc(`moderationRecords/${LOST_RECORD9}`).get()).exists, false, "消えた控えが作り直された");
    assert.deepEqual((await db.doc(`reports/e9-lostrecord-a-${RUN}`).get()).data(), seeded[`reports/e9-lostrecord-a-${RUN}`]);
    assert.deepEqual(misuse, []);
  });
});

// MARK: - 7.2 E8・E6 pending（道具の cmdPending で）
//
// pending は、控えの全件・通報の全件（4 項目だけ select）・控えごとの投稿の文書を読み、隠している投稿と、結果の無い通報を並べる。
// 本物のスナップショットの作成時刻・更新時刻で、作った後に書かれていない 2 項目は数えない（結果の無い通報に並ぶ）。
// 隠した後に投稿の文書が無くなっても動く（E6）。通報は firebase-admin で置く。
// ⚠️ pending は、ほかの試験が置いた控えと通報も全部読む。総数や一覧の丸ごと一致で見ず、この試験の ID の行・行どうしの前後・
//    同じ試験の中での件数の差で見る。
// ⚠️ 「書かない」は更新時刻で見ない。書く口を呼べば失敗する包み（readOnlyDb）で流す。

const { cmdPending } = require("./post-admin");

describe("7.2 E8・E6 pending（cmdPending）", () => {
  const OWNER72 = `e72-owner-${RUN}`;
  /** 隠している投稿（投稿は private・通報 2 件のうち 1 件は作った後に結果を書いた） */
  const HIDDEN72 = `e72-hidden-${RUN}`;
  /** 隠した後に投稿の文書が無くなる投稿（E6） */
  const GONE72 = `e72-gone-${RUN}`;
  /** 戻した後で、後始末が残っている投稿（控えに restoredAt） */
  const RESTORED72 = `e72-restored-${RUN}`;
  /** 控えも投稿も無く、結果の無い通報だけがある投稿 */
  const OPEN72 = `e72-open-${RUN}`;
  /** 作ったときから 2 項目がある（作った後に書かれていない）通報の投稿 */
  const SEEDED72 = `e72-seeded-${RUN}`;
  /** 作った後に結果を書いた通報だけがある投稿 */
  const DONE72 = `e72-done-${RUN}`;
  const DAY_MS = 24 * 60 * 60 * 1000;
  const at = (minuteUtc) => Timestamp.fromMillis(Date.UTC(2026, 11, 24, 3, minuteUtc, 0));
  /** 呼ばれてはいけない口の名前を残す */
  const misuse = [];
  const refuse = (name) => () => {
    misuse.push(name);
    throw new Error(`E8: ${name} は pending では呼ばない口`);
  };
  /** select に渡された項目（呼ばれた順） */
  const selected = [];
  /** 読む口は本物のまま、書く口を呼べば記録して失敗する db */
  const readOnlyDb = {
    collection(name) {
      const real = db.collection(name);
      return {
        get: () => real.get(),
        select: (...fields) => {
          selected.push(fields);
          return real.select(...fields);
        },
        where: (...args) => real.where(...args),
        doc(id) {
          const ref = real.doc(id);
          return {
            get: () => ref.get(),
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
    bulkWriter: refuse("bulkWriter"),
  };
  const deps = () => ({
    db: readOnlyDb,
    auth: { getUser: refuse("getUser"), updateUser: refuse("updateUser") },
    photos: { stat: refuse("stat"), list: refuse("list"), copy: refuse("copy"), remove: refuse("remove") },
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: Date.now,
    serverTimestamp: refuse("serverTimestamp"),
    deleteField: refuse("deleteField"),
  });
  const record = (postId, extra = {}) => ({
    postId,
    ownerId: OWNER72,
    originalVisibility: "public",
    hiddenAt: at(10),
    fieldHashes: { caption: "E8 の指紋の種" },
    photos: [],
    skippedCount: 0,
    ...extra,
  });
  const report = (postId, extra = {}) => ({ postId, reporterId: STRANGER, reportedUserId: OWNER72, reason: "spam", ...extra });
  /** pending を流して、行と終了コードを返す（書く口を 1 回も呼ばないことも見る） */
  const runPendingLines = async () => {
    const { lines, exitCode } = await cmdPending(deps(), { command: "pending" });
    assert.equal(exitCode, 0, lines.join("\n"));
    assert.deepEqual(misuse, []);
    return lines;
  };
  /** 行の中の「N 件」の数（頭が prefix の行。無ければ AssertionError） */
  const countOf = (lines, prefix) => {
    const line = lines.find((text) => text.startsWith(prefix));
    assert.ok(line !== undefined, `${prefix} の行が無い\n${lines.join("\n")}`);
    return Number(line.slice(prefix.length).match(/^(\d+) 件/)[1]);
  };
  /** その投稿 ID の、結果の無い通報の行 */
  const openRowsOf = (lines, postId) => lines.filter((line) => line.startsWith(`  - ${postId}・`) && line.includes("・期限: "));

  before(async () => {
    // 下ごしらえは firebase-admin で直に置く（ルールを通らない）
    const batch = db.batch();
    batch.set(db.doc(`posts/${HIDDEN72}`), { userId: OWNER72, visibility: "private", caption: "E8 の種", createdAt: at(0) });
    batch.set(db.doc(`posts/${GONE72}`), { userId: OWNER72, visibility: "private", caption: "E6 の種", createdAt: at(0) });
    batch.set(db.doc(`posts/${RESTORED72}`), { userId: OWNER72, visibility: "public", caption: "E8 の種", createdAt: at(0) });
    batch.set(db.doc(`moderationRecords/${HIDDEN72}`), record(HIDDEN72));
    batch.set(db.doc(`moderationRecords/${GONE72}`), record(GONE72, { hiddenAt: at(11) }));
    batch.set(db.doc(`moderationRecords/${RESTORED72}`), record(RESTORED72, { hiddenAt: at(12), restoredAt: at(20) }));
    batch.set(db.doc(`reports/e72-hidden-a-${RUN}`), report(HIDDEN72));
    batch.set(db.doc(`reports/e72-hidden-b-${RUN}`), report(HIDDEN72, { reason: "other" }));
    batch.set(db.doc(`reports/e72-done-${RUN}`), report(DONE72));
    await batch.commit();
    // SEEDED と OPEN は別々の回に置く（受け付けた時刻＝作成時刻に前後を付けるため）。
    // 文書 ID の順（e72-open < e72-seeded）と逆に置く: 並べ替えを外すと問い合わせの答えは文書 ID の順になるので、
    // 期限の早い順を見る試験が、並べ替えを外したときに赤になるように
    await db.doc(`reports/e72-seeded-${RUN}`).set(report(SEEDED72, { reviewResult: "no_violation", reviewedAt: at(30) }));
    await new Promise((resolve) => setTimeout(resolve, 20));
    await db.doc(`reports/e72-open-${RUN}`).set(report(OPEN72, { reason: "other" }));
    // 作った後に結果を書く（数える側）
    for (const id of [`e72-hidden-b-${RUN}`, `e72-done-${RUN}`]) {
      await db.doc(`reports/${id}`).update({ reviewResult: "violation", reviewedAt: FieldValue.serverTimestamp() });
    }
  });

  test("7.2 E8: 隠している投稿を、隠した日時・今の結果・投稿の文書・private のままか・後始末とともに並べる（書く口を呼ばない）", async () => {
    const lines = await runPendingLines();
    const reviewedAt = (await db.doc(`reports/e72-hidden-b-${RUN}`).get()).get("reviewedAt");
    assert.ok(
      lines.includes(
        `  - ${HIDDEN72}・隠している・隠した日時: ${jstText(at(10))}・今の結果: violation（違反・${jstText(reviewedAt)}）・` +
          "投稿の文書: あり（公開範囲: private のまま）"
      ),
      lines.join("\n")
    );
    assert.ok(
      lines.includes(
        `  - ${RESTORED72}・戻した（後始末が残っている・戻した日時: ${jstText(at(20))}）・隠した日時: ${jstText(at(12))}・` +
          "今の結果: まだ無い・投稿の文書: あり"
      ),
      lines.join("\n")
    );
    // 隠した日時の古い順（この試験の 3 件の前後）
    const indexOf = (postId) => lines.findIndex((line) => line.startsWith(`  - ${postId}・`) && line.includes("・隠した日時: "));
    assert.ok(indexOf(HIDDEN72) < indexOf(GONE72) && indexOf(GONE72) < indexOf(RESTORED72), lines.join("\n"));
    // 通報は 4 項目だけを select で読む（通報した人・された人の ID を読まない）
    assert.deepEqual(selected.at(-1), ["postId", "reason", "reviewResult", "reviewedAt"]);
  });

  test("7.2 E8: 結果の無い通報を、本物の作成時刻からの期限の早い順に 1 件 1 行で並べる。作ったままの 2 項目は数えず並べ、作った後に書いた通報は並べない", async () => {
    const lines = await runPendingLines();
    const createdOf = async (id) => (await db.doc(`reports/${id}`).get()).createTime;
    const deadlineText = (createTime) => jstText(Timestamp.fromMillis(createTime.toMillis() + DAY_MS));
    const open = openRowsOf(lines, OPEN72);
    assert.equal(open.length, 1, lines.join("\n"));
    assert.ok(open[0].startsWith(`  - ${OPEN72}・その他・期限: ${deadlineText(await createdOf(`e72-open-${RUN}`))}・残り `), open[0]);
    // 作ったときからある 2 項目は数えない（結果の無い通報に並ぶ）
    const seeded = openRowsOf(lines, SEEDED72);
    assert.equal(seeded.length, 1, lines.join("\n"));
    assert.ok(seeded[0].startsWith(`  - ${SEEDED72}・スパム・迷惑行為・期限: ${deadlineText(await createdOf(`e72-seeded-${RUN}`))}・`), seeded[0]);
    // 作った後に結果を書いた通報は並ばない。隠している投稿の結果の無い 1 件だけは並ぶ
    assert.deepEqual(openRowsOf(lines, DONE72), []);
    const hidden = openRowsOf(lines, HIDDEN72);
    assert.equal(hidden.length, 1, lines.join("\n"));
    assert.ok(hidden[0].startsWith(`  - ${HIDDEN72}・スパム・迷惑行為・期限: `), hidden[0]);
    // 期限の早い順（先に置いた SEEDED が、後に置いた OPEN より上。文書 ID の順とは逆）
    assert.ok(lines.indexOf(seeded[0]) < lines.indexOf(open[0]), lines.join("\n"));
  });

  test("7.2 E8（対照）: 作ったままの通報に、作った後に 2 項目を書くと、結果の無い通報から外れ、書き換えられた通報の件数が 1 増える", async () => {
    const before = await runPendingLines();
    const rewrittenBefore = countOf(before, "作った後に書き換えられた通報: ");
    await db.doc(`reports/e72-seeded-${RUN}`).update({ reviewResult: "violation", reviewedAt: FieldValue.serverTimestamp() });
    const after = await runPendingLines();
    assert.deepEqual(openRowsOf(after, SEEDED72), []);
    assert.equal(countOf(after, "作った後に書き換えられた通報: "), rewrittenBefore + 1);
  });

  test("7.2 E8（形の合わない投稿 ID・2026-12-25 の決定）: 結果の無いものだけを件数で数え、手で結果を書くと数から外れる", async () => {
    const PREFIX = "投稿 ID が無い・形が合わない通報（結果の無いもの）: ";
    const base = countOf(await runPendingLines(), PREFIX);
    await db.doc(`reports/e72-bad-${RUN}`).set(report(`e72.bad.${RUN}`));
    const added = await runPendingLines();
    assert.equal(countOf(added, PREFIX), base + 1);
    assert.equal(added.some((line) => line.includes(`e72.bad.${RUN}`)), false, added.join("\n"));
    // 手で結果の 2 項目を書いた後（手順書の 7 章）は数えない
    await db.doc(`reports/e72-bad-${RUN}`).update({ reviewResult: "no_violation", reviewedAt: FieldValue.serverTimestamp() });
    assert.equal(countOf(await runPendingLines(), PREFIX), base);
  });

  test("7.2 E6: 隠した後に投稿の文書が無くなっても、pending は動き、その投稿を「投稿の文書: 無い」で並べる", async () => {
    const rowOf = (lines) => lines.find((line) => line.startsWith(`  - ${GONE72}・隠している・`)) ?? "";
    // 前提: 文書があるうちは「あり」
    assert.ok(rowOf(await runPendingLines()).endsWith("・投稿の文書: あり（公開範囲: private のまま）"));
    await db.doc(`posts/${GONE72}`).delete();
    const lines = await runPendingLines();
    assert.ok(rowOf(lines).endsWith(`隠した日時: ${jstText(at(11))}・今の結果: まだ無い・投稿の文書: 無い`), rowOf(lines));
    // 控えは pending では消えない（読むだけ）
    assert.equal((await db.doc(`moderationRecords/${GONE72}`).get()).exists, true);
  });
});

// MARK: - 8.1 delete の 1 回目（道具の cmdDelete で）
//
// 本物の Firestore と Storage で、消すものの一覧と合言葉を出す（読むだけ）。隠していない投稿と、隠した後の投稿の 2 つ。
// どの回も、トランザクションの書く口・トランザクションの外の書く口・写す口・消す口を失敗させる包みで通す（呼べば赤になる）。
// 控えが作られていないこと・投稿の文書が同じこと・写真の世代が同じことも、読み直して見る。
// ⚠️ 更新時刻では「書かない」を測れない（エミュレーターは、同じ値を書き直しても更新時刻が変わらない）ので、包みで見る。

const { cmdDelete } = require("./post-admin");

describe("8.1 delete の 1 回目（cmdDelete）", () => {
  const OWNER_D = `e81-owner-${RUN}`;
  /** 隠していない投稿（今の形の写真 3 枚＝本体・サムネイル・元の写真・公開） */
  const OPEN_D = `e81-open-${RUN}`;
  /** hide してから一覧を出す投稿（今の形の写真 2 枚＝本体とサムネイル・公開） */
  const HIDDEN_D = `e81-hidden-${RUN}`;
  const pathsOf = (postId, kinds) => kinds.map((kind) => `${kind}/${OWNER_D}/public/${postId}.jpg`);
  const OPEN_PATHS = pathsOf(OPEN_D, ["posts", "thumbnails", "originals"]);
  const HIDDEN_PATHS = pathsOf(HIDDEN_D, ["posts", "thumbnails"]);
  /** 運営だけの場所にある、控えの写真に無い物（Admin で置く） */
  const EXTRA = `moderation/${OWNER_D}/${HIDDEN_D}/posts/public/e81-extra.jpg`;
  const INJECTED = Object.assign(new Error("8.1: 差し込んだ失敗"), { code: "e81-injected" });
  const gateway = createPostPhotoGateway({ bucket });
  /** 呼んだら記録して失敗する Auth（delete の 1 回目と hide は Auth に触れない） */
  const authCalls = [];
  const noAuth = {
    async getUser(uid) {
      authCalls.push(`getUser ${uid}`);
      throw INJECTED;
    },
    async updateUser(uid) {
      authCalls.push(`updateUser ${uid}`);
      throw INJECTED;
    },
  };
  /** トランザクションの書く口と、トランザクションの外の書く口を呼んだら失敗させる db（読む口は本物のまま） */
  const writeFailDb = {
    collection: (name) => {
      const base = db.collection(name);
      return {
        doc: (id) => {
          const ref = base.doc(id);
          return { get: () => ref.get(), update: () => Promise.reject(INJECTED), set: () => Promise.reject(INJECTED), delete: () => Promise.reject(INJECTED) };
        },
        where: (...args) => base.where(...args),
      };
    },
    runTransaction: (fn) =>
      db.runTransaction((tx) => {
        const fail = () => {
          throw INJECTED;
        };
        return fn({ get: (ref) => tx.get(ref), create: fail, set: fail, update: fail, delete: fail });
      }),
    batch: () => {
      throw INJECTED;
    },
  };
  /** 写す・消す口を呼んだら失敗させるゲートウェイ（読む口と一覧は本物のまま） */
  const readOnlyGateway = {
    stat: (path) => gateway.stat(path),
    list: (prefix) => gateway.list(prefix),
    copy: () => Promise.reject(INJECTED),
    remove: () => Promise.reject(INJECTED),
  };
  const deps = ({ database = db, photos = gateway } = {}) => ({
    db: database,
    auth: noAuth,
    photos,
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: () => Date.UTC(2026, 11, 25, 3, 0, 0),
    serverTimestamp: () => FieldValue.serverTimestamp(),
    deleteField: () => FieldValue.delete(),
  });
  /** 書く口・写す口・消す口を失敗させる包みで、1 回目を流す */
  const listOnly = (postId) => cmdDelete(deps({ database: writeFailDb, photos: readOnlyGateway }), { postId, confirm: null, leaveSkipped: false });
  const wordOf = (lines) => {
    const line = lines.find((text) => text.startsWith("合言葉: "));
    return line === undefined ? null : line.slice("合言葉: ".length, "合言葉: ".length + 8);
  };
  const generationOf = async (path) => (await bucket.file(path).getMetadata())[0].generation;
  const seedPost = (postId, paths, extra = {}) => ({
    userId: OWNER_D,
    visibility: "public",
    caption: "8.1 の種",
    createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 24, 14, 0, 0)),
    updatedAt: Timestamp.fromMillis(Date.UTC(2026, 11, 24, 15, 30, 0)),
    likesCount: 3,
    images: [{ storagePath: paths[0], thumbnailStoragePath: paths[1] }],
    ...extra,
  });

  before(async () => {
    for (const path of [...OPEN_PATHS, ...HIDDEN_PATHS]) {
      await bucket.file(path).save(JPEG, {
        resumable: false,
        contentType: "image/jpeg",
        metadata: { metadata: { firebaseStorageDownloadTokens: TOKEN } },
      });
    }
    const batch = db.batch();
    batch.set(db.doc(`posts/${OPEN_D}`), seedPost(OPEN_D, OPEN_PATHS, { originalImages: [{ storagePath: OPEN_PATHS[2] }] }));
    batch.set(db.doc(`posts/${HIDDEN_D}`), seedPost(HIDDEN_D, HIDDEN_PATHS));
    batch.set(db.doc(`users/${OWNER_D}`), { postsCount: 40, bio: "8.1 の種" });
    batch.set(db.doc(`publicProfiles/${OWNER_D}`), { postsCount: 41, displayName: "8.1 の種" });
    batch.set(db.doc(`reports/e81-report-${RUN}`), { postId: OPEN_D, reportedUserId: OWNER_D, reason: "spam" });
    await batch.commit();
  });

  test("8.1（隠していない投稿）: 書く口・写す口・消す口を失敗させる包みで、種類ごとの件数と合言葉を出して 0。2 回流しても合言葉は同じ。控えは作られず、文書と写真の世代は変わらない", async () => {
    const postBefore = (await db.doc(`posts/${OPEN_D}`).get()).data();
    const generationsBefore = await Promise.all(OPEN_PATHS.map(generationOf));
    const first = await listOnly(OPEN_D);
    assert.equal(first.exitCode, 0, first.lines.join("\n"));
    for (const line of [
      "控え: 無い（消すときは先に、hide と同じ手で控えを作って非公開にする。写真は移さない）",
      "  - 写真: 1 枚（元の場所）",
      "  - サムネイル: 1 枚（元の場所）",
      "  - 元の写真: 1 枚（元の場所）",
      "  - 運営だけの場所へ移した写真: 0 枚（うち控えの写真に無い物 0 件）",
      "  - 投稿の文書: 1 件",
      "  - 形が合わない写真: 0 件（道具では消さない）",
    ]) {
      assert.ok(first.lines.includes(line), `無い行: ${line}\n${first.lines.join("\n")}`);
    }
    const word = wordOf(first.lines);
    assert.match(word ?? "", /^[0-9a-f]{8}$/, first.lines.join("\n"));
    assert.ok(
      first.lines.includes(`  消す（文書は戻せない。一覧を見直してから流す）: node scripts/post-admin.js delete ${OPEN_D} --confirm ${word}`),
      first.lines.join("\n")
    );
    const second = await listOnly(OPEN_D);
    assert.equal(wordOf(second.lines), word);
    assert.equal((await db.doc(`moderationRecords/${OPEN_D}`).get()).exists, false);
    assert.deepEqual((await db.doc(`posts/${OPEN_D}`).get()).data(), postBefore);
    assert.deepEqual(await Promise.all(OPEN_PATHS.map(generationOf)), generationsBefore);
    assert.deepEqual(authCalls, []);
  });

  test("8.1（隠した後・2026-12-25 の決定）: hide の後、運営だけの場所の 2 枚と、控えの写真に無い物 1 件を数えて 0。控えと文書と運営だけの場所は変わらない", async () => {
    const hidden = await cmdHide(deps(), { postId: HIDDEN_D });
    assert.equal(hidden.exitCode, 0, hidden.lines.join("\n"));
    await bucket.file(EXTRA).save(JPEG, { resumable: false, contentType: "image/jpeg" });
    const recordBefore = (await db.doc(`moderationRecords/${HIDDEN_D}`).get()).data();
    const postBefore = (await db.doc(`posts/${HIDDEN_D}`).get()).data();
    const { lines, exitCode } = await listOnly(HIDDEN_D);
    assert.equal(exitCode, 0, lines.join("\n"));
    for (const line of [
      "控え: ある（隠している）",
      "  - 写真: 0 枚（元の場所）",
      "  - サムネイル: 0 枚（元の場所）",
      "  - 運営だけの場所へ移した写真: 3 枚（うち控えの写真に無い物 1 件）",
      "  - 投稿の文書: 1 件",
    ]) {
      assert.ok(lines.includes(line), `無い行: ${line}\n${lines.join("\n")}`);
    }
    assert.match(wordOf(lines) ?? "", /^[0-9a-f]{8}$/, lines.join("\n"));
    assert.deepEqual((await db.doc(`moderationRecords/${HIDDEN_D}`).get()).data(), recordBefore);
    assert.deepEqual((await db.doc(`posts/${HIDDEN_D}`).get()).data(), postBefore);
    assert.equal((await bucket.getFiles({ prefix: `moderation/${OWNER_D}/${HIDDEN_D}/` }))[0].length, 3);
    assert.deepEqual(authCalls, []);
  });

  test("8.1（対照・合言葉）: 控えの写真に無い物を置き直して世代が変わると、合言葉が変わる。もう一度流せば新しい合言葉のまま", async () => {
    const before = wordOf((await listOnly(HIDDEN_D)).lines);
    const oldGeneration = await generationOf(EXTRA);
    await bucket.file(EXTRA).save(JPEG, { resumable: false, contentType: "image/jpeg" });
    assert.notEqual(await generationOf(EXTRA), oldGeneration);
    const after = wordOf((await listOnly(HIDDEN_D)).lines);
    assert.match(after ?? "", /^[0-9a-f]{8}$/);
    assert.notEqual(after, before);
    assert.equal(wordOf((await listOnly(HIDDEN_D)).lines), after);
  });
});

// MARK: - 8.2 E5 delete の 2 回目（道具の cmdDelete --confirm で）
//
// 本物の Firestore と Storage で、1 回目の合言葉を付けて消す。2 回流し・途中で失敗させて続きから・数え直しの失敗の後の
// 「文書が無く控えだけ」・戻した後（公開）の 4 つと、断る側（対象が変わった）。場面ごとに持ち主を分ける（投稿数の答えを
// ほかの場面に左右させないため）。
// ⚠️ 断る側の「書かない」は、書く口・写す口・消す口を失敗させる包みで見る（エミュレーターは、同じ値を書き直しても
//    更新時刻が変わらないので、更新時刻では測れない）。文書の中身・控えが無いこと・写真の世代も読み直す。

describe("8.2 E5 delete の 2 回目（cmdDelete --confirm）", () => {
  const INJECTED = Object.assign(new Error("8.2: 差し込んだ失敗"), { code: "e82-injected" });
  const gateway = createPostPhotoGateway({ bucket });
  /** 場面ごとの持ち主と投稿 */
  const SCENES = {
    open: { owner: `e82-o-open-${RUN}`, post: `e82-open-${RUN}` },
    photo: { owner: `e82-o-photo-${RUN}`, post: `e82-photo-${RUN}` },
    count: { owner: `e82-o-count-${RUN}`, post: `e82-count-${RUN}` },
    restored: { owner: `e82-o-restored-${RUN}`, post: `e82-restored-${RUN}` },
  };
  /** open の持ち主の、もう 1 件の公開の投稿（数え直しの数を、消す投稿だけで決まらないようにする） */
  const OPEN_OTHER = `e82-open-other-${RUN}`;
  const pathsOf = ({ owner, post }) => ["posts", "thumbnails", "originals"].map((kind) => `${kind}/${owner}/public/${post}.jpg`);
  const heldOf = ({ owner, post }, path) => `moderation/${owner}/${post}/${path.replace(`/${owner}/`, "/")}`;
  /** 呼んだら記録して失敗する Auth（delete は Auth に触れない） */
  const authCalls = [];
  const noAuth = {
    async getUser(uid) {
      authCalls.push(`getUser ${uid}`);
      throw INJECTED;
    },
    async updateUser(uid) {
      authCalls.push(`updateUser ${uid}`);
      throw INJECTED;
    },
  };
  const deps = ({ database = db, photos = gateway } = {}) => ({
    db: database,
    auth: noAuth,
    photos,
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: () => Date.UTC(2026, 11, 25, 3, 0, 0),
    serverTimestamp: () => FieldValue.serverTimestamp(),
    deleteField: () => FieldValue.delete(),
  });
  const list = (postId, options) => cmdDelete(deps(options), { postId, confirm: null, leaveSkipped: false });
  const confirm = (postId, word, options) => cmdDelete(deps(options), { postId, confirm: word, leaveSkipped: false });
  const wordOf = (lines) => {
    const line = lines.find((text) => text.startsWith("合言葉: "));
    return line === undefined ? null : line.slice("合言葉: ".length, "合言葉: ".length + 8);
  };
  /** 1 回目の合言葉 */
  const listedWord = async (postId) => {
    const listed = await list(postId);
    assert.equal(listed.exitCode, 0, listed.lines.join("\n"));
    const word = wordOf(listed.lines);
    assert.match(word ?? "", /^[0-9a-f]{8}$/, listed.lines.join("\n"));
    return { word, lines: listed.lines };
  };
  const exists = async (path) => (await bucket.file(path).exists())[0];
  const generationOf = async (path) => (await bucket.file(path).getMetadata())[0].generation;
  const heldCount = async ({ owner, post }) => (await bucket.getFiles({ prefix: `moderation/${owner}/${post}/` }))[0].length;
  const docExists = async (path) => (await db.doc(path).get()).exists;
  /** 写真 3 枚・文書・控え・運営だけの場所が、どれも 0 */
  const assertGone = async (scene, label = "") => {
    for (const path of pathsOf(scene)) assert.equal(await exists(path), false, `${label} ${path}`);
    assert.equal(await heldCount(scene), 0, label);
    assert.equal(await docExists(`posts/${scene.post}`), false, label);
    assert.equal(await docExists(`moderationRecords/${scene.post}`), false, label);
  };
  /** 済んで 0 になった出力 */
  const assertFinished = ({ lines, exitCode }, label = "") => {
    assert.equal(exitCode, 0, `${label}\n${lines.join("\n")}`);
    for (const line of [
      "まだのこと: 無い",
      "読み直した結果（元の場所・運営だけの場所・投稿の文書・控えを、もう一度読んだ）: 元の場所に残っている 0 枚・運営だけの場所に残っている 0 枚・投稿の文書: 無い・控え: 無い",
    ]) {
      assert.ok(lines.includes(line), `${label} 無い行: ${line}\n${lines.join("\n")}`);
    }
  };
  /** 消す口の最初の呼び出しの直前に、投稿と控えを読んでおくゲートウェイ（手順 2 が先に済んでいるかを見る） */
  const watchingGateway = (scene, seen) => ({
    stat: (path) => gateway.stat(path),
    list: (prefix) => gateway.list(prefix),
    copy: () => Promise.reject(INJECTED),
    async remove(path, generation) {
      if (seen.post === undefined) {
        seen.post = (await db.doc(`posts/${scene.post}`).get()).data();
        seen.record = (await db.doc(`moderationRecords/${scene.post}`).get()).data();
      }
      return gateway.remove(path, generation);
    },
  });
  const seedPost = ({ owner, post }, extra = {}) => {
    const [main, thumb, original] = pathsOf({ owner, post });
    return {
      userId: owner,
      visibility: "public",
      caption: "8.2 の種",
      createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 24, 14, 0, 0)),
      updatedAt: Timestamp.fromMillis(Date.UTC(2026, 11, 24, 15, 30, 0)),
      likesCount: 3,
      images: [{ storagePath: main, thumbnailStoragePath: thumb }],
      originalImages: [{ storagePath: original }],
      ...extra,
    };
  };

  before(async () => {
    for (const scene of Object.values(SCENES)) {
      for (const path of pathsOf(scene)) {
        await bucket.file(path).save(JPEG, {
          resumable: false,
          contentType: "image/jpeg",
          metadata: { metadata: { firebaseStorageDownloadTokens: TOKEN } },
        });
      }
    }
    // 戻した後（restoredAt のある控え・公開）で、後始末が残っている投稿: 写真は元の場所・運営だけの場所に控えに無い物が 1 件
    const restored = SCENES.restored;
    await bucket.file(heldOf(restored, `posts/${restored.owner}/public/e82-leftover.jpg`)).save(JPEG, { resumable: false, contentType: "image/jpeg" });
    const restoredPost = seedPost(restored);
    const batch = db.batch();
    for (const [name, scene] of Object.entries(SCENES)) {
      batch.set(db.doc(`posts/${scene.post}`), name === "restored" ? restoredPost : seedPost(scene));
      batch.set(db.doc(`users/${scene.owner}`), { postsCount: 40, bio: "8.2 の種" });
      batch.set(db.doc(`publicProfiles/${scene.owner}`), { postsCount: 41, displayName: "8.2 の種" });
    }
    batch.set(db.doc(`posts/${OPEN_OTHER}`), { userId: SCENES.open.owner, visibility: "public", createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 20)) });
    batch.set(db.doc(`moderationRecords/${restored.post}`), {
      postId: restored.post,
      ownerId: restored.owner,
      originalVisibility: "public",
      hiddenAt: Timestamp.fromMillis(Date.UTC(2026, 11, 24, 16, 0, 0)),
      fieldHashes: recordFingerprints(restoredPost),
      photos: pathsOf(restored).map((path) => ({ path, state: "moved" })),
      skippedCount: 0,
      restoredAt: Timestamp.fromMillis(Date.UTC(2026, 11, 24, 17, 0, 0)),
    });
    batch.set(db.doc(`reports/e82-report-${RUN}`), { postId: SCENES.open.post, reportedUserId: SCENES.open.owner, reason: "spam" });
    await batch.commit();
  });

  test("8.2 E5（2 回流し・要件 6.2〜6.6）: 1 回目の合言葉で、写真 3 枚・文書・控えを消して 0。写真を消す前に、投稿は private で控えがあった。一覧の後にいいねの数だけ変えても消える。投稿数は消した後の数", async () => {
    const scene = SCENES.open;
    const { word } = await listedWord(scene.post);
    await db.doc(`posts/${scene.post}`).update({ likesCount: FieldValue.increment(1) });
    const seen = {};
    const result = await confirm(scene.post, word, { photos: watchingGateway(scene, seen) });
    assertFinished(result);
    assert.equal(seen.post.visibility, "private");
    assert.equal(seen.record.ownerId, scene.owner);
    await assertGone(scene);
    // 数え直しは、消した後の数（同じ持ち主の公開の投稿 1 件だけ）。ほかの項目は変わらない
    assert.deepEqual((await db.doc(`users/${scene.owner}`).get()).data(), { postsCount: 1, bio: "8.2 の種" });
    assert.deepEqual((await db.doc(`publicProfiles/${scene.owner}`).get()).data(), { postsCount: 1, displayName: "8.2 の種" });
    // 通報の文書は消さない（要件 7.6）
    assert.equal(await docExists(`reports/e82-report-${RUN}`), true);
    assert.deepEqual(authCalls, []);
  });

  test("8.2 E5（断る・対象が変わった・要件 6.3, 11.8）: 一覧の後に写真を置き直すと、書く口・写す口・消す口を失敗させる包みでも、新しい合言葉を出して 1。文書・控え・写真は変わらない", async () => {
    const scene = SCENES.photo;
    const { word: old } = await listedWord(scene.post);
    const [, thumb] = pathsOf(scene);
    await bucket.file(thumb).save(JPEG, { resumable: false, contentType: "image/jpeg" });
    const postBefore = (await db.doc(`posts/${scene.post}`).get()).data();
    const generationsBefore = await Promise.all(pathsOf(scene).map(generationOf));
    const failWrites = (fn) =>
      db.runTransaction((tx) => {
        const fail = () => {
          throw INJECTED;
        };
        return fn({ get: (ref) => tx.get(ref), create: fail, set: fail, update: fail, delete: fail });
      });
    const writeFailDb = {
      collection: (name) => {
        const base = db.collection(name);
        return {
          doc: (id) => {
            const ref = base.doc(id);
            return { get: () => ref.get(), update: () => Promise.reject(INJECTED), set: () => Promise.reject(INJECTED), delete: () => Promise.reject(INJECTED) };
          },
          where: (...args) => base.where(...args),
        };
      },
      runTransaction: failWrites,
      batch: () => {
        throw INJECTED;
      },
    };
    const readOnlyGateway = { stat: (path) => gateway.stat(path), list: (prefix) => gateway.list(prefix), copy: () => Promise.reject(INJECTED), remove: () => Promise.reject(INJECTED) };
    const { lines, exitCode } = await confirm(scene.post, old, { database: writeFailDb, photos: readOnlyGateway });
    assert.equal(exitCode, 1, lines.join("\n"));
    assert.ok(lines.includes("渡された合言葉が、今の一覧に合わないので、消さない（何も消していない・何も書いていない）"), lines.join("\n"));
    const fresh = wordOf(lines);
    assert.match(fresh ?? "", /^[0-9a-f]{8}$/);
    assert.notEqual(fresh, old);
    assert.deepEqual((await db.doc(`posts/${scene.post}`).get()).data(), postBefore);
    assert.equal(await docExists(`moderationRecords/${scene.post}`), false);
    assert.deepEqual(await Promise.all(pathsOf(scene).map(generationOf)), generationsBefore);
  });

  test("8.2 E5（途中で失敗させて続きから・要件 6.4, 6.5）: 写真 1 枚の消す口を失敗させると、ほかを消して文書を消さずに 1（投稿は private・控えあり）。delete からやり直せば 0", async () => {
    const scene = SCENES.photo;
    const [, thumb] = pathsOf(scene);
    const { word } = await listedWord(scene.post);
    const failingGateway = {
      stat: (path) => gateway.stat(path),
      list: (prefix) => gateway.list(prefix),
      copy: () => Promise.reject(INJECTED),
      remove: (path, generation) => (path === thumb ? Promise.reject(INJECTED) : gateway.remove(path, generation)),
    };
    const first = await confirm(scene.post, word, { photos: failingGateway });
    assert.equal(first.exitCode, 1, first.lines.join("\n"));
    for (const line of [
      "  - 元の場所の写真: 消す途中で失敗した 1 枚（e82-injected）",
      "  - 読み直したら、写真が残っていた（元の場所 1 枚・運営だけの場所 0 枚。文書は消していない）",
      `  続きから（一覧と新しい合言葉を出す）: node scripts/post-admin.js delete ${scene.post}`,
    ]) {
      assert.ok(first.lines.includes(line), `無い行: ${line}\n${first.lines.join("\n")}`);
    }
    assert.equal((await db.doc(`posts/${scene.post}`).get()).data().visibility, "private");
    assert.equal(await docExists(`moderationRecords/${scene.post}`), true);
    assert.deepEqual(await Promise.all(pathsOf(scene).map(exists)), [false, true, false]);
    // 続きから（包みを外す）
    const again = await listedWord(scene.post);
    assertFinished(await confirm(scene.post, again.word));
    await assertGone(scene);
  });

  test("8.2 E5（数え直しの失敗 → 文書が無く控えだけから続き・2026-12-25 の決定）: 数え直しに失敗すると文書を消して控えを残して 1。次の 1 回目は文書 0 件で、その合言葉で控えを消して 0", async () => {
    const scene = SCENES.count;
    const { word } = await listedWord(scene.post);
    const countFailDb = {
      collection: (name) => (name === "users" ? { doc: () => ({ update: () => Promise.reject(INJECTED) }) } : db.collection(name)),
      runTransaction: (fn) => db.runTransaction(fn),
      batch: () => {
        throw INJECTED;
      },
    };
    const first = await confirm(scene.post, word, { database: countFailDb });
    assert.equal(first.exitCode, 1, first.lines.join("\n"));
    assert.ok(first.lines.includes("  - 投稿数: 数え直せなかった（e82-injected。控えは残した）"), first.lines.join("\n"));
    assert.equal(await docExists(`posts/${scene.post}`), false);
    assert.equal(await docExists(`moderationRecords/${scene.post}`), true);
    assert.equal((await db.doc(`users/${scene.owner}`).get()).data().postsCount, 40);
    const again = await listedWord(scene.post);
    assert.ok(again.lines.includes("  - 投稿の文書: 0 件（もう無い）"), again.lines.join("\n"));
    const second = await confirm(scene.post, again.word);
    assertFinished(second);
    assert.ok(second.lines.includes("  - 公開範囲・控え: 投稿の文書が一覧のときから無いので、隠すトランザクションは流していない"), second.lines.join("\n"));
    await assertGone(scene);
    assert.equal((await db.doc(`users/${scene.owner}`).get()).data().postsCount, 0);
    assert.equal((await db.doc(`publicProfiles/${scene.owner}`).get()).data().postsCount, 0);
  });

  test("8.2 E5（戻した後・公開・2026-12-25 の決定）: 写真を消す前に、控えを隠したものとして書き直して private にし、運営だけの場所の控えに無い物も含めて全部を消して 0", async () => {
    const scene = SCENES.restored;
    const { word, lines } = await listedWord(scene.post);
    assert.ok(
      lines.includes("公開範囲: private でない（消すときは先に、hide と同じ手で控えを隠したものとして書き直し、非公開にする。写真は移さない）"),
      lines.join("\n")
    );
    const seen = {};
    const result = await confirm(scene.post, word, { photos: watchingGateway(scene, seen) });
    assertFinished(result);
    assert.ok(result.lines.includes("  - 控え: 戻した後だったので、新しく隠すものとして書き直した"), result.lines.join("\n"));
    assert.ok(result.lines.includes("  - 運営だけの場所の写真: 一覧の 1 枚のうち、消した 1 枚・もう無かった 0 枚"), result.lines.join("\n"));
    assert.equal(seen.post.visibility, "private");
    assert.equal(seen.record.restoredAt, undefined);
    await assertGone(scene);
    assert.deepEqual(authCalls, []);
  });
});

// MARK: - 8.3 E6 と --leave-skipped（道具の cmdShow・cmdPending・cmdDelete で）
//
// 本物の Firestore と Storage で、2 つの場面を見る。場面ごとに持ち主を分ける（投稿数の答えをほかの場面に左右させないため）。
//   - gone（E6）: hide で写真を運営だけの場所へ移した後に、投稿の文書を Admin で消す。show・pending・delete の一覧が
//     書かずに動き、一覧に控えの skippedCount の 1 行が出る。形が合わない写真の位置は文書と一緒に無くなったので、
//     --leave-skipped は「要らない」で断り、--confirm だけで運営だけの場所と控えを消して 0（2026-12-25 利用者の決定）。
//   - kept: 文書に形が合わない写真の参照がある投稿。--confirm だけは断り、--leave-skipped で残すと決めてほかを消して 1。
// どちらの場面も、形が合わない写真（ほかの人の写真の形の置き場所）を本物の Storage に置き、道具がその置き場所に
// 読む・一覧する・写す・消す口を 1 度も向けないことと、最後にその写真が同じ世代のまま残ることを見る
// （置かないと、「残った」が空と空の一致で通ってしまうため）。
// ⚠️ 断る側の「書かない」は、書く口・写す口・消す口を失敗させる包みで見る（エミュレーターは、同じ値を書き直しても
//    更新時刻が変わらないので、更新時刻では測れない）。文書の中身・控え・写真の世代も読み直す。
// ⚠️ pending は控えの集まり全体を読むので、その投稿 ID の行だけを見る（件数は、ほかの節の種で変わる）。

describe("8.3 E6 と --leave-skipped（cmdShow・cmdPending・cmdDelete）", () => {
  const INJECTED = Object.assign(new Error("8.3: 差し込んだ失敗"), { code: "e83-injected" });
  const gateway = createPostPhotoGateway({ bucket });
  /** 形が合わない写真の持ち主（ほかの人）。この uid を含む置き場所に道具の口が向いたら、記録して失敗させる */
  const OTHER83 = `e83-other-${RUN}`;
  /** 場面ごとの持ち主と投稿 */
  const SCENES = {
    gone: { owner: `e83-o-gone-${RUN}`, post: `e83-gone-${RUN}` },
    kept: { owner: `e83-o-kept-${RUN}`, post: `e83-kept-${RUN}` },
  };
  const pathsOf = ({ owner, post }, kinds) => kinds.map((kind) => `${kind}/${owner}/public/${post}.jpg`);
  /** gone は本体とサムネイル、kept は本体・サムネイル・元の写真 */
  const GONE_PATHS = pathsOf(SCENES.gone, ["posts", "thumbnails"]);
  const KEPT_PATHS = pathsOf(SCENES.kept, ["posts", "thumbnails", "originals"]);
  /** 場面ごとの、形が合わない写真の置き場所（文書の images[1].storagePath に書き、本物の Storage にも置く） */
  const otherPathOf = ({ post }) => `posts/${OTHER83}/public/${post}.jpg`;
  /** 種を置いたときの、形が合わない写真の世代（置き場所 → 世代） */
  const otherGenerations = new Map();
  /** 道具の口が、形が合わない写真の置き場所に向いた記録（どの場面でも空のはず） */
  const touchedOther = [];
  const touches = (path) => {
    if (typeof path !== "string" || !path.includes(OTHER83)) return false;
    touchedOther.push(path);
    return true;
  };
  /** 形が合わない写真の置き場所に口が向いたら記録して失敗し、ほかは本物のゲートウェイ */
  const guardedGateway = {
    stat: (path) => (touches(path) ? Promise.reject(INJECTED) : gateway.stat(path)),
    list: (prefix) => (touches(prefix) ? Promise.reject(INJECTED) : gateway.list(prefix)),
    copy: (src, destPath, custom) => (touches(src.path) || touches(destPath) ? Promise.reject(INJECTED) : gateway.copy(src, destPath, custom)),
    remove: (path, generation) => (touches(path) ? Promise.reject(INJECTED) : gateway.remove(path, generation)),
  };
  /** 上に加えて、写す・消す口を呼んだら失敗させるゲートウェイ（読む口と一覧は本物のまま） */
  const readOnlyGateway = {
    stat: guardedGateway.stat,
    list: guardedGateway.list,
    copy: () => Promise.reject(INJECTED),
    remove: () => Promise.reject(INJECTED),
  };
  /** 消す口の最初の呼び出しの直前に、投稿を読んでおくゲートウェイ（手順 2 が先に済んでいるかを見る） */
  const watchingGateway = (scene, seen) => ({
    ...guardedGateway,
    async remove(path, generation) {
      if (seen.post === undefined) seen.post = (await db.doc(`posts/${scene.post}`).get()).data();
      return guardedGateway.remove(path, generation);
    },
  });
  /** 呼んだら記録して失敗する Auth（hide・pending・delete は Auth に触れない） */
  const authCalls = [];
  const noAuth = {
    async getUser(uid) {
      authCalls.push(`getUser ${uid}`);
      throw INJECTED;
    },
    async updateUser(uid) {
      authCalls.push(`updateUser ${uid}`);
      throw INJECTED;
    },
  };
  /** show 用の Auth（アカウントの状態は読めるが、書く口は記録して失敗する） */
  const readableAuth = {
    getUser: async () => ({ disabled: false }),
    async updateUser(uid) {
      authCalls.push(`updateUser ${uid}`);
      throw INJECTED;
    },
  };
  /** トランザクションの書く口と、トランザクションの外の書く口を呼んだら失敗させる db（読む口・問い合わせは本物のまま） */
  const reject = () => Promise.reject(INJECTED);
  const writeFailDb = {
    collection: (name) => {
      const base = db.collection(name);
      return {
        get: () => base.get(),
        select: (...fields) => base.select(...fields),
        where: (...args) => base.where(...args),
        doc: (id) => {
          const ref = base.doc(id);
          return { get: () => ref.get(), create: reject, update: reject, set: reject, delete: reject };
        },
        add: reject,
      };
    },
    runTransaction: (fn) =>
      db.runTransaction((tx) => {
        const fail = () => {
          throw INJECTED;
        };
        return fn({ get: (ref) => tx.get(ref), create: fail, set: fail, update: fail, delete: fail });
      }),
    batch: () => {
      throw INJECTED;
    },
  };
  const deps = ({ database = db, photos = guardedGateway, auth = noAuth } = {}) => ({
    db: database,
    auth,
    photos,
    projectId: PROJECT_ID,
    bucketName: BUCKET,
    nowMs: () => Date.UTC(2026, 11, 25, 3, 0, 0),
    serverTimestamp: () => FieldValue.serverTimestamp(),
    deleteField: () => FieldValue.delete(),
  });
  /** 書く口・写す口・消す口を失敗させる包み（Auth も記録して失敗する） */
  const readOnlyDeps = (auth = noAuth) => deps({ database: writeFailDb, photos: readOnlyGateway, auth });
  const runDelete = (postId, { confirm = null, leaveSkipped = false, options } = {}) =>
    cmdDelete(options ?? readOnlyDeps(), { postId, confirm, leaveSkipped });
  const wordOf = (lines) => {
    const line = lines.find((text) => text.startsWith("合言葉: "));
    return line === undefined ? null : line.slice("合言葉: ".length, "合言葉: ".length + 8);
  };
  /** 1 回目（包みの中で流す）の合言葉と行 */
  const listedWord = async (postId) => {
    const listed = await runDelete(postId);
    assert.equal(listed.exitCode, 0, listed.lines.join("\n"));
    const word = wordOf(listed.lines);
    assert.match(word ?? "", /^[0-9a-f]{8}$/, listed.lines.join("\n"));
    return { word, lines: listed.lines };
  };
  const assertHas = (lines, expected, label = "") => {
    for (const line of expected) assert.ok(lines.includes(line), `${label} 無い行: ${line}\n${lines.join("\n")}`);
  };
  const exists = async (path) => (await bucket.file(path).exists())[0];
  const generationOf = async (path) => (await bucket.file(path).getMetadata())[0].generation;
  const heldFiles = async ({ owner, post }) => (await bucket.getFiles({ prefix: `moderation/${owner}/${post}/` }))[0];
  const heldGenerations = async (scene) =>
    Object.fromEntries((await heldFiles(scene)).map((file) => [file.name, file.metadata.generation]));
  const docExists = async (path) => (await db.doc(path).get()).exists;
  /** 形が合わない写真が、種を置いたときと同じ世代で残っていて、道具の口が 1 度も向いていない */
  const assertOtherKept = async (scene, label = "") => {
    const path = otherPathOf(scene);
    assert.equal(await exists(path), true, `${label} 形が合わない写真が無い`);
    assert.equal(await generationOf(path), otherGenerations.get(path), `${label} 形が合わない写真の世代が変わった`);
    assert.deepEqual(touchedOther, [], label);
  };
  const FINAL_CLEAN =
    "読み直した結果（元の場所・運営だけの場所・投稿の文書・控えを、もう一度読んだ）: 元の場所に残っている 0 枚・運営だけの場所に残っている 0 枚・投稿の文書: 無い・控え: 無い";
  const seedPost = (scene, paths) => ({
    userId: scene.owner,
    visibility: "public",
    caption: "8.3 の種",
    createdAt: Timestamp.fromMillis(Date.UTC(2026, 11, 24, 14, 0, 0)),
    updatedAt: Timestamp.fromMillis(Date.UTC(2026, 11, 24, 15, 30, 0)),
    likesCount: 3,
    images: [{ storagePath: paths[0], thumbnailStoragePath: paths[1] }, { storagePath: otherPathOf(scene) }],
    ...(paths[2] === undefined ? {} : { originalImages: [{ storagePath: paths[2] }] }),
  });

  before(async () => {
    for (const path of [...GONE_PATHS, ...KEPT_PATHS]) {
      await bucket.file(path).save(JPEG, {
        resumable: false,
        contentType: "image/jpeg",
        metadata: { metadata: { firebaseStorageDownloadTokens: TOKEN } },
      });
    }
    for (const scene of Object.values(SCENES)) {
      const path = otherPathOf(scene);
      await bucket.file(path).save(JPEG, { resumable: false, contentType: "image/jpeg" });
      otherGenerations.set(path, await generationOf(path));
    }
    const batch = db.batch();
    batch.set(db.doc(`posts/${SCENES.gone.post}`), seedPost(SCENES.gone, GONE_PATHS));
    batch.set(db.doc(`posts/${SCENES.kept.post}`), seedPost(SCENES.kept, KEPT_PATHS));
    for (const scene of Object.values(SCENES)) {
      batch.set(db.doc(`users/${scene.owner}`), { postsCount: 40, bio: "8.3 の種" });
      batch.set(db.doc(`publicProfiles/${scene.owner}`), { postsCount: 41, displayName: "8.3 の種" });
    }
    await batch.commit();
  });

  test("8.3 E6（隠した後に文書が無くなる・要件 1.7, 6.8, 7.7）: hide の後に投稿の文書を消しても、show・pending・delete の一覧が、書く口・写す口・消す口を失敗させる包みで動く。一覧に控えの skippedCount の 1 行が出る", async () => {
    const scene = SCENES.gone;
    const hidden = await cmdHide(deps(), { postId: scene.post });
    // 形が合わない写真があるので、hide は「まだ」にその位置を出して 1（コンソールで見る）。写真 2 枚は運営だけの場所へ移っている
    assert.equal(hidden.exitCode, 1, hidden.lines.join("\n"));
    assert.ok(
      hidden.lines.some((line) => line.startsWith("  - 形が合わない写真: 1 件（位置: images[1].storagePath。")),
      hidden.lines.join("\n")
    );
    assertHas(hidden.lines, [
      "読み直した結果（元の場所と運営だけの場所を、もう一度読んだ）: 運営だけの場所にある 2 枚・元の場所に残っている 0 枚・どちらにも無い 0 枚",
    ]);
    // 前提: 控えの skippedCount は 1 で、控えの写真の一覧に形が合わない写真は入っていない
    const record = (await db.doc(`moderationRecords/${scene.post}`).get()).data();
    assert.equal(record.skippedCount, 1);
    assert.deepEqual(record.photos.map((entry) => entry.path).sort(), [...GONE_PATHS].sort());
    await db.doc(`posts/${scene.post}`).delete();
    const heldBefore = await heldGenerations(scene);
    assert.equal(Object.keys(heldBefore).length, 2);

    // show（Auth は読めるものを渡す）
    const shown = await cmdShow(readOnlyDeps(readableAuth), { postId: scene.post });
    assert.equal(shown.exitCode, 0, shown.lines.join("\n"));
    assertHas(shown.lines, [
      "投稿の文書: 無い（消されたか、投稿 ID が違う）",
      `  消す（控えと運営だけの場所が残っている）: node scripts/post-admin.js delete ${scene.post}`,
    ], "show");
    assert.ok(shown.lines.some((line) => line.startsWith("隠しているか: 隠している（")), shown.lines.join("\n"));

    // pending（その投稿 ID の行だけを見る）
    const pending = await cmdPending(readOnlyDeps(), { command: "pending" });
    assert.equal(pending.exitCode, 0, pending.lines.join("\n"));
    const row = pending.lines.find((line) => line.startsWith(`  - ${scene.post}・隠している・`)) ?? "";
    assert.ok(row.endsWith("・投稿の文書: 無い"), `${row}\n${pending.lines.join("\n")}`);

    // delete の 1 回目
    const { word, lines } = await listedWord(scene.post);
    assertHas(lines, [
      "控え: ある（隠している）",
      "  - 写真: 0 枚（元の場所）",
      "  - サムネイル: 0 枚（元の場所）",
      "  - 運営だけの場所へ移した写真: 2 枚（うち控えの写真に無い物 0 件）",
      "  - 投稿の文書: 0 件（もう無い）",
      "  - 形が合わない写真: 0 件（道具では消さない）",
      "隠したときに形が合わなかった写真（控えの数）: 1 件（投稿の文書が無いので、位置は分からない。道具では消さない）",
      `  消す（文書は戻せない。一覧を見直してから流す）: node scripts/post-admin.js delete ${scene.post} --confirm ${word}`,
    ], "delete");

    // どれも書いていない: 控え・運営だけの場所の世代は同じ、文書は無いまま
    assert.deepEqual((await db.doc(`moderationRecords/${scene.post}`).get()).data(), record);
    assert.deepEqual(await heldGenerations(scene), heldBefore);
    assert.equal(await docExists(`posts/${scene.post}`), false);
    await assertOtherKept(scene);
    assert.deepEqual(authCalls, []);
  });

  test("8.3 E6（形が合わない写真が 1 枚も無い・2026-12-25 の決定）: 文書が無く控えだけの投稿に --leave-skipped を付けると、包みの中で「要らない」と一覧を出して 1。同じ合言葉で --confirm だけなら、運営だけの場所と控えを消して 0。形が合わない写真は同じ世代で残る", async () => {
    const scene = SCENES.gone;
    const { word } = await listedWord(scene.post);
    const recordBefore = (await db.doc(`moderationRecords/${scene.post}`).get()).data();
    const heldBefore = await heldGenerations(scene);

    // 断る側: --leave-skipped は要らない（書く口・写す口・消す口を失敗させる包みで）
    const refused = await runDelete(scene.post, { confirm: word, leaveSkipped: true });
    assert.equal(refused.exitCode, 1, refused.lines.join("\n"));
    assertHas(refused.lines, [
      "--leave-skipped は要らない（形が合わない写真が無い）。何も消していない・何も書いていない",
      `  消す（文書は戻せない。一覧を見直してから流す）: node scripts/post-admin.js delete ${scene.post} --confirm ${word}`,
    ]);
    assert.equal(refused.lines.some((line) => line.startsWith("残したもの")), false, refused.lines.join("\n"));
    assert.deepEqual((await db.doc(`moderationRecords/${scene.post}`).get()).data(), recordBefore);
    assert.deepEqual(await heldGenerations(scene), heldBefore);

    // 対照: 同じ合言葉で --confirm だけなら消えて 0（隠すトランザクションは流さない）
    const result = await runDelete(scene.post, { confirm: word, options: deps() });
    assert.equal(result.exitCode, 0, result.lines.join("\n"));
    assertHas(result.lines, [
      "  - 公開範囲・控え: 投稿の文書が一覧のときから無いので、隠すトランザクションは流していない",
      "  - 運営だけの場所の写真: 一覧の 2 枚のうち、消した 2 枚・もう無かった 0 枚",
      "  - 控え: 消した",
      "まだのこと: 無い",
      FINAL_CLEAN,
    ]);
    assert.equal(result.lines.some((line) => line.startsWith("残したもの")), false, result.lines.join("\n"));
    assert.equal((await heldFiles(scene)).length, 0);
    assert.equal(await docExists(`moderationRecords/${scene.post}`), false);
    // 数え直しは、消した後の数（この持ち主の投稿は 0 件）。ほかの項目は変わらない
    assert.deepEqual((await db.doc(`users/${scene.owner}`).get()).data(), { postsCount: 0, bio: "8.3 の種" });
    assert.deepEqual((await db.doc(`publicProfiles/${scene.owner}`).get()).data(), { postsCount: 0, displayName: "8.3 の種" });
    await assertOtherKept(scene);
    assert.deepEqual(authCalls, []);
  });

  test("8.3（断る・形が合わない写真・要件 6.4, 11.8）: 文書に形が合わない写真があれば、--confirm だけでは、包みの中で何も消さずに件数と位置を出して 1。文書・控え・写真の世代は変わらない", async () => {
    const scene = SCENES.kept;
    const { word, lines: listed } = await listedWord(scene.post);
    const skippedLine = "⚠️ 形が合わない写真: 1 件（位置: images[1].storagePath）。--confirm だけでは何も消さない";
    assertHas(listed, [
      "  - 形が合わない写真: 1 件（道具では消さない）",
      skippedLine,
      `  形が合わない写真を残すと決めたうえで消す（文書は戻せない）: node scripts/post-admin.js delete ${scene.post} --confirm ${word} --leave-skipped`,
    ]);
    const postBefore = (await db.doc(`posts/${scene.post}`).get()).data();
    const generationsBefore = await Promise.all(KEPT_PATHS.map(generationOf));

    const refused = await runDelete(scene.post, { confirm: word });
    assert.equal(refused.exitCode, 1, refused.lines.join("\n"));
    assertHas(refused.lines, ["形が合わない写真があるので、--confirm だけでは消さない（何も消していない・何も書いていない）", skippedLine]);
    assert.equal(refused.lines.some((line) => line.startsWith("残したもの")), false, refused.lines.join("\n"));
    assert.deepEqual((await db.doc(`posts/${scene.post}`).get()).data(), postBefore);
    assert.equal(await docExists(`moderationRecords/${scene.post}`), false);
    assert.deepEqual(await Promise.all(KEPT_PATHS.map(generationOf)), generationsBefore);
    await assertOtherKept(scene);
    assert.deepEqual(authCalls, []);
  });

  test("8.3（--leave-skipped・残すと決めて消す・要件 6.4, 6.6）: 同じ合言葉に --leave-skipped を足すと、形が合わない写真には口を向けずに残し、写真 3 枚・文書・控えを消して 1。残した件数と位置を出し、続きからの 1 行は出さない。写真を消す前に投稿は private だった", async () => {
    const scene = SCENES.kept;
    const { word } = await listedWord(scene.post);
    const seen = {};
    const result = await runDelete(scene.post, { confirm: word, leaveSkipped: true, options: deps({ photos: watchingGateway(scene, seen) }) });
    assert.equal(result.exitCode, 1, result.lines.join("\n"));
    assertHas(result.lines, [
      "  - 元の場所の写真: 一覧の 3 枚のうち、消した 3 枚・もう無かった 0 枚",
      "  - 投稿の文書: 消した",
      "  - 控え: 消した",
      "まだのこと: 無い",
      "残したもの: 形が合わない写真 1 件（位置: images[1].storagePath）。道具では読んでも消してもいない",
      "  位置を控えておく（文書と控えを消した後は、道具からはたどれない。手順書の 5 章）",
      FINAL_CLEAN,
    ]);
    assert.equal(result.lines.some((line) => line.startsWith("  続きから")), false, result.lines.join("\n"));
    assert.equal(seen.post.visibility, "private");
    for (const path of KEPT_PATHS) assert.equal(await exists(path), false, path);
    assert.equal((await heldFiles(scene)).length, 0);
    assert.equal(await docExists(`posts/${scene.post}`), false);
    assert.equal(await docExists(`moderationRecords/${scene.post}`), false);
    await assertOtherKept(scene);
    assert.deepEqual(authCalls, []);
  });
});
