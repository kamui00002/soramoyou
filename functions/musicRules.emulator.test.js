//
// 「投稿に付ける曲」の rules を、Firestore と Storage のエミュレーターで本物の要求として評価するテスト ⭐️☁️
//   - firestore.rules: musicTracks（曲の一覧。読むのは誰でも・クライアントからは書けない）
//   - firestore.rules: posts.musicTrackId（曲の ID。無いか、小文字の英数字とハイフンの 1〜64 字）
//   - storage.rules:   music/（曲の音声。読むのは誰でも・クライアントからは書けない）
//   設計は docs/design-music.md §1。検証の番号は同 §1.5 の表の番号と同じ
//
// 実行（functions/ の npm run test:emulator に登録済み。--project demo-soramoyou-security で起きる。単体ならリポジトリの根で）:
//   firebase emulators:exec --only firestore,storage --project demo-soramoyou-security \
//     "node --test functions/musicRules.emulator.test.js"
//
// ■ 何を確かめるか（テスト名の頭の「検証N:」は下の番号）
//   検証1:  未ログインで musicTracks の 1 件を読める
//   検証2:  未ログインで musicTracks の一覧を読める
//   検証3:  ログインしていても musicTracks を作れない・書き換えられない・消せない
//   検証4:  musicTrackId つきの投稿を作れる（1 字・64 字の端も）
//   検証5:  musicTrackId の無い投稿を作れる（今までどおり＝旧版の iOS・Android の書き込み）
//   検証6:  形の違う musicTrackId の投稿は作れない（数値・65 字・大文字と _・空文字・null でない別の型）
//   検証7:  持ち主は musicTrackId を足せる・変えられる・消せる
//   検証8:  持ち主でも、形の違う musicTrackId には書き換えられない
//   検証9:  他人は musicTrackId を足せない・変えられない・消せない
//   検証10: 他人のいいね +1 は、曲つきの投稿でも通る（検証9 の対照）
//   検証11: 未ログインで Storage の music/ のファイルを読める
//   検証12: ログインしていても Storage の music/ に置けない・消せない
//
// ■ 書き方の約束（imageUrlShapeRules.emulator.test.js・postsFollowersStorage.emulator.test.js と同じ型）
//   - 要求は firebase-admin でなく、アプリの SDK と同じ REST の入口に fetch で送る（firebase-admin はルールを通らない）。
//     ID トークンはエミュレーターが受け付ける署名なしの JWT（rules の request.auth.uid は user_id から入る）
//   - 下ごしらえ（的になる文書・ファイルを置く）は管理者（Bearer owner）で行い、確かめる対象のルールを通さない
//   - 拒否のケースだけでは「判定が効いている」証拠にならない（要求の形の間違いでも 4xx になる）。
//     拒否のケースは、1 か所だけが違う「通る側」と必ず対にする
//     （検証3 ↔ 管理者の下ごしらえが通ること／検証6・8 ↔ 検証4・7／検証9 ↔ 検証7・10／検証12 ↔ 管理者の下ごしらえ）
//   - 文書 ID・uid・ファイル名は実行ごと・テストごとに変える
//   - 1 つの test に 1 つの確かめだけを置く（assert は最初の失敗で止まるので、まとめると後ろのケースの結果が見えない）
//   - Storage の読み取りにダウンロードのトークンを付けない（付けるとルールを通らない）
//
// ⚠️ 本番へ要求を送る事故の柵: 宛先がエミュレーター（127.0.0.1・localhost・[::1]）でない、または
//    プロジェクト ID が demo- で始まらないときは、何も送らずに終了コード 1 で止める。skip にはしない
//    （skip は「何も確かめていない緑」に化けるため）。
//
// ⚠️ 陽性対照（実施日を書く）: 先に「わざと壊した rules」で赤になるのを確かめてから通す。
//    リポジトリの rules は触らず、一時フォルダの写しを壊して読ませる。壊し方と、赤になるはずのもの:
//    ① firestore: isValidMusicTrackId を常に true にする
//       （赤になるはず: 検証6 の 5 件・検証8 の 1 件＝6 件）
//    ② firestore: isValidMusicTrackId の正規表現を [a-z0-9-]+ にする（長さの上限を外す）
//       （赤になるはず: 検証6 の 65 字の 1 件）
//    ③ firestore: isValidMusicTrackId の正規表現を [a-zA-Z0-9_-]{1,64} にする（大文字と _ を通す）
//       （赤になるはず: 検証6 の大文字と _ の 1 件と、検証8 の 1 件＝2 件）
//    ④ firestore: isValidMusicTrackId の正規表現を [a-z0-9-]{0,64} にする（空文字を通す）
//       （赤になるはず: 検証6 の空文字の 1 件）
//    ⑤ firestore: isValidPost から isValidMusicTrackId の行を消す
//       （赤になるはず: ① と同じ 6 件）
//    ⑥ firestore: musicTracks の allow write を if isAuthenticated() にする
//       （赤になるはず: 検証3 の 3 件）
//    ⑦ firestore: musicTracks の allow read を if isAuthenticated() にする
//       （赤になるはず: 検証1・検証2 の 2 件）
//    ⑧ firestore: isCountOnlyUpdate の affectedKeys().hasOnly の一覧に 'musicTrackId' を足し、
//       鍵の数が同じという条件（keys().size() == existing.keys().size()）を消す
//       （赤になるはず: 検証9 の 3 件と、検証8 の 1 件＝4 件。検証8 は、持ち主の形の違う更新が
//         「カウントだけの更新」の道から通ってしまうため）
//    ⑨ storage: music/ の allow write を if request.auth != null にする
//       （赤になるはず: 検証12 の 2 件）
//    ⑩ storage: music/ の allow read を if request.auth != null にする
//       （赤になるはず: 検証11 の 1 件）
//    【結果】このファイルの末尾の「陽性対照の記録」に書く
//

"use strict";

// MARK: - 柵（ここより前で通信しない）

const FIRESTORE_HOST = process.env.FIRESTORE_EMULATOR_HOST;
const STORAGE_HOST = process.env.FIREBASE_STORAGE_EMULATOR_HOST;
const PROJECT_ID = process.env.GCLOUD_PROJECT;
const LOOPBACK = /^(127\.0\.0\.1|localhost|\[::1\]):\d+$/;
if (!FIRESTORE_HOST || !LOOPBACK.test(FIRESTORE_HOST) || !STORAGE_HOST || !LOOPBACK.test(STORAGE_HOST)) {
  console.error(
    "Firestore と Storage のエミュレーターを指していないため中止した（本番へ要求を送らないため）。" +
      ` firestore=${FIRESTORE_HOST ?? "(未設定)"} storage=${STORAGE_HOST ?? "(未設定)"}`
  );
  process.exit(1);
}
if (!PROJECT_ID || !PROJECT_ID.startsWith("demo-")) {
  console.error(`プロジェクト ID が demo- で始まらないため中止した: ${PROJECT_ID ?? "(未設定)"}`);
  process.exit(1);
}

const test = require("node:test");
const assert = require("node:assert/strict");

const DOCUMENTS = `projects/${PROJECT_ID}/databases/(default)/documents`;
const FIRESTORE = `http://${FIRESTORE_HOST}/v1/${DOCUMENTS}`;
const BUCKET = `${PROJECT_ID}.appspot.com`;
const STORAGE = `http://${STORAGE_HOST}/v0/b/${BUCKET}/o`;

// MARK: - 道具（認証）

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

/** 管理者（エミュレーターの owner。ルールを通らない）と、未ログインの印 */
const ADMIN = Symbol("admin");
const GUEST = null;

/** Firestore の認証のヘッダー。GUEST はヘッダーなし */
function firestoreAuth(who) {
  if (who === ADMIN) return { Authorization: "Bearer owner" };
  return who ? { Authorization: `Bearer ${idToken(who)}` } : {};
}

/** Storage の認証のヘッダー（Storage は Firebase <トークン> の形）。GUEST はヘッダーなし */
function storageAuth(who) {
  if (who === ADMIN) return { Authorization: "Bearer owner" };
  return who ? { Authorization: `Firebase ${idToken(who)}` } : {};
}

// MARK: - 道具（Firestore）

/** 文書へのパス */
function docPath(collection, docId) {
  return `${collection}/${encodeURIComponent(docId)}`;
}

/** 下ごしらえ: collection/docId を管理者で置く */
async function seedDoc(collection, docId, fields) {
  const res = await fetch(`${FIRESTORE}/${docPath(collection, docId)}`, {
    method: "PATCH",
    headers: { ...firestoreAuth(ADMIN), "Content-Type": "application/json" },
    body: JSON.stringify({ fields }),
  });
  await res.arrayBuffer();
  assert.equal(res.status, 200, `下ごしらえ: ${collection}/${docId} を置けなかった`);
}

/** collection/docId を 1 件読む（ルールでは get）。HTTP の状態を返す */
async function getDoc(who, collection, docId) {
  const res = await fetch(`${FIRESTORE}/${docPath(collection, docId)}`, { headers: firestoreAuth(who) });
  await res.arrayBuffer();
  return res.status;
}

/**
 * 一覧を取る（SDK の getDocuments と同じ runQuery の入口。ルールでは list）。HTTP の状態を返す。
 * runQuery の応答は配列のストリームなので、状態が 200 でも中に error があればその code を返す
 */
async function listDocs(who, collection) {
  const res = await fetch(`${FIRESTORE}:runQuery`, {
    method: "POST",
    headers: { ...firestoreAuth(who), "Content-Type": "application/json" },
    body: JSON.stringify({ structuredQuery: { from: [{ collectionId: collection }] } }),
  });
  const text = await res.text();
  if (res.status !== 200) return res.status;
  const parts = [].concat(JSON.parse(text));
  const failed = parts.find((p) => p && p.error);
  return failed ? failed.error.code : 200;
}

/** collection/docId を作る（SDK の setData と同じ createDocument の入口）。HTTP の状態を返す */
async function createDoc(who, collection, docId, fields) {
  const res = await fetch(`${FIRESTORE}/${collection}?documentId=${encodeURIComponent(docId)}`, {
    method: "POST",
    headers: { ...firestoreAuth(who), "Content-Type": "application/json" },
    body: JSON.stringify({ fields }),
  });
  await res.arrayBuffer();
  return res.status;
}

/**
 * 既にある collection/docId の項目を書き換える（SDK の updateData と同じ PATCH。ルールでは update）。HTTP の状態を返す
 * - mask は書き換える項目の名前。既定は fields の鍵。mask にあって fields に無い項目は消える
 *   （SDK の FieldValue.delete() と同じ形）
 */
async function updateDoc(who, collection, docId, fields, mask = Object.keys(fields)) {
  const params = new URLSearchParams({ "currentDocument.exists": "true" });
  for (const field of mask) params.append("updateMask.fieldPaths", field);
  const res = await fetch(`${FIRESTORE}/${docPath(collection, docId)}?${params}`, {
    method: "PATCH",
    headers: { ...firestoreAuth(who), "Content-Type": "application/json" },
    body: JSON.stringify({ fields }),
  });
  await res.arrayBuffer();
  return res.status;
}

/** collection/docId を消す。HTTP の状態を返す */
async function deleteDoc(who, collection, docId) {
  const res = await fetch(`${FIRESTORE}/${docPath(collection, docId)}`, {
    method: "DELETE",
    headers: firestoreAuth(who),
  });
  await res.arrayBuffer();
  return res.status;
}

// MARK: - 道具（Storage）

/**
 * 音声に見立てたファイルを 1 つ置く（multipart の 1 回の要求。SDK の putData と同じ入口）。HTTP の状態を返す
 * - 中身は数バイトの見立て（ルールは中身を見ない。本物の曲はリポジトリに置かない）
 */
async function uploadFile(path, who) {
  const boundary = "music-test-boundary";
  const meta = JSON.stringify({ name: path, contentType: "audio/mp4" });
  const body = Buffer.concat([
    Buffer.from(`--${boundary}\r\nContent-Type: application/json; charset=utf-8\r\n\r\n${meta}\r\n`),
    Buffer.from(`--${boundary}\r\nContent-Type: audio/mp4\r\n\r\n`),
    Buffer.from([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70]), // m4a の頭（ftyp）に見立てたバイト
    Buffer.from(`\r\n--${boundary}--\r\n`),
  ]);
  const res = await fetch(`${STORAGE}?name=${encodeURIComponent(path)}`, {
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

/** 下ごしらえ: 管理者でファイルを置く（失敗したらテストを止める） */
async function seedFile(path) {
  assert.equal(await uploadFile(path, ADMIN), 200, `下ごしらえ: ${path} を置けなかった`);
}

/** ファイルの中身を取る（トークンは付けない＝必ずルールを通る）。HTTP の状態を返す */
async function getFile(path, who) {
  const res = await fetch(`${STORAGE}/${encodeURIComponent(path)}?alt=media`, { headers: storageAuth(who) });
  await res.arrayBuffer();
  return res.status;
}

/** ファイルを消す。HTTP の状態を返す */
async function deleteFile(path, who) {
  const res = await fetch(`${STORAGE}/${encodeURIComponent(path)}`, { method: "DELETE", headers: storageAuth(who) });
  await res.arrayBuffer();
  return res.status;
}

// MARK: - 実行ごとに変える印

const RUN = Date.now().toString(36);
/** 実行ごとの uid・文書 ID・ファイル名（取り違えないよう用途の名前を付ける） */
const key = (name) => `${name}-${RUN}`;

// MARK: - REST の値

const str = (v) => ({ stringValue: v });
const int = (n) => ({ integerValue: String(n) });
const bool = (b) => ({ booleanValue: b });
const arr = (values) => ({ arrayValue: { values } });
const map = (fields) => ({ mapValue: { fields } });
const now = () => ({ timestampValue: new Date().toISOString() });

// MARK: - 文書の中身

/** 「その項目を入れない」の印 */
const OMIT = Symbol("omit");

/** 通る形の写真の URL（本番の現物と同じ形。写真の形のルールはこのテストの対象でない） */
const IMAGE_URL =
  "https://firebasestorage.googleapis.com:443/v0/b/soramoyou-ios.firebasestorage.app/o/" +
  "posts%2Fu1%2Fpublic%2Fa.jpg?alt=media&token=0a1b2c3d-4e5f";

/** 写真 1 枚（アプリの ImageInfo.toFirestoreData と同じ項目） */
function imageEntry() {
  return map({
    url: str(IMAGE_URL),
    thumbnail: str(IMAGE_URL),
    width: int(1080),
    height: int(1440),
    order: int(0),
    storagePath: str("posts/u1/public/0.jpg"),
  });
}

/**
 * 投稿の中身（アプリの Post.toFirestoreData と同じ主な項目）。
 * musicTrackId は REST の値。OMIT で入れない（＝曲なしの投稿・旧版の書き込み）
 */
function postFields(uid, postId, musicTrackId = OMIT) {
  const fields = {
    postId: str(postId),
    userId: str(uid),
    images: arr([imageEntry()]),
    visibility: str("public"),
    likesCount: int(3),
    commentsCount: int(2),
    createdAt: now(),
    updatedAt: now(),
    caption: str("c"),
  };
  if (musicTrackId !== OMIT) fields.musicTrackId = musicTrackId;
  return fields;
}

/** 曲 1 つの中身（scripts/music-admin.js が書く形。docs/design-music.md §1.1） */
function trackFields(trackId) {
  return {
    trackId: str(trackId),
    title: str("あさやけ"),
    mood: str("calm"),
    durationSec: int(30),
    storagePath: str(`music/${trackId}.m4a`),
    bytes: int(480000),
    order: int(0),
    isActive: bool(true),
    addedAt: now(),
  };
}

// MARK: - 登場人物と的

const POSTER = key("poster"); // 投稿の持ち主
const OTHER = key("other"); // 他人（ログインはしている）
const LISTENER = key("listener"); // 曲を聴くだけの人（ログインはしている）

const POSTS = "posts";
const TRACKS = "musicTracks";

/** 通る ID */
const TRACK_ID = "sora-001";
const TRACK_ID_OTHER = "sora-002";
const TRACK_ID_MIN = "a"; // 1 字
const TRACK_ID_MAX = "a".repeat(64); // 64 字

// 検証1〜3: 曲の一覧（文書 ID は実行ごとに変える）
const TRACK_READ = key("track-read");
const TRACK_UPDATE = key("track-update");
const TRACK_DELETE = key("track-delete");

// 検証7〜10: 更新の的（1 つのテストに 1 つの投稿）
const POST_OWNER_ADD = key("post-owner-add"); // 曲なし → 持ち主が足す
const POST_OWNER_CHANGE = key("post-owner-change"); // 曲つき → 持ち主が変える
const POST_OWNER_REMOVE = key("post-owner-remove"); // 曲つき → 持ち主が消す
const POST_OWNER_BAD = key("post-owner-bad"); // 曲つき → 持ち主が形の違う ID に変える
const POST_OTHER_ADD = key("post-other-add"); // 曲なし → 他人が足す
const POST_OTHER_CHANGE = key("post-other-change"); // 曲つき → 他人が変える
const POST_OTHER_REMOVE = key("post-other-remove"); // 曲つき → 他人が消す
const POST_OTHER_LIKE = key("post-other-like"); // 曲つき → 他人がいいね +1

// 検証11・12: 音声（ファイル名は実行ごとに変える）
const FILE_READ = `music/${key("read")}.m4a`;
const FILE_DELETE = `music/${key("delete")}.m4a`;
const FILE_UPLOAD = `music/${key("upload")}.m4a`;

test.before(async () => {
  for (const trackId of [TRACK_READ, TRACK_UPDATE, TRACK_DELETE]) {
    await seedDoc(TRACKS, trackId, trackFields(trackId));
  }
  for (const postId of [POST_OWNER_ADD, POST_OTHER_ADD]) {
    await seedDoc(POSTS, postId, postFields(POSTER, postId));
  }
  for (const postId of [
    POST_OWNER_CHANGE,
    POST_OWNER_REMOVE,
    POST_OWNER_BAD,
    POST_OTHER_CHANGE,
    POST_OTHER_REMOVE,
    POST_OTHER_LIKE,
  ]) {
    await seedDoc(POSTS, postId, postFields(POSTER, postId, str(TRACK_ID)));
  }
  await seedFile(FILE_READ);
  await seedFile(FILE_DELETE);
});

/** 投稿を作る（文書 ID はテストごとに変える） */
async function createPost(name, musicTrackId) {
  const postId = key(name);
  return createDoc(POSTER, POSTS, postId, postFields(POSTER, postId, musicTrackId));
}

// MARK: - 検証1・2: 曲の一覧は誰でも読める

test("検証1: 未ログインで musicTracks の 1 件を読める", async () => {
  assert.equal(await getDoc(GUEST, TRACKS, TRACK_READ), 200);
});

test("検証2: 未ログインで musicTracks の一覧を読める", async () => {
  assert.equal(await listDocs(GUEST, TRACKS), 200);
});

// MARK: - 検証3: 曲の一覧はクライアントから書けない（対照: test.before の管理者の下ごしらえは通っている）

test("検証3: ログインしていても musicTracks を作れない", async () => {
  const trackId = key("track-create");
  assert.equal(await createDoc(LISTENER, TRACKS, trackId, trackFields(trackId)), 403);
});

test("検証3: ログインしていても musicTracks を書き換えられない", async () => {
  assert.equal(await updateDoc(LISTENER, TRACKS, TRACK_UPDATE, { isActive: bool(false) }), 403);
});

test("検証3: ログインしていても musicTracks を消せない", async () => {
  assert.equal(await deleteDoc(LISTENER, TRACKS, TRACK_DELETE), 403);
});

// MARK: - 検証4・5: 投稿の作成で通る形

test("検証4: musicTrackId つきの投稿を作れる", async () => {
  assert.equal(await createPost("create-with-track", str(TRACK_ID)), 200);
});

test("検証4: musicTrackId が 1 字の投稿を作れる", async () => {
  assert.equal(await createPost("create-min", str(TRACK_ID_MIN)), 200);
});

test("検証4: musicTrackId が 64 字の投稿を作れる", async () => {
  assert.equal(await createPost("create-max", str(TRACK_ID_MAX)), 200);
});

test("検証5: musicTrackId の無い投稿を作れる（今までどおり）", async () => {
  assert.equal(await createPost("create-without-track", OMIT), 200);
});

// MARK: - 検証6: 投稿の作成で通らない形（対照は検証4。musicTrackId の値の 1 か所だけが違う）

test("検証6: musicTrackId が数値の投稿は作れない", async () => {
  assert.equal(await createPost("create-number", int(1)), 403);
});

test("検証6: musicTrackId が 65 字の投稿は作れない", async () => {
  assert.equal(await createPost("create-too-long", str("a".repeat(65))), 403);
});

test("検証6: musicTrackId に大文字と _ がある投稿は作れない", async () => {
  assert.equal(await createPost("create-upper", str("Sora_001")), 403);
});

test("検証6: musicTrackId が空文字の投稿は作れない", async () => {
  assert.equal(await createPost("create-empty", str("")), 403);
});

test("検証6: musicTrackId が真偽値の投稿は作れない", async () => {
  assert.equal(await createPost("create-bool", bool(true)), 403);
});

// MARK: - 検証7: 持ち主の更新（足す・変える・消す）

test("検証7: 持ち主は、曲なしの投稿に musicTrackId を足せる", async () => {
  assert.equal(await updateDoc(POSTER, POSTS, POST_OWNER_ADD, { musicTrackId: str(TRACK_ID) }), 200);
});

test("検証7: 持ち主は musicTrackId を別の曲に変えられる", async () => {
  assert.equal(await updateDoc(POSTER, POSTS, POST_OWNER_CHANGE, { musicTrackId: str(TRACK_ID_OTHER) }), 200);
});

test("検証7: 持ち主は musicTrackId を消せる", async () => {
  assert.equal(await updateDoc(POSTER, POSTS, POST_OWNER_REMOVE, {}, ["musicTrackId"]), 200);
});

// MARK: - 検証8: 持ち主でも形の違う ID には変えられない（対照は検証7 の「変えられる」）

test("検証8: 持ち主でも、musicTrackId を大文字と _ のある値には変えられない", async () => {
  assert.equal(await updateDoc(POSTER, POSTS, POST_OWNER_BAD, { musicTrackId: str("Sora_001") }), 403);
});

// MARK: - 検証9: 他人の更新（対照は検証7 の持ち主の同じ更新と、検証10 の他人のいいね +1）

test("検証9: 他人は、曲なしの投稿に musicTrackId を足せない", async () => {
  assert.equal(await updateDoc(OTHER, POSTS, POST_OTHER_ADD, { musicTrackId: str(TRACK_ID) }), 403);
});

test("検証9: 他人は musicTrackId を別の曲に変えられない", async () => {
  assert.equal(await updateDoc(OTHER, POSTS, POST_OTHER_CHANGE, { musicTrackId: str(TRACK_ID_OTHER) }), 403);
});

test("検証9: 他人は musicTrackId を消せない", async () => {
  assert.equal(await updateDoc(OTHER, POSTS, POST_OTHER_REMOVE, {}, ["musicTrackId"]), 403);
});

// MARK: - 検証10: 他人のいいね +1 は曲つきの投稿でも通る

test("検証10: 他人のいいね +1 は、曲つきの投稿でも通る", async () => {
  assert.equal(await updateDoc(OTHER, POSTS, POST_OTHER_LIKE, { likesCount: int(4) }), 200);
});

// MARK: - 検証11: 音声は誰でも読める

test("検証11: 未ログインで music/ のファイルを読める", async () => {
  assert.equal(await getFile(FILE_READ, GUEST), 200);
});

// MARK: - 検証12: 音声はクライアントから置けない・消せない（対照: test.before の管理者の下ごしらえは通っている）

test("検証12: ログインしていても music/ にファイルを置けない", async () => {
  assert.equal(await uploadFile(FILE_UPLOAD, LISTENER), 403);
});

test("検証12: ログインしていても music/ のファイルを消せない", async () => {
  assert.equal(await deleteFile(FILE_DELETE, LISTENER), 403);
});

// MARK: - 陽性対照の記録
//
// 実施日: 2026-12-06（firebase-tools 15.35.0・Node 22・Firestore と Storage のエミュレーター）
//   壊していない rules: 25 件すべて通る
//   ① 赤 6 件（検証6 の 5 件・検証8 の 1 件）        残り 19 件は通る
//   ② 赤 1 件（検証6 の 65 字）                       残り 24 件は通る
//   ③ 赤 2 件（検証6 の大文字と _・検証8 の 1 件）    残り 23 件は通る
//   ④ 赤 1 件（検証6 の空文字）                       残り 24 件は通る
//   ⑤ 赤 6 件（① と同じ 6 件）                        残り 19 件は通る
//   ⑥ 赤 3 件（検証3 の 3 件）                        残り 22 件は通る
//   ⑦ 赤 2 件（検証1・検証2）                         残り 23 件は通る
//   ⑧ 赤 4 件（検証9 の 3 件・検証8 の 1 件）         残り 21 件は通る
//   ⑨ 赤 2 件（検証12 の 2 件）                       残り 23 件は通る
//   ⑩ 赤 1 件（検証11）                               残り 24 件は通る
//   ※ ③ と ⑧ は、はじめの見立て（③ は 1 件・⑧ は 3 件）より検証8 の 1 件ぶん多く赤になった。
//     どちらも壊し方から説明がつく（③ は検証8 が同じ値 "Sora_001" を使う。⑧ は上の「赤になるはず」に書いた道）ので、
//     見立てのほうを直した
