//
// postModerationCore.js の単体テスト（node:test・U3 と、作業 2.3 の U5・U6・U7 の一部は functions の
// firebase-admin/firestore の型を借りる・通信はしない・ネットに出ない）⭐️
//
// 実行（リポジトリの直下で）: node --test scripts/postModerationCore.test.js
//   functions/package.json の test への登録は、作業 2.5 でまとめて行う（それまでは直に流す）。
//
// 見ること（.kiro/specs/post-moderation/design.md の Testing Strategy）:
//   - U1: 写真の集め方。置き場所だけ・URL だけ・両方・空文字・サムネイル・元の写真・古い形（3 段）。
//         段の数・種類・持ち主・公開範囲・バケット・ホストなどが違うものは、位置の名前だけが skipped に入る。
//   - U2: 元の場所と運営だけの場所の名前が、往復で同じになる（今の形と古い形）。
//   - U3（作業 2.2）: 指紋。キーの順が違っても同じ／Timestamp が 1 ナノ秒違えば違う／配列の順が違えば違う／
//         いいね・コメントの数と公開範囲は入らない。本物の Timestamp・GeoPoint・参照で書く。違う項目の名前の返し方も見る。
//   - U4（作業 2.2）: 状態の表の全部の行（移す・戻すの両方）と、鍵の付け替え。
//   - U5（作業 2.3）: 今の結果。後から書いた方が勝つ・同じ時刻で食い違う・壊れた値・まだ無い。本物の Timestamp で書く。
//   - U6（作業 2.3）: 期限。結果の無いものの中で最も早い・過ぎた・createdAt が壊れている・全部に結果がある。
//   - U7（作業 2.3）: 合言葉。同じ対象なら同じ／世代が 1 つ違えば違う／いいねの数だけなら同じ／delete 用と accept 用は違う。
//         合言葉と指紋の値は直に書かず、形と、等しい・違うで見る（作り方は試験の中で別に作り直して比べる）。
// 断る試験は、同じ形で 1 か所だけ正しくした対照と組にする（断る側だけだと「いつも断る」でも緑になるため）。
//
// ⚠️ U3・U5・U6・U7 の本物の型は、試験の中で遅延で読む（loadFirestoreTypes）。ファイルの先頭で読むと、読めないときに
//    ファイルごと落ちて U1・U2・U4 まで流れなくなるため。読めないときは skip にせず、その試験を赤にする
//    （CI で黙って飛ばされないため）。借りるのは型だけで、Firestore へは 1 度も要求を送らない。
//    サンドボックスの中では functions の build/ が読めないので、型を借りる試験はサンドボックスの外で流す。
//
// ⚠️ 使う値は、見ただけで作り物と分かるものだけ（公開リポジトリ。秘密の検査が、ランダムに見える文字を止める）。
//    uid は a と b を 28 文字並べたもの、投稿 ID と token は aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa、
//    バケットは作り物の demo-soramoyou-security.appspot.com。
//

"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");

const path = require("node:path");
const { createRequire } = require("node:module");
// U7 で、合言葉の作り方を部品と別に作り直すためだけに読む（作業 2.3）。
const { createHash } = require("node:crypto");

const {
  collectPhotos,
  heldPathOf,
  originalPathOf,
  fingerprintFields,
  OTHER_FIELDS_KEY,
  recordFingerprints,
  diffFields,
  decidePhotoStep,
  heldCustom,
  restoredCustom,
  latestResult,
  deadlineOf,
  receivedTimeOf,
  writtenAfterCreation,
  confirmWord,
} = require("./postModerationCore");

// MARK: - 作り物の値

/** 投稿者の uid（28 文字）。 */
const OWNER = "aaaaaaaaaaaaaaaaaaaaaaaaaaaa";
/** ほかの人の uid（28 文字）。 */
const OTHER = "bbbbbbbbbbbbbbbbbbbbbbbbbbbb";
const POST_ID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const TOKEN = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const BUCKET = "demo-soramoyou-security.appspot.com";
const HOST = "firebasestorage.googleapis.com";
const OPTIONS = Object.freeze({ ownerId: OWNER, postId: POST_ID, bucketName: BUCKET });
const HELD_OPTIONS = Object.freeze({ ownerId: OWNER, postId: POST_ID });

/** 部品の TypeError の文の頭（固定の文言であることを、素の TypeError と見分けるために見る）。 */
const MESSAGE_PREFIX = "postModerationCore: ";

// MARK: - 小さな道具

/** 今の形（4 段）の置き場所。 */
function current(kind, visibility, fileName, uid = OWNER) {
  return `${kind}/${uid}/${visibility}/${fileName}`;
}

/** 古い形（3 段）の置き場所。 */
function legacy(kind, fileName, uid = OWNER) {
  return `${kind}/${uid}/${fileName}`;
}

/**
 * Firebase Storage の写真の URL を作る。
 * @param {string} path 置き場所（name を渡したときは使わない）
 * @param {{ scheme?: string, authority?: string, bucket?: string, name?: string }} [parts]
 */
function urlFor(path, { scheme = "https", authority = HOST, bucket = BUCKET, name = encodeURIComponent(path) } = {}) {
  return `${scheme}://${authority}/v0/b/${bucket}/o/${name}?alt=media&token=${TOKEN}`;
}

/**
 * 期待する PhotoRef。運営だけの場所は、部品と別の書き方（段を並べ直す）で作る。
 * @param {string} path 元の場所
 */
function photo(path) {
  const s = path.split("/");
  const heldPath =
    s.length === 4
      ? ["moderation", s[1], POST_ID, s[0], s[2], s[3]].join("/")
      : ["moderation", s[1], POST_ID, s[0], s[2]].join("/");
  return { kind: s[0], path, heldPath };
}

/** 決まった引数で集める。 */
function collect(postData) {
  return collectPhotos(postData, OPTIONS);
}

/** 断る側: photos は空で、skipped は位置の名前だけ。 */
function assertRefused(postData, expectedSkipped, note) {
  assert.deepEqual(collect(postData), { photos: [], skipped: expectedSkipped }, note);
}

/** 対照: photos に入り、skipped は空。 */
function assertAccepted(postData, expectedPhotos, note) {
  assert.deepEqual(collect(postData), { photos: expectedPhotos, skipped: [] }, note);
}

/** 部品が投げた、固定の文言の TypeError か。 */
function isFixedTypeError(err) {
  return err instanceof TypeError && err.message.startsWith(MESSAGE_PREFIX);
}

// MARK: - U1: 集める側

test("U1 置き場所だけ: 今の形の写真が、公開範囲 3 種類とも入る", () => {
  const result = collect({
    images: [
      { storagePath: current("posts", "public", "sky-1.jpg") },
      { storagePath: current("posts", "followers", "sky-2.jpg") },
      { storagePath: current("posts", "private", "sky-3.jpg") },
    ],
  });
  assert.deepEqual(result, {
    photos: [
      {
        kind: "posts",
        path: `posts/${OWNER}/public/sky-1.jpg`,
        heldPath: `moderation/${OWNER}/${POST_ID}/posts/public/sky-1.jpg`,
      },
      {
        kind: "posts",
        path: `posts/${OWNER}/followers/sky-2.jpg`,
        heldPath: `moderation/${OWNER}/${POST_ID}/posts/followers/sky-2.jpg`,
      },
      {
        kind: "posts",
        path: `posts/${OWNER}/private/sky-3.jpg`,
        heldPath: `moderation/${OWNER}/${POST_ID}/posts/private/sky-3.jpg`,
      },
    ],
    skipped: [],
  });
});

test("U1 URL だけ: 名前を解いた置き場所が入り、token などのクエリは無視する", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const p2 = current("posts", "followers", "sky-2.jpg");
  assertAccepted({ images: [{ url: urlFor(p1) }, { url: urlFor(p2) }] }, [photo(p1), photo(p2)]);
});

test("U1 置き場所と URL が同じ場所なら、1 つにまとめる", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  assertAccepted({ images: [{ storagePath: p1, url: urlFor(p1) }] }, [photo(p1)]);
});

test("U1 置き場所と URL が違う場所なら、2 つとも、置き場所 → URL の順で入る", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const p2 = current("posts", "public", "sky-2.jpg");
  assertAccepted({ images: [{ storagePath: p1, url: urlFor(p2) }] }, [photo(p1), photo(p2)]);
});

test("U1 空文字・null・欄なしは「無い」として扱い、skipped に入れない", () => {
  const p = (n) => current("posts", "public", `sky-${n}.jpg`);
  const o = (n) => current("originals", "public", `full-${n}.jpg`);
  assertAccepted(
    {
      images: [
        { storagePath: "", url: urlFor(p(1)) },
        { storagePath: null, url: urlFor(p(2)) },
        { storagePath: p(3), url: "" },
        { storagePath: p(4), url: null, thumbnailStoragePath: "", thumbnail: null },
        { storagePath: p(5), thumbnailStoragePath: null, thumbnail: "" },
      ],
      originalImages: [
        { storagePath: "", url: urlFor(o(1)) },
        { storagePath: o(2), url: null },
      ],
    },
    [photo(p(1)), photo(p(2)), photo(p(3)), photo(p(4)), photo(p(5)), photo(o(1)), photo(o(2))]
  );
});

test("U1 サムネイル: thumbnailStoragePath と thumbnail の両方から集め、2 欄とも無いのはふつう", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const p2 = current("posts", "followers", "sky-2.jpg");
  const p3 = current("posts", "private", "sky-3.jpg");
  const t1 = current("thumbnails", "public", "small-1.jpg");
  const t2 = current("thumbnails", "followers", "small-2.jpg");
  assertAccepted(
    {
      images: [
        { storagePath: p1, thumbnailStoragePath: t1 },
        { storagePath: p2, thumbnail: urlFor(t2) },
        { storagePath: p3 },
      ],
    },
    [photo(p1), photo(t1), photo(p2), photo(t2), photo(p3)]
  );
  // 種類は置き場所の 1 段目
  assert.deepEqual(
    collect({ images: [{ storagePath: p1, thumbnailStoragePath: t1 }] }).photos.map((ref) => ref.kind),
    ["posts", "thumbnails"]
  );
});

test("U1 元の写真: originalImages の storagePath と url から集め、サムネイルの欄は見ない", () => {
  const o1 = current("originals", "public", "full-1.jpg");
  const o2 = current("originals", "followers", "full-2.jpg");
  const o3 = current("originals", "private", "full-3.jpg");
  assertAccepted(
    {
      originalImages: [
        { storagePath: o1 },
        { url: urlFor(o2) },
        // サムネイルの欄は、正しい値でも形の違う値でも見ない（集めない・skipped にも入れない）
        { storagePath: o3, thumbnailStoragePath: current("thumbnails", "public", "small-9.jpg"), thumbnail: 12345 },
      ],
    },
    [photo(o1), photo(o2), photo(o3)]
  );
  assert.deepEqual(
    collect({ originalImages: [{ storagePath: o1 }] }).photos.map((ref) => ref.kind),
    ["originals"]
  );
});

test("U1 古い形（3 段）: posts と thumbnails を、置き場所と URL の両方から受け付ける", () => {
  const p1 = legacy("posts", "sky-1.jpg");
  const t1 = legacy("thumbnails", "small-1.jpg");
  const p2 = legacy("posts", "sky-2.jpg");
  const t2 = legacy("thumbnails", "small-2.jpg");
  const result = collect({
    images: [
      { storagePath: p1, thumbnailStoragePath: t1 },
      { url: urlFor(p2), thumbnail: urlFor(t2) },
    ],
  });
  assert.deepEqual(result, {
    photos: [
      { kind: "posts", path: p1, heldPath: `moderation/${OWNER}/${POST_ID}/posts/sky-1.jpg` },
      { kind: "thumbnails", path: t1, heldPath: `moderation/${OWNER}/${POST_ID}/thumbnails/small-1.jpg` },
      { kind: "posts", path: p2, heldPath: `moderation/${OWNER}/${POST_ID}/posts/sky-2.jpg` },
      { kind: "thumbnails", path: t2, heldPath: `moderation/${OWNER}/${POST_ID}/thumbnails/small-2.jpg` },
    ],
    skipped: [],
  });
});

test("U1 並び: 要素ごとに本体 → サムネイル、最後に originalImages。重なりは最初の位置に残る", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const p2 = current("posts", "public", "sky-2.jpg");
  const p3 = current("posts", "public", "sky-3.jpg");
  const t1 = current("thumbnails", "public", "small-1.jpg");
  const t2 = current("thumbnails", "public", "small-2.jpg");
  const o1 = current("originals", "public", "full-1.jpg");
  assertAccepted(
    {
      images: [
        { storagePath: p1, url: urlFor(p2), thumbnailStoragePath: t1, thumbnail: urlFor(t2) },
        { storagePath: p2, url: urlFor(p1) },
        { storagePath: p3, thumbnail: urlFor(t1) },
      ],
      originalImages: [{ storagePath: o1, url: urlFor(o1) }],
    },
    [photo(p1), photo(p2), photo(t1), photo(t2), photo(p3), photo(o1)]
  );
});

test("U1 images と originalImages が無い・null・空の配列なのは、ふつう（空の答え）", () => {
  for (const postData of [
    {},
    { caption: "空" },
    { images: null, originalImages: null },
    { images: undefined, originalImages: undefined },
    { images: [], originalImages: [] },
  ]) {
    assert.deepEqual(collect(postData), { photos: [], skipped: [] });
  }
});

// MARK: - U1: 断る側と対照

test("U1 段の数が違う置き場所は skipped（対照: 4 段・3 段なら入る）", () => {
  const badPaths = [
    `posts/${OWNER}/public/x/sky-1.jpg`,
    `posts/${OWNER}/public/x/y/sky-1.jpg`,
    `posts/${OWNER}`,
    "sky-1.jpg",
  ];
  badPaths.forEach((bad, i) => {
    assertRefused({ images: [{ storagePath: bad }] }, ["images[0].storagePath"], `置き場所 ${i}`);
    assertRefused({ images: [{ url: urlFor(bad) }] }, ["images[0].url"], `URL ${i}`);
  });
  const good4 = current("posts", "public", "sky-1.jpg");
  const good3 = legacy("posts", "sky-1.jpg");
  assertAccepted({ images: [{ storagePath: good4 }] }, [photo(good4)]);
  assertAccepted({ images: [{ url: urlFor(good3) }] }, [photo(good3)]);
});

test("U1 ファイル名の段が空の置き場所は skipped（対照: ファイル名があれば入る）", () => {
  const badPaths = [`posts/${OWNER}/public/`, `posts/${OWNER}/`];
  badPaths.forEach((bad, i) => {
    assertRefused({ images: [{ storagePath: bad }] }, ["images[0].storagePath"], `置き場所 ${i}`);
    assertRefused({ images: [{ url: urlFor(bad) }] }, ["images[0].url"], `URL ${i}`);
  });
  assertAccepted(
    { images: [{ storagePath: `posts/${OWNER}/public/sky-1.jpg` }] },
    [photo(`posts/${OWNER}/public/sky-1.jpg`)]
  );
  assertAccepted({ images: [{ storagePath: `posts/${OWNER}/sky-1.jpg` }] }, [photo(`posts/${OWNER}/sky-1.jpg`)]);
});

test("U1 種類が違う置き場所は skipped（originals の 3 段を含む。対照: 正しい種類なら入る）", () => {
  const badPaths = [
    current("Posts", "public", "sky-1.jpg"),
    current("POSTS", "public", "sky-1.jpg"),
    current("photos", "public", "sky-1.jpg"),
    current("moderation", "public", "sky-1.jpg"),
    legacy("originals", "full-1.jpg"),
    legacy("Thumbnails", "small-1.jpg"),
  ];
  badPaths.forEach((bad, i) => {
    assertRefused({ images: [{ storagePath: bad }] }, ["images[0].storagePath"], `置き場所 ${i}`);
    assertRefused({ originalImages: [{ url: urlFor(bad) }] }, ["originalImages[0].url"], `URL ${i}`);
  });
  for (const good of [
    current("posts", "public", "sky-1.jpg"),
    current("originals", "public", "full-1.jpg"),
    legacy("thumbnails", "small-1.jpg"),
  ]) {
    assertAccepted({ images: [{ storagePath: good }] }, [photo(good)]);
    assertAccepted({ originalImages: [{ url: urlFor(good) }] }, [photo(good)]);
  }
});

test("U1 持ち主が違う置き場所と URL は skipped（対照: 持ち主の uid なら入る）", () => {
  const otherUids = [OTHER, OWNER.slice(0, 27), `${OWNER}a`];
  otherUids.forEach((uid, i) => {
    const badNow = current("posts", "public", "sky-1.jpg", uid);
    const badOld = legacy("posts", "sky-1.jpg", uid);
    assertRefused({ images: [{ storagePath: badNow }] }, ["images[0].storagePath"], `今の形 ${i}`);
    assertRefused({ images: [{ storagePath: badOld }] }, ["images[0].storagePath"], `古い形 ${i}`);
    assertRefused({ images: [{ url: urlFor(badNow) }] }, ["images[0].url"], `今の形の URL ${i}`);
    assertRefused({ images: [{ url: urlFor(badOld) }] }, ["images[0].url"], `古い形の URL ${i}`);
  });
  const goodNow = current("posts", "public", "sky-1.jpg", OWNER);
  const goodOld = legacy("posts", "sky-1.jpg", OWNER);
  assertAccepted({ images: [{ storagePath: goodNow }] }, [photo(goodNow)]);
  assertAccepted({ images: [{ storagePath: goodOld }] }, [photo(goodOld)]);
  assertAccepted({ images: [{ url: urlFor(goodNow) }] }, [photo(goodNow)]);
  assertAccepted({ images: [{ url: urlFor(goodOld) }] }, [photo(goodOld)]);
});

test("U1 公開範囲が違う置き場所は skipped（大文字の Public など。対照: 3 種類なら入る）", () => {
  const badVisibilities = ["Public", "PUBLIC", "Followers", "friends", "public ", "everyone"];
  badVisibilities.forEach((visibility, i) => {
    const bad = current("posts", "public", "sky-1.jpg").replace("/public/", `/${visibility}/`);
    assertRefused({ images: [{ storagePath: bad }] }, ["images[0].storagePath"], `置き場所 ${i}`);
    assertRefused({ images: [{ url: urlFor(bad) }] }, ["images[0].url"], `URL ${i}`);
  });
  for (const visibility of ["public", "followers", "private"]) {
    const good = current("posts", visibility, "sky-1.jpg");
    assertAccepted({ images: [{ storagePath: good }] }, [photo(good)]);
    assertAccepted({ images: [{ url: urlFor(good) }] }, [photo(good)]);
  }
});

test("U1 バケットが違う URL は skipped（対照: 渡したバケットなら入る）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const badBuckets = ["demo-soramoyou-other.appspot.com", BUCKET.toUpperCase(), `${BUCKET}x`, `x${BUCKET}`];
  badBuckets.forEach((bucket, i) => {
    assertRefused({ images: [{ url: urlFor(p1, { bucket }) }] }, ["images[0].url"], `バケット ${i}`);
  });
  assertAccepted({ images: [{ url: urlFor(p1, { bucket: BUCKET }) }] }, [photo(p1)]);
});

test("U1 ホストが違う URL は skipped（対照: firebasestorage.googleapis.com なら入る）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const badHosts = ["storage.googleapis.com", `${HOST}.example.com`, `${HOST}.`, "example.com", `x${HOST}`];
  badHosts.forEach((authority, i) => {
    assertRefused({ images: [{ url: urlFor(p1, { authority }) }] }, ["images[0].url"], `ホスト ${i}`);
  });
  assertAccepted({ images: [{ url: urlFor(p1, { authority: HOST }) }] }, [photo(p1)]);
});

test("U1 http の URL は skipped（対照: https なら入る）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const t1 = current("thumbnails", "public", "small-1.jpg");
  assertRefused({ images: [{ url: urlFor(p1, { scheme: "http" }) }] }, ["images[0].url"]);
  assert.deepEqual(collect({ images: [{ storagePath: p1, thumbnail: urlFor(t1, { scheme: "http" }) }] }), {
    photos: [photo(p1)],
    skipped: ["images[0].thumbnail"],
  });
  assertAccepted({ images: [{ url: urlFor(p1, { scheme: "https" }) }] }, [photo(p1)]);
  assertAccepted({ images: [{ storagePath: p1, thumbnail: urlFor(t1, { scheme: "https" }) }] }, [photo(p1), photo(t1)]);
});

test("U1 ポートが違う URL は skipped（対照: ポート無しと :443 なら入る）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  for (const authority of [`${HOST}:8443`, `${HOST}:80`, `${HOST}:9199`]) {
    assertRefused({ images: [{ url: urlFor(p1, { authority }) }] }, ["images[0].url"], authority);
  }
  assertAccepted({ images: [{ url: urlFor(p1, { authority: HOST }) }] }, [photo(p1)]);
  assertAccepted({ images: [{ url: urlFor(p1, { authority: `${HOST}:443` }) }] }, [photo(p1)]);
});

test("U1 利用者名か、パスワードの欄が付いた URL は skipped（対照: 付いていなければ入る）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  // 「名前:値@」を 1 つの文字列で書かない（秘密の検査に掛からないよう、段を分けて組み立てる）
  const withUserOnly = ["aaaa", HOST].join("@");
  const withSecondOnly = [["", "aaaa"].join(":"), HOST].join("@");
  const withBoth = [["aaaa", "aaaa"].join(":"), HOST].join("@");
  [withUserOnly, withSecondOnly, withBoth].forEach((authority, i) => {
    assertRefused({ images: [{ url: urlFor(p1, { authority }) }] }, ["images[0].url"], `欄 ${i}`);
  });
  assertAccepted({ images: [{ url: urlFor(p1, { authority: HOST }) }] }, [photo(p1)]);
});

test("U1 パスが /v0/b/<バケット>/o/<名前> の形でない URL は skipped（対照: その形なら入る）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const name = encodeURIComponent(p1);
  const base = `https://${HOST}`;
  const badUrls = [
    `${base}/v1/b/${BUCKET}/o/${name}`,
    `${base}/v0/x/${BUCKET}/o/${name}`,
    `${base}/v0/b/${BUCKET}/x/${name}`,
    `${base}/v0/b/${BUCKET}/o/`,
    `${base}/v0/b/${BUCKET}/o/${p1}`,
    `${base}/x/v0/b/${BUCKET}/o/${name}`,
    `${base}/v0/b/${BUCKET}/o/${name}/`,
  ];
  badUrls.forEach((url, i) => {
    assertRefused({ images: [{ url }] }, ["images[0].url"], `パス ${i}`);
  });
  assertAccepted({ images: [{ url: `${base}/v0/b/${BUCKET}/o/${name}` }] }, [photo(p1)]);
  assertAccepted({ images: [{ url: `${base}/v0/b/${BUCKET}/o/${name}?alt=media&token=${TOKEN}` }] }, [photo(p1)]);
});

test("U1 名前の % が崩れた URL は、投げずに skipped（対照: 正しく % にした名前なら入る）", () => {
  const goodName = `posts%2F${OWNER}%2Fpublic%2Fsky-1.jpg`;
  const badNames = [`posts%2F${OWNER}%2Fpublic%2Fsky-1%ZZ.jpg`, `posts%2F${OWNER}%2Fpublic%2Fsky-1%E0%A4%A.jpg`];
  badNames.forEach((name, i) => {
    assert.doesNotThrow(() => collect({ images: [{ url: urlFor("", { name }) }] }));
    assertRefused({ images: [{ url: urlFor("", { name }) }] }, ["images[0].url"], `名前 ${i}`);
  });
  assertAccepted({ images: [{ url: urlFor("", { name: goodName }) }] }, [photo(current("posts", "public", "sky-1.jpg"))]);
});

test("U1 URL として読めない文字列は、投げずに skipped（対照: 読める URL なら入る）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const badUrls = ["aaaa", "https://", "https://[aaaa", p1];
  badUrls.forEach((url, i) => {
    assert.doesNotThrow(() => collect({ images: [{ url }] }));
    assertRefused({ images: [{ url }] }, ["images[0].url"], `文字列 ${i}`);
  });
  assertAccepted({ images: [{ url: urlFor(p1) }] }, [photo(p1)]);
});

test("U1 文字列でない値は、その欄の位置だけが skipped（対照: 文字列なら入る）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const t1 = current("thumbnails", "public", "small-1.jpg");
  const o1 = current("originals", "public", "full-1.jpg");
  assertRefused({ images: [{ storagePath: 123 }] }, ["images[0].storagePath"]);
  assertRefused({ images: [{ storagePath: 0 }] }, ["images[0].storagePath"]);
  assertRefused({ images: [{ url: {} }] }, ["images[0].url"]);
  assertRefused({ images: [{ url: false }] }, ["images[0].url"]);
  assertRefused({ originalImages: [{ storagePath: 0 }] }, ["originalImages[0].storagePath"]);
  assertRefused({ originalImages: [{ url: [urlFor(o1)] }] }, ["originalImages[0].url"]);
  assert.deepEqual(collect({ images: [{ storagePath: p1, thumbnailStoragePath: true }] }), {
    photos: [photo(p1)],
    skipped: ["images[0].thumbnailStoragePath"],
  });
  assert.deepEqual(collect({ images: [{ storagePath: p1, thumbnail: [urlFor(t1)] }] }), {
    photos: [photo(p1)],
    skipped: ["images[0].thumbnail"],
  });
  // 対照: 同じ欄に文字列
  assertAccepted({ images: [{ storagePath: p1 }] }, [photo(p1)]);
  assertAccepted({ images: [{ url: urlFor(p1) }] }, [photo(p1)]);
  assertAccepted({ originalImages: [{ storagePath: o1 }] }, [photo(o1)]);
  assertAccepted({ images: [{ storagePath: p1, thumbnailStoragePath: t1 }] }, [photo(p1), photo(t1)]);
  assertAccepted({ images: [{ storagePath: p1, thumbnail: urlFor(t1) }] }, [photo(p1), photo(t1)]);
});

test("U1 本体の置き場所も URL も無い要素は、要素ごと skipped（サムネイルは集める。対照: どちらかがあれば要素は入らない）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const p2 = current("posts", "public", "sky-2.jpg");
  const t1 = current("thumbnails", "public", "small-1.jpg");
  const t2 = current("thumbnails", "public", "small-2.jpg");
  const o1 = current("originals", "public", "full-1.jpg");
  assert.deepEqual(
    collect({
      images: [
        { thumbnailStoragePath: t1 },
        { storagePath: "", url: null, thumbnail: urlFor(t2) },
        { storagePath: p1 },
        { url: urlFor(p2) },
      ],
      originalImages: [{}, { storagePath: o1 }],
    }),
    {
      photos: [photo(t1), photo(t2), photo(p1), photo(p2), photo(o1)],
      skipped: ["images[0]", "images[1]", "originalImages[0]"],
    }
  );
  // 対照: 本体があれば、同じサムネイルでも要素は skipped に入らない
  assertAccepted({ images: [{ storagePath: p1, thumbnailStoragePath: t1 }] }, [photo(p1), photo(t1)]);
});

test("U1 要素がオブジェクトでなければ、その要素の位置が skipped（対照: オブジェクトなら入る）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const sparse = [];
  sparse[1] = { storagePath: p1 };
  assert.deepEqual(collect({ images: [null, p1, 3, [{ storagePath: p1 }], true, { storagePath: p1 }] }), {
    photos: [photo(p1)],
    skipped: ["images[0]", "images[1]", "images[2]", "images[3]", "images[4]"],
  });
  assert.deepEqual(collect({ originalImages: sparse }), { photos: [photo(p1)], skipped: ["originalImages[0]"] });
  assertAccepted({ images: [{ storagePath: p1 }] }, [photo(p1)]);
});

test("U1 images・originalImages が配列でなければ、その名前が skipped（対照: 配列なら入る）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const o1 = current("originals", "public", "full-1.jpg");
  assertRefused({ images: { 0: { storagePath: p1 } } }, ["images"]);
  assertRefused({ images: p1 }, ["images"]);
  assertRefused({ images: 0 }, ["images"]);
  assertRefused({ originalImages: { storagePath: o1 } }, ["originalImages"]);
  assertRefused({ images: "x", originalImages: false }, ["images", "originalImages"]);
  assertAccepted({ images: [{ storagePath: p1 }], originalImages: [{ storagePath: o1 }] }, [photo(p1), photo(o1)]);
});

test("U1 skipped には位置の名前だけが入り、置き場所・URL・ファイル名・uid の一部は入らない", () => {
  const leak = "leakcheck";
  const posts = (n, uid = OWNER) => current("posts", "public", `${leak}-${n}.jpg`, uid);
  const postData = {
    images: [
      { storagePath: posts(1, OTHER) },
      { url: urlFor(posts(2), { bucket: "demo-soramoyou-other.appspot.com" }) },
      { url: urlFor(posts(3), { authority: `${HOST}:8443` }) },
      { url: urlFor(posts(4), { scheme: "http" }) },
      { url: urlFor(posts(5), { authority: ["aaaa", HOST].join("@") }) },
      { url: urlFor("", { name: `posts%2F${OWNER}%2Fpublic%2F${leak}-6%ZZ.jpg` }) },
      { storagePath: 424242 },
      { url: `${leak}-raw` },
      {
        storagePath: posts(8),
        thumbnailStoragePath: legacy("originals", `${leak}-8.jpg`),
        thumbnail: urlFor(legacy("thumbnails", `${leak}-8.jpg`, OTHER)),
      },
      posts(9),
      { thumbnailStoragePath: current("thumbnails", "Public", `${leak}-10.jpg`) },
    ],
    originalImages: [
      { url: urlFor(current("originals", "public", `${leak}-11.jpg`, OTHER)) },
      { storagePath: current("originals", "friends", `${leak}-12.jpg`) },
    ],
  };
  const { photos, skipped } = collect(postData);
  const notArrays = collect({ images: `${leak}-list`, originalImages: 777 }).skipped;

  // 空の skipped で緑にならないよう、全部の位置が出ていることを先に見る
  assert.deepEqual(skipped, [
    "images[0].storagePath",
    "images[1].url",
    "images[2].url",
    "images[3].url",
    "images[4].url",
    "images[5].url",
    "images[6].storagePath",
    "images[7].url",
    "images[8].thumbnailStoragePath",
    "images[8].thumbnail",
    "images[9]",
    "images[10]",
    "images[10].thumbnailStoragePath",
    "originalImages[0].url",
    "originalImages[1].storagePath",
  ]);
  assert.deepEqual(notArrays, ["images", "originalImages"]);
  assert.deepEqual(photos, [photo(posts(8))]);

  // 位置の名前の形: 配列の名前・添字・欄の名前だけ（欄の名前は部品が持つ固定の 4 つ）
  const allowed = new Set(["images", "originalImages"]);
  for (let i = 0; i < postData.images.length; i += 1) {
    allowed.add(`images[${i}]`);
    for (const field of ["storagePath", "url", "thumbnailStoragePath", "thumbnail"]) allowed.add(`images[${i}].${field}`);
  }
  for (let i = 0; i < postData.originalImages.length; i += 1) {
    allowed.add(`originalImages[${i}]`);
    for (const field of ["storagePath", "url"]) allowed.add(`originalImages[${i}].${field}`);
  }
  const forbidden = [
    OWNER,
    OTHER,
    OWNER.slice(0, 4),
    OTHER.slice(0, 4),
    POST_ID,
    TOKEN,
    BUCKET,
    "demo-",
    "firebasestorage",
    "googleapis",
    "http",
    leak,
    ".jpg",
    "/",
    "%",
    ":",
    "@",
    "?",
    "=",
    "424242",
    "777",
    "posts",
    "public",
    "Public",
    "friends",
  ];
  for (const entry of [...skipped, ...notArrays]) {
    assert.ok(allowed.has(entry), `位置の名前の形でない: ${entry}`);
    for (const fragment of forbidden) {
      assert.ok(!entry.includes(fragment), `skipped に値の一部が入っている（${entry}）`);
    }
  }
});

// MARK: - collectPhotos の引数

test("引数: postData がオブジェクトでなければ、固定の文言の TypeError（対照: オブジェクトなら投げない）", () => {
  for (const bad of [null, undefined, "x", 1, true, [], [{ storagePath: "x" }]]) {
    assert.throws(() => collectPhotos(bad, OPTIONS), isFixedTypeError);
  }
  assert.doesNotThrow(() => collectPhotos({}, OPTIONS));
});

test("引数: ownerId・postId が空・/ を含む・文字列でなければ、固定の文言の TypeError（対照: 正しければ投げない）", () => {
  for (const key of ["ownerId", "postId"]) {
    for (const bad of ["", "a/b", "/", `${OWNER}/`, 123, undefined, null]) {
      assert.throws(() => collectPhotos({}, { ...OPTIONS, [key]: bad }), isFixedTypeError, `${key}`);
    }
  }
  assert.doesNotThrow(() => collectPhotos({}, OPTIONS));
});

test("引数: bucketName が空・文字列でなければ、固定の文言の TypeError（対照: 正しければ投げない）", () => {
  for (const bad of ["", 123, undefined, null, {}]) {
    assert.throws(() => collectPhotos({}, { ...OPTIONS, bucketName: bad }), isFixedTypeError);
  }
  assert.doesNotThrow(() => collectPhotos({}, OPTIONS));
});

test("引数: 2 つ目の引数が無い・オブジェクトでなければ、固定の文言の TypeError", () => {
  assert.throws(() => collectPhotos({}), isFixedTypeError);
  assert.throws(() => collectPhotos({}, null), isFixedTypeError);
  assert.throws(() => heldPathOf(current("posts", "public", "sky-1.jpg")), isFixedTypeError);
  assert.throws(() => heldPathOf(current("posts", "public", "sky-1.jpg"), null), isFixedTypeError);
});

test("引数: TypeError の文に、渡された値を入れない", () => {
  const cases = [
    () => collectPhotos("leakmark-data", OPTIONS),
    () => collectPhotos({}, { ...OPTIONS, ownerId: "leakmark/owner" }),
    () => collectPhotos({}, { ...OPTIONS, postId: "leakmark/post" }),
    () => collectPhotos({}, { ...OPTIONS, bucketName: 987654 }),
    () => heldPathOf(current("posts", "public", "sky-1.jpg"), { ownerId: OWNER, postId: "leakmark/held" }),
  ];
  cases.forEach((run, i) => {
    assert.throws(run, (err) => {
      assert.ok(isFixedTypeError(err), `固定の文言でない ${i}`);
      assert.ok(!err.message.includes("leakmark"), `値が入っている ${i}`);
      assert.ok(!err.message.includes("987654"), `値が入っている ${i}`);
      return true;
    });
  });
});

// MARK: - heldPathOf

test("heldPathOf: 運営だけの場所の名前を、今の形と古い形で 1 つずつ文字のまま確かめる", () => {
  assert.equal(
    heldPathOf(`posts/${OWNER}/public/sky-1.jpg`, HELD_OPTIONS),
    `moderation/${OWNER}/${POST_ID}/posts/public/sky-1.jpg`
  );
  assert.equal(
    heldPathOf(`thumbnails/${OWNER}/small-1.jpg`, HELD_OPTIONS),
    `moderation/${OWNER}/${POST_ID}/thumbnails/small-1.jpg`
  );
});

test("heldPathOf: 形が合わない元の場所は null（対照: 合えば名前を返す）", () => {
  const badPaths = [
    current("posts", "public", "sky-1.jpg", OTHER),
    legacy("posts", "sky-1.jpg", OTHER),
    legacy("originals", "full-1.jpg"),
    current("posts", "Public", "sky-1.jpg"),
    current("Posts", "public", "sky-1.jpg"),
    `posts/${OWNER}/public/x/sky-1.jpg`,
    `posts/${OWNER}/public/`,
    `moderation/${OWNER}/${POST_ID}/posts/public/sky-1.jpg`,
    "",
    123,
    null,
    undefined,
  ];
  badPaths.forEach((bad, i) => {
    assert.equal(heldPathOf(bad, HELD_OPTIONS), null, `元の場所 ${i}`);
  });
  assert.equal(
    heldPathOf(current("originals", "followers", "full-1.jpg"), HELD_OPTIONS),
    `moderation/${OWNER}/${POST_ID}/originals/followers/full-1.jpg`
  );
});

test("heldPathOf: ownerId・postId が空・/ を含む・文字列でなければ、固定の文言の TypeError（対照: 正しければ投げない）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  for (const key of ["ownerId", "postId"]) {
    for (const bad of ["", "a/b", 1, undefined]) {
      assert.throws(() => heldPathOf(p1, { ...HELD_OPTIONS, [key]: bad }), isFixedTypeError, `${key}`);
    }
  }
  assert.doesNotThrow(() => heldPathOf(p1, HELD_OPTIONS));
});

// MARK: - U2: 往復

test("U2 往復: 今の形 3 種類 × 公開範囲 3 種類で、元の場所に戻る", () => {
  let count = 0;
  for (const kind of ["posts", "thumbnails", "originals"]) {
    for (const visibility of ["public", "followers", "private"]) {
      const original = current(kind, visibility, "sky-1.jpg");
      const held = heldPathOf(original, HELD_OPTIONS);
      assert.equal(typeof held, "string", `${kind}/${visibility}`);
      assert.equal(held.split("/").length, 6);
      assert.equal(originalPathOf(held), original, `${kind}/${visibility}`);
      count += 1;
    }
  }
  assert.equal(count, 9);
});

test("U2 往復: 古い形 2 種類で、元の場所に戻る", () => {
  for (const kind of ["posts", "thumbnails"]) {
    const original = legacy(kind, "sky-1.jpg");
    const held = heldPathOf(original, HELD_OPTIONS);
    assert.equal(typeof held, "string", kind);
    assert.equal(held.split("/").length, 5);
    assert.equal(originalPathOf(held), original, kind);
  }
});

test("U2 originalPathOf: 元の場所の名前を、今の形と古い形で 1 つずつ文字のまま確かめる", () => {
  assert.equal(
    originalPathOf(`moderation/${OWNER}/${POST_ID}/originals/private/full-1.jpg`),
    `originals/${OWNER}/private/full-1.jpg`
  );
  assert.equal(originalPathOf(`moderation/${OWNER}/${POST_ID}/thumbnails/small-1.jpg`), `thumbnails/${OWNER}/small-1.jpg`);
});

test("U2 originalPathOf: 形が違う運営だけの場所は null（対照: 正しい形なら元の場所）", () => {
  const held = `moderation/${OWNER}/${POST_ID}`;
  const badHeldPaths = [
    // 段の数
    `${held}/posts`,
    `${held}/posts/public/x/sky-1.jpg`,
    `${held}/posts/public/x/y/sky-1.jpg`,
    // 頭が moderation でない
    `Moderation/${OWNER}/${POST_ID}/posts/public/sky-1.jpg`,
    `posts/${OWNER}/${POST_ID}/posts/public/sky-1.jpg`,
    `moderations/${OWNER}/${POST_ID}/posts/sky-1.jpg`,
    // 種類
    `${held}/photos/public/sky-1.jpg`,
    `${held}/Posts/public/sky-1.jpg`,
    `${held}/originals/full-1.jpg`,
    `${held}/Thumbnails/small-1.jpg`,
    // 公開範囲
    `${held}/posts/Public/sky-1.jpg`,
    `${held}/posts/friends/sky-1.jpg`,
    // 空の段
    `${held}/posts/public/`,
    `${held}/posts/`,
    `moderation/${OWNER}//posts/public/sky-1.jpg`,
    // 文字列でない
    "",
    null,
    undefined,
    123,
  ];
  badHeldPaths.forEach((bad, i) => {
    assert.equal(originalPathOf(bad), null, `運営だけの場所 ${i}`);
  });
  assert.equal(originalPathOf(`${held}/posts/public/sky-1.jpg`), `posts/${OWNER}/public/sky-1.jpg`);
  assert.equal(originalPathOf(`${held}/originals/followers/full-1.jpg`), `originals/${OWNER}/followers/full-1.jpg`);
  assert.equal(originalPathOf(`${held}/posts/sky-1.jpg`), `posts/${OWNER}/sky-1.jpg`);
});

// MARK: - U4: 続きからの判定（作業 2.2）

/** crc32c と md5Hash の作り物の値（見ただけで作り物と分かる形）。 */
const CRC_A = "AAAAAA==";
const CRC_B = "BBBBBB==";
const MD5_A = "AAAAAAAAAAAAAAAAAAAAAA==";
const MD5_B = "BBBBBBBBBBBBBBBBBBBBBB==";

/** コンソールで写真を開いたときに付く、生の鍵の作り物。 */
const CONSOLE_TOKEN = "console-token";

/** 控えの state として来うる値（戻すの「両方なし」以外では、答えを変えない）。 */
const RECORDED_STATES = ["planned", "moved", "missing", undefined];

/**
 * 元の場所の写真（stat の答えの形）。上書きしたい欄だけを渡す。
 * 欄そのものを消したいときは withoutField を使う（欄なしと undefined を分けるため）。
 */
function originalObject(overrides = {}) {
  return {
    path: current("posts", "public", "sky-1.jpg"),
    generation: "1",
    size: 1234,
    crc32c: CRC_A,
    md5Hash: MD5_A,
    headers: { contentType: "image/jpeg" },
    custom: { firebaseStorageDownloadTokens: TOKEN },
    ...overrides,
  };
}

/** 運営だけの場所の写真（stat の答えの形）。既定は、元と中身が同じで、鍵が別名になっている物。 */
function heldObject(overrides = {}) {
  return {
    path: `moderation/${OWNER}/${POST_ID}/posts/public/sky-1.jpg`,
    generation: "2",
    size: 1234,
    crc32c: CRC_A,
    md5Hash: MD5_A,
    headers: { contentType: "image/jpeg" },
    custom: { heldDownloadTokens: TOKEN },
    ...overrides,
  };
}

/** 欄を 1 つ消した写しを返す。 */
function withoutField(object, field) {
  const copy = { ...object };
  delete copy[field];
  return copy;
}

/** 判定を 1 つ取る。 */
function decide(direction, original, held, recordedState = "moved") {
  return decidePhotoStep({ direction, original, held, recordedState });
}

/**
 * 元と先を「同じ」と読むか。移す（先に鍵なし）と戻すの両方で確かめ、2 つの答えがそろっていることも見る。
 * 同じなら true（移す finish・戻す done）、違うなら false（どちらも conflict）。
 */
function readsSame(original, held) {
  const hold = decide("hold", original, held);
  const restore = decide("restore", original, held);
  if (hold === "finish" && restore === "done") return true;
  if (hold === "conflict" && restore === "conflict") return false;
  return assert.fail(`移すと戻すの答えがそろわない（${hold}・${restore}）`);
}

test("U4 移す: 元あり・先なし → copy（控えの state に関わらず）", () => {
  for (const state of RECORDED_STATES) {
    assert.equal(decide("hold", originalObject(), null, state), "copy", String(state));
  }
});

test("U4 移す: 両方あり・同じ・先に鍵なし → finish（先の custom が空でも、ほかのキーだけでも）", () => {
  for (const state of RECORDED_STATES) {
    assert.equal(decide("hold", originalObject(), heldObject(), state), "finish", String(state));
  }
  assert.equal(decide("hold", originalObject(), heldObject({ custom: {} })), "finish");
  assert.equal(decide("hold", originalObject(), heldObject({ custom: { owner: "aaaa" } })), "finish");
});

test("U4 移す: 両方あり・同じ・先に鍵あり → copy（値が空文字でも「あり」。対照: 鍵なし → finish）", () => {
  assert.equal(decide("hold", originalObject(), heldObject({ custom: { firebaseStorageDownloadTokens: TOKEN } })), "copy");
  assert.equal(decide("hold", originalObject(), heldObject({ custom: { firebaseStorageDownloadTokens: "" } })), "copy");
  assert.equal(
    decide("hold", originalObject(), heldObject({ custom: { heldDownloadTokens: TOKEN, firebaseStorageDownloadTokens: CONSOLE_TOKEN } })),
    "copy"
  );
  // 対照: 同じ形で、生の鍵だけを外す
  assert.equal(decide("hold", originalObject(), heldObject({ custom: { heldDownloadTokens: TOKEN } })), "finish");
  assert.equal(decide("hold", originalObject(), heldObject({ custom: {} })), "finish");
});

test("U4 移す: 先の鍵は自分のキーだけを見る（prototype 越しは「なし」。対照: 自分のキーなら「あり」）", () => {
  const inherited = Object.create({ firebaseStorageDownloadTokens: TOKEN });
  assert.equal(decide("hold", originalObject(), heldObject({ custom: inherited })), "finish");
  const own = Object.create({});
  own.firebaseStorageDownloadTokens = TOKEN;
  assert.equal(decide("hold", originalObject(), heldObject({ custom: own })), "copy");
});

test("U4 移す: 両方あり・違う → conflict（大きさ・crc32c・md5Hash。先に鍵があっても。対照: 同じなら finish）", () => {
  assert.equal(decide("hold", originalObject(), heldObject({ size: 1235 })), "conflict");
  assert.equal(decide("hold", originalObject(), heldObject({ crc32c: CRC_B })), "conflict");
  assert.equal(decide("hold", originalObject(), heldObject({ md5Hash: MD5_B })), "conflict");
  assert.equal(
    decide("hold", originalObject(), heldObject({ crc32c: CRC_B, custom: { firebaseStorageDownloadTokens: TOKEN } })),
    "conflict"
  );
  assert.equal(decide("hold", originalObject(), heldObject()), "finish");
});

test("U4 移す: 元なし・先あり → done（控えの state に関わらず）", () => {
  for (const state of RECORDED_STATES) {
    assert.equal(decide("hold", null, heldObject(), state), "done", String(state));
  }
});

test("U4 移す: 両方なし → missing（控えの state に関わらず）", () => {
  for (const state of RECORDED_STATES) {
    assert.equal(decide("hold", null, null, state), "missing", String(state));
  }
});

test("U4 戻す: 元あり・先なし → done（控えの state に関わらず）", () => {
  for (const state of RECORDED_STATES) {
    assert.equal(decide("restore", originalObject(), null, state), "done", String(state));
  }
});

test("U4 戻す: 両方あり・同じ → done（先に生の鍵が付いていても）", () => {
  for (const state of RECORDED_STATES) {
    assert.equal(decide("restore", originalObject(), heldObject(), state), "done", String(state));
  }
  assert.equal(
    decide("restore", originalObject(), heldObject({ custom: { firebaseStorageDownloadTokens: CONSOLE_TOKEN } })),
    "done"
  );
});

test("U4 戻す: 両方あり・違う → conflict（大きさ・crc32c・md5Hash。対照: 同じなら done）", () => {
  assert.equal(decide("restore", originalObject(), heldObject({ size: 1235 })), "conflict");
  assert.equal(decide("restore", originalObject(), heldObject({ crc32c: CRC_B })), "conflict");
  assert.equal(decide("restore", originalObject(), heldObject({ md5Hash: MD5_B })), "conflict");
  assert.equal(decide("restore", originalObject(), heldObject()), "done");
});

test("U4 戻す: 元なし・先あり → copy（控えの state に関わらず）", () => {
  for (const state of RECORDED_STATES) {
    assert.equal(decide("restore", null, heldObject(), state), "copy", String(state));
  }
});

test("U4 戻す: 両方なし → 控えが missing なら done、planned・moved・壊れた値・undefined なら missing", () => {
  assert.equal(decide("restore", null, null, "missing"), "done");
  for (const state of ["planned", "moved", undefined, null, "Missing", "missing ", "", 0, {}, ["missing"]]) {
    assert.equal(decide("restore", null, null, state), "missing", String(state));
  }
});

test("U4 「同じ」の端: crc32c が空・無い・文字列でない → 違う（対照: 両方が同じ空でない文字列なら同じ）", () => {
  assert.equal(readsSame(originalObject({ crc32c: "" }), heldObject({ crc32c: "" })), false);
  assert.equal(readsSame(withoutField(originalObject(), "crc32c"), withoutField(heldObject(), "crc32c")), false);
  assert.equal(readsSame(originalObject({ crc32c: null }), heldObject({ crc32c: null })), false);
  assert.equal(readsSame(originalObject({ crc32c: 123 }), heldObject({ crc32c: 123 })), false);
  assert.equal(readsSame(originalObject(), heldObject({ crc32c: "" })), false);
  assert.equal(readsSame(originalObject({ crc32c: "" }), heldObject()), false);
  assert.equal(readsSame(originalObject(), heldObject()), true);
});

test("U4 「同じ」の端: size が NaN・Infinity・文字列・無い → 違う（対照: 両方が同じ有限の数なら同じ）", () => {
  for (const bad of [NaN, Infinity, -Infinity, "1234", null]) {
    assert.equal(readsSame(originalObject({ size: bad }), heldObject({ size: bad })), false, String(bad));
  }
  assert.equal(readsSame(withoutField(originalObject(), "size"), withoutField(heldObject(), "size")), false);
  assert.equal(readsSame(originalObject(), heldObject({ size: "1234" })), false);
  assert.equal(readsSame(originalObject({ size: 0 }), heldObject({ size: 0 })), true);
  assert.equal(readsSame(originalObject(), heldObject()), true);
});

test("U4 「同じ」の端: md5Hash は両方にあるときだけ比べる（片方だけ＝比べない・両方で違う＝違う・両方で同じ＝同じ）", () => {
  // 片方だけ（null・空文字・欄なし）なら比べない
  for (const absent of [null, ""]) {
    assert.equal(readsSame(originalObject({ md5Hash: absent }), heldObject()), true, String(absent));
    assert.equal(readsSame(originalObject(), heldObject({ md5Hash: absent })), true, String(absent));
  }
  assert.equal(readsSame(withoutField(originalObject(), "md5Hash"), heldObject()), true);
  assert.equal(readsSame(originalObject(), withoutField(heldObject(), "md5Hash")), true);
  assert.equal(readsSame(originalObject({ md5Hash: null }), heldObject({ md5Hash: null })), true);
  // 両方で違えば違う・両方で同じなら同じ
  assert.equal(readsSame(originalObject(), heldObject({ md5Hash: MD5_B })), false);
  assert.equal(readsSame(originalObject({ md5Hash: MD5_B }), heldObject({ md5Hash: MD5_B })), true);
  assert.equal(readsSame(originalObject(), heldObject()), true);
});

test("U4 引数: original・held が undefined・配列・オブジェクトでない値なら固定の文言の TypeError（対照: null は「無い」として通る）", () => {
  for (const direction of ["hold", "restore"]) {
    for (const bad of [undefined, [], [originalObject()], "x", 0, true]) {
      assert.throws(() => decide(direction, bad, heldObject()), isFixedTypeError, `${direction} original`);
      assert.throws(() => decide(direction, originalObject(), bad), isFixedTypeError, `${direction} held`);
      assert.throws(() => decide(direction, bad, null), isFixedTypeError, `${direction} original と null`);
      assert.throws(() => decide(direction, null, bad), isFixedTypeError, `${direction} null と held`);
    }
    // 欄そのものが無い（undefined）も投げる
    assert.throws(() => decidePhotoStep({ direction, held: null, recordedState: "moved" }), isFixedTypeError);
    assert.throws(() => decidePhotoStep({ direction, original: null, recordedState: "moved" }), isFixedTypeError);
  }
  // 対照: 同じ形で undefined を null にすると、「無い」として通る
  assert.equal(decide("hold", null, null), "missing");
  assert.equal(decide("hold", null, heldObject()), "done");
  assert.equal(decide("hold", originalObject(), null), "copy");
  assert.equal(decide("restore", null, null, "missing"), "done");
  assert.equal(decide("restore", null, heldObject()), "copy");
  assert.equal(decide("restore", originalObject(), null), "done");
});

test("U4 引数: direction が hold・restore 以外なら固定の文言の TypeError（対照: 2 つは通る）", () => {
  for (const bad of ["Hold", "RESTORE", "takedown", "", undefined, null, 1, ["hold"]]) {
    assert.throws(() => decide(bad, originalObject(), null), isFixedTypeError, String(bad));
  }
  assert.equal(decide("hold", originalObject(), null), "copy");
  assert.equal(decide("restore", originalObject(), null), "done");
});

test("U4 引数: 移すの「両方あり・同じ」で held.custom が配列でないオブジェクトでなければ固定の文言の TypeError（対照: {} なら finish）", () => {
  for (const bad of [null, undefined, [], [TOKEN], "x", 0]) {
    assert.throws(() => decide("hold", originalObject(), heldObject({ custom: bad })), isFixedTypeError, String(bad));
  }
  assert.equal(decide("hold", originalObject(), heldObject({ custom: {} })), "finish");
});

// MARK: - 鍵の付け替え（作業 2.2）

test("heldCustom: 鍵があれば heldDownloadTokens に移し、firebaseStorageDownloadTokens は外す（ほかのキーはそのまま）", () => {
  assert.deepEqual(heldCustom({ firebaseStorageDownloadTokens: TOKEN, owner: "aaaa", note: "" }), {
    owner: "aaaa",
    note: "",
    heldDownloadTokens: TOKEN,
  });
});

test("heldCustom: 鍵が無ければ、鍵も別名も付けない（対照: 鍵があれば別名が付く）", () => {
  assert.deepEqual(heldCustom({}), {});
  assert.deepEqual(heldCustom({ owner: "aaaa" }), { owner: "aaaa" });
  assert.deepEqual(heldCustom({ firebaseStorageDownloadTokens: TOKEN }), { heldDownloadTokens: TOKEN });
});

test("heldCustom: 元に heldDownloadTokens が既にあれば捨てる（鍵あり・鍵なしの両方）", () => {
  assert.deepEqual(heldCustom({ heldDownloadTokens: CONSOLE_TOKEN, owner: "aaaa" }), { owner: "aaaa" });
  assert.deepEqual(heldCustom({ heldDownloadTokens: CONSOLE_TOKEN, firebaseStorageDownloadTokens: TOKEN }), {
    heldDownloadTokens: TOKEN,
  });
});

test("heldCustom: 鍵の値は、空文字・文字列以外でもそのまま移す", () => {
  for (const value of ["", 0, null, ["aaaa"]]) {
    assert.deepEqual(heldCustom({ firebaseStorageDownloadTokens: value }), { heldDownloadTokens: value }, String(value));
  }
});

test("restoredCustom: heldDownloadTokens があれば firebaseStorageDownloadTokens に戻す（ほかのキーはそのまま。対照: 無ければ付けない）", () => {
  assert.deepEqual(restoredCustom({ heldDownloadTokens: TOKEN, owner: "aaaa", note: "" }), {
    owner: "aaaa",
    note: "",
    firebaseStorageDownloadTokens: TOKEN,
  });
  for (const value of ["", 0, null]) {
    assert.deepEqual(restoredCustom({ heldDownloadTokens: value }), { firebaseStorageDownloadTokens: value }, String(value));
  }
  assert.deepEqual(restoredCustom({ owner: "aaaa" }), { owner: "aaaa" });
  assert.deepEqual(restoredCustom({}), {});
});

test("restoredCustom: 先に付いた生の firebaseStorageDownloadTokens は捨てる（heldDownloadTokens があってもなくても）", () => {
  assert.deepEqual(restoredCustom({ firebaseStorageDownloadTokens: CONSOLE_TOKEN }), {});
  assert.deepEqual(restoredCustom({ firebaseStorageDownloadTokens: CONSOLE_TOKEN, owner: "aaaa" }), { owner: "aaaa" });
  assert.deepEqual(restoredCustom({ firebaseStorageDownloadTokens: CONSOLE_TOKEN, heldDownloadTokens: TOKEN }), {
    firebaseStorageDownloadTokens: TOKEN,
  });
});

test("鍵の付け替えの往復: heldDownloadTokens を持たない custom は元と同じに戻り、鍵の無い custom には鍵が付かない", () => {
  const samples = [
    {},
    { owner: "aaaa" },
    { firebaseStorageDownloadTokens: TOKEN },
    { firebaseStorageDownloadTokens: TOKEN, owner: "aaaa", note: "" },
    { firebaseStorageDownloadTokens: "" },
  ];
  for (const custom of samples) {
    assert.deepEqual(restoredCustom(heldCustom(custom)), custom);
    // 移した先には、生の鍵の名前が自分のキーとして無い
    assert.equal(Object.hasOwn(heldCustom(custom), "firebaseStorageDownloadTokens"), false);
  }
  for (const custom of [{}, { owner: "aaaa" }]) {
    const back = restoredCustom(heldCustom(custom));
    assert.equal(Object.hasOwn(back, "firebaseStorageDownloadTokens"), false);
    assert.equal(Object.hasOwn(back, "heldDownloadTokens"), false);
  }
});

test("鍵の付け替え: 新しいオブジェクトを返し、渡したものを変えない", () => {
  const inputs = () => [
    {},
    { owner: "aaaa" },
    { firebaseStorageDownloadTokens: TOKEN, owner: "aaaa" },
    { heldDownloadTokens: TOKEN, owner: "aaaa" },
    { firebaseStorageDownloadTokens: CONSOLE_TOKEN, heldDownloadTokens: TOKEN, owner: "aaaa" },
  ];
  for (const fn of [heldCustom, restoredCustom]) {
    for (const input of inputs()) {
      const before = structuredClone(input);
      const result = fn(input);
      assert.notEqual(result, input, `${fn.name} が渡したものをそのまま返した`);
      assert.deepEqual(input, before, `${fn.name} が渡したものを変えた`);
    }
  }
});

test("鍵の付け替え: custom が配列でないオブジェクトでなければ固定の文言の TypeError（対照: {} は通る）", () => {
  for (const fn of [heldCustom, restoredCustom]) {
    for (const bad of [null, undefined, [], [["firebaseStorageDownloadTokens", TOKEN]], "x", 0]) {
      assert.throws(() => fn(bad), isFixedTypeError, `${fn.name} ${String(bad)}`);
    }
    assert.deepEqual(fn({}), {});
  }
});

// MARK: - U3: 指紋（作業 2.2）

/** 遅延で読んだ本物の型（loadFirestoreTypes が 1 回だけ入れる）。 */
let firestoreTypes = null;

/**
 * functions の firebase-admin/firestore から、本物の Timestamp・GeoPoint と、参照を作るための Firestore を借りる。
 * scripts/soratomo-admin.js の functionsRequire と同じ形（functions/ を起点にした require）。
 * 初めて呼ばれたときに 1 回だけ読む。読めなければそのまま投げる（その試験が赤になる。skip にしない）。
 * Firestore は、要求を送るまで通信しない（doc() で参照を作るだけ）。プロジェクトは作り物の demo- のもの。
 */
function loadFirestoreTypes() {
  if (firestoreTypes === null) {
    const functionsRequire = createRequire(path.join(__dirname, "..", "functions", "package.json"));
    const { Timestamp, GeoPoint, Firestore } = functionsRequire("firebase-admin/firestore");
    const db = new Firestore({ projectId: "demo-soramoyou-security" });
    firestoreTypes = { Timestamp, GeoPoint, db };
  }
  return firestoreTypes;
}

/** 値 1 つの指紋（知らない名前の項目 x に入れて取る）。 */
function hashOf(value) {
  return fingerprintFields({ x: value }).x;
}

/** 指紋に入れない 3 項目。 */
const UNFINGERPRINTED = ["likesCount", "commentsCount", "visibility"];

/** 本物の型を使った、投稿の文書の作り物（呼ぶたびに新しく作る）。 */
function samplePost() {
  const { Timestamp, GeoPoint, db } = loadFirestoreTypes();
  return {
    postId: POST_ID,
    userId: OWNER,
    images: [
      { storagePath: current("posts", "public", "sky-1.jpg"), width: 1080, height: 1350 },
      { storagePath: current("posts", "public", "sky-2.jpg"), width: 1080, height: 1350 },
    ],
    visibility: "public",
    likesCount: 3,
    commentsCount: 1,
    createdAt: new Timestamp(1700000000, 0),
    updatedAt: new Timestamp(1700000000, 500),
    caption: "空",
    hashtags: ["空", "夕焼け"],
    location: { latitude: 35, longitude: 139, city: "aaaa" },
    capturedAt: new Timestamp(1699999999, 999999999),
    editSettings: { brightness: 0.1, contrast: -0.2 },
    // アプリは書かないが、型の見分けを確かめるための項目（知らない名前）
    point: new GeoPoint(35, 139),
    ref: db.doc(`posts/${POST_ID}`),
    bytes: Buffer.from([1, 2, 3]),
  };
}

test("U3 指紋の形: 最上位の項目ごとに 16 進 64 桁。いいね・コメントの数と公開範囲はキーごと出さない", () => {
  const post = samplePost();
  const hashes = fingerprintFields(post);
  const expectedKeys = Object.keys(post)
    .filter((key) => !UNFINGERPRINTED.includes(key))
    .sort();
  assert.deepEqual(Object.keys(hashes).sort(), expectedKeys);
  for (const [key, hash] of Object.entries(hashes)) assert.match(hash, /^[0-9a-f]{64}$/, key);
  for (const key of UNFINGERPRINTED) assert.equal(Object.hasOwn(hashes, key), false, key);
});

test("U3 いいね・コメントの数と公開範囲を変えても指紋は同じ（対照: キャプションを変えれば違う）", () => {
  const base = fingerprintFields(samplePost());
  assert.deepEqual(fingerprintFields({ ...samplePost(), likesCount: 99, commentsCount: 42, visibility: "private" }), base);
  // 3 項目の欄ごと無くしても同じ
  const withoutCounts = Object.fromEntries(Object.entries(samplePost()).filter(([key]) => !UNFINGERPRINTED.includes(key)));
  assert.deepEqual(fingerprintFields(withoutCounts), base);
  assert.notDeepEqual(fingerprintFields({ ...samplePost(), caption: "雲" }), base);
});

test("U3 キーの順が違っても同じ（最上位も、入れ子の map も。対照: 入れ子の値を 1 つ変えれば違う）", () => {
  const a = {
    caption: "空",
    editSettings: { brightness: 0.1, contrast: -0.2, nested: { x: 1, y: 2 } },
    location: { latitude: 35, longitude: 139, city: "aaaa" },
  };
  const b = {
    location: { city: "aaaa", longitude: 139, latitude: 35 },
    editSettings: { nested: { y: 2, x: 1 }, contrast: -0.2, brightness: 0.1 },
    caption: "空",
  };
  assert.deepEqual(fingerprintFields(b), fingerprintFields(a));
  const c = { ...b, editSettings: { nested: { y: 3, x: 1 }, contrast: -0.2, brightness: 0.1 } };
  assert.notEqual(fingerprintFields(c).editSettings, fingerprintFields(a).editSettings);
  assert.equal(fingerprintFields(c).caption, fingerprintFields(a).caption);
});

test("U3 prototype が null の map も、ふつうの map と同じに表す（対照: 同じ中身のクラスのインスタンスとは違う）", () => {
  const nullProto = Object.assign(Object.create(null), { city: "aaaa", latitude: 35, longitude: 139 });
  assert.equal(hashOf(nullProto), hashOf({ latitude: 35, longitude: 139, city: "aaaa" }));
  class Place {
    constructor() {
      this.latitude = 35;
      this.longitude = 139;
      this.city = "aaaa";
    }
  }
  assert.notEqual(hashOf(new Place()), hashOf({ latitude: 35, longitude: 139, city: "aaaa" }));
});

test("U3 本物の Timestamp: 1 ナノ秒違えば違う（対照: 同じ秒とナノ秒なら、別に作っても同じ）", () => {
  const { Timestamp } = loadFirestoreTypes();
  assert.equal(hashOf(new Timestamp(1700000000, 1)), hashOf(new Timestamp(1700000000, 1)));
  assert.notEqual(hashOf(new Timestamp(1700000000, 1)), hashOf(new Timestamp(1700000000, 2)));
  assert.notEqual(hashOf(new Timestamp(1700000000, 1)), hashOf(new Timestamp(1700000001, 1)));
  // 入れ子の map の中でも
  assert.notEqual(hashOf({ at: new Timestamp(1700000000, 0) }), hashOf({ at: new Timestamp(1700000000, 1) }));
  assert.equal(hashOf({ at: new Timestamp(1700000000, 0) }), hashOf({ at: new Timestamp(1700000000, 0) }));
});

test("U3 配列の順が違えば違う（対照: 同じ順なら同じ）", () => {
  assert.notEqual(hashOf(["空", "夕焼け"]), hashOf(["夕焼け", "空"]));
  assert.equal(hashOf(["空", "夕焼け"]), hashOf(["空", "夕焼け"]));
  const p1 = { storagePath: current("posts", "public", "sky-1.jpg") };
  const p2 = { storagePath: current("posts", "public", "sky-2.jpg") };
  assert.notEqual(fingerprintFields({ images: [p1, p2] }).images, fingerprintFields({ images: [p2, p1] }).images);
  assert.equal(fingerprintFields({ images: [p1, p2] }).images, fingerprintFields({ images: [{ ...p1 }, { ...p2 }] }).images);
});

test("U3 location のふつうの map は、city だけ違っても違う（位置の型と見なさず、map として全部の項目を入れる）", () => {
  const { GeoPoint } = loadFirestoreTypes();
  const location = (city) => ({ latitude: 35, longitude: 139, city });
  assert.notEqual(fingerprintFields({ location: location("aaaa") }).location, fingerprintFields({ location: location("bbbb") }).location);
  assert.equal(fingerprintFields({ location: location("aaaa") }).location, fingerprintFields({ location: location("aaaa") }).location);
  // 対照: 同じ緯度と経度の本物の GeoPoint とも違う（map と位置の型を取り違えない）
  assert.notEqual(hashOf({ latitude: 35, longitude: 139 }), hashOf(new GeoPoint(35, 139)));
});

test("U3 本物の GeoPoint: 緯度か経度が 1 つ違えば違う（対照: 同じなら、別に作っても同じ）", () => {
  const { GeoPoint } = loadFirestoreTypes();
  assert.equal(hashOf(new GeoPoint(35, 139)), hashOf(new GeoPoint(35, 139)));
  assert.notEqual(hashOf(new GeoPoint(35, 139)), hashOf(new GeoPoint(35.000001, 139)));
  assert.notEqual(hashOf(new GeoPoint(35, 139)), hashOf(new GeoPoint(35, 139.000001)));
  // 緯度と経度を入れ替えた物とも違う
  assert.notEqual(hashOf(new GeoPoint(35, 36)), hashOf(new GeoPoint(36, 35)));
});

test("U3 本物の参照: 置き場所が違えば違う（対照: 同じ置き場所なら、別に作っても同じ）", () => {
  const { db } = loadFirestoreTypes();
  assert.equal(hashOf(db.doc(`posts/${POST_ID}`)), hashOf(db.doc(`posts/${POST_ID}`)));
  assert.notEqual(hashOf(db.doc(`posts/${POST_ID}`)), hashOf(db.doc(`users/${POST_ID}`)));
  assert.notEqual(hashOf(db.doc(`posts/${POST_ID}`)), hashOf(db.doc(`posts/${POST_ID}/comments/${POST_ID}`)));
  // 置き場所と同じ文字列とも違う（型の印が付く）
  assert.notEqual(hashOf(db.doc(`posts/${POST_ID}`)), hashOf(`posts/${POST_ID}`));
});

test("U3 bytes: 1 つ違えば違う（対照: 同じ中身なら、Buffer と Uint8Array・ArrayBuffer の一部でも同じ）", () => {
  assert.notEqual(hashOf(Buffer.from([1, 2, 3])), hashOf(Buffer.from([1, 2, 4])));
  assert.notEqual(hashOf(new Uint8Array([1, 2, 3])), hashOf(new Uint8Array([1, 2, 3, 0])));
  assert.equal(hashOf(Buffer.from([1, 2, 3])), hashOf(new Uint8Array([1, 2, 3])));
  // 大きな ArrayBuffer の一部（byteOffset が 0 でない）でも、自分の範囲だけを見る
  const larger = new Uint8Array([9, 1, 2, 3, 9]);
  assert.equal(hashOf(larger.subarray(1, 4)), hashOf(new Uint8Array([1, 2, 3])));
  // 同じ数を並べた配列とは違う（型の印が付く）
  assert.notEqual(hashOf(new Uint8Array([1, 2, 3])), hashOf([1, 2, 3]));
});

test('U3 型の印: "1" と 1・1 と 1n・true と "true"・null と欄なし・[] と {} が違う', () => {
  assert.notEqual(hashOf("1"), hashOf(1));
  assert.notEqual(hashOf(1), hashOf(1n));
  assert.notEqual(hashOf("1"), hashOf(1n));
  assert.notEqual(hashOf(true), hashOf("true"));
  assert.notEqual(hashOf(null), hashOf("null"));
  assert.notEqual(hashOf([]), hashOf({}));
  assert.notDeepEqual(fingerprintFields({ caption: null }), fingerprintFields({}));
  assert.notEqual(hashOf({ a: null }), hashOf({}));
  // 対照: 同じ値なら同じ
  assert.equal(hashOf("1"), hashOf("1"));
  assert.equal(hashOf(1n), hashOf(1n));
  assert.equal(hashOf(null), hashOf(null));
  assert.equal(hashOf([]), hashOf([]));
  assert.equal(hashOf({}), hashOf({}));
});

test("U3 数の端: 0 と -0・NaN・Infinity・-Infinity を区別する（対照: 同じ数なら同じ）", () => {
  const numbers = [0, -0, NaN, Infinity, -Infinity, 1, 1.5];
  for (let i = 0; i < numbers.length; i += 1) {
    for (let j = i + 1; j < numbers.length; j += 1) {
      assert.notEqual(hashOf(numbers[i]), hashOf(numbers[j]), `${Object.is(numbers[i], -0) ? "-0" : numbers[i]} と ${numbers[j]}`);
    }
    assert.equal(hashOf(numbers[i]), hashOf(numbers[i]));
  }
});

test('U3 区切りがあいまいにならない（文字やキーの中の , : " で、別の形と同じ指紋にならない）', () => {
  assert.notEqual(hashOf(["a,s:b"]), hashOf(["a", "b"]));
  assert.notEqual(hashOf({ a: "b", c: "d" }), hashOf({ 'a:s:"b",c': "d" }));
  assert.notEqual(hashOf({ a: "b", c: "d" }), hashOf({ "a:s:b,c": "d" }));
  // 対照: 同じ形なら同じ
  assert.equal(hashOf(["a", "b"]), hashOf(["a", "b"]));
  assert.equal(hashOf({ a: "b", c: "d" }), hashOf({ c: "d", a: "b" }));
});

test("U3 知らない型は投げず、同じ値なら同じ指紋（列挙できる中身かコンストラクタの名前が違えば違う）", () => {
  class SkyThing {
    constructor(value) {
      this.value = value;
    }
  }
  class CloudThing {
    constructor(value) {
      this.value = value;
    }
  }
  assert.doesNotThrow(() => fingerprintFields({ x: new SkyThing(1), d: new Date(0), m: new Map([[1, 2]]) }));
  assert.equal(hashOf(new SkyThing(1)), hashOf(new SkyThing(1)));
  assert.notEqual(hashOf(new SkyThing(1)), hashOf(new SkyThing(2)));
  assert.notEqual(hashOf(new SkyThing(1)), hashOf(new CloudThing(1)));
  assert.notEqual(hashOf(new SkyThing(1)), hashOf({ value: 1 }));
});

test("U3 fingerprintFields: postData が配列でないオブジェクトでなければ、固定の文言の TypeError（対照: オブジェクトなら投げない）", () => {
  for (const bad of [null, undefined, "caption", 1, true, [], [{ caption: "空" }]]) {
    assert.throws(() => fingerprintFields(bad), isFixedTypeError, String(bad));
  }
  assert.deepEqual(fingerprintFields({}), {});
  assert.doesNotThrow(() => fingerprintFields({ caption: "空" }));
});

test("U3 指紋と違う項目: キャプションを変えると caption だけ、いいねの数だけ変えると違う項目は無い", () => {
  const before = fingerprintFields(samplePost());
  assert.deepEqual(diffFields(before, fingerprintFields({ ...samplePost(), caption: "雲" })), { names: ["caption"], otherCount: 0 });
  assert.deepEqual(diffFields(before, fingerprintFields({ ...samplePost(), likesCount: 100 })), { names: [], otherCount: 0 });
  assert.deepEqual(diffFields(before, fingerprintFields(samplePost())), { names: [], otherCount: 0 });
});

// MARK: - U3a: 控えに書く指紋（作業 5.2a）
//
// 知っている項目は fingerprintFields と同じく 1 つずつ、ほかの項目はまとめて OTHER_FIELDS_KEY の 1 つ（控えを小さく保つため）。

/** samplePost から、知らない名前の項目（point・ref・bytes）を外したもの */
function knownOnlyPost() {
  const { point: _point, ref: _ref, bytes: _bytes, ...rest } = samplePost();
  return rest;
}

test("U3a recordFingerprints: 知らない項目が無い投稿は、fingerprintFields と同じ地図（OTHER_FIELDS_KEY を作らない）", () => {
  const post = knownOnlyPost();
  assert.deepEqual(recordFingerprints(post), fingerprintFields(post));
  assert.equal(Object.hasOwn(recordFingerprints(post), OTHER_FIELDS_KEY), false);
  assert.equal(OTHER_FIELDS_KEY, "(others)");
});

test("U3a recordFingerprints: 知らない項目はまとめて OTHER_FIELDS_KEY の 1 つ。知っている項目の指紋は fingerprintFields と同じ値・キーは文字の順", () => {
  const post = samplePost();
  const record = recordFingerprints(post);
  const full = fingerprintFields(post);
  const known = Object.keys(fingerprintFields(knownOnlyPost()));
  assert.deepEqual(Object.keys(record), [...known, OTHER_FIELDS_KEY].sort());
  for (const key of known) assert.equal(record[key], full[key], key);
  for (const key of ["point", "ref", "bytes", ...UNFINGERPRINTED]) assert.equal(Object.hasOwn(record, key), false, key);
  assert.match(record[OTHER_FIELDS_KEY], /^[0-9a-f]{64}$/);
});

test("U3a まとめた指紋は、知らない項目の値・名前・有無が変われば変わる（対照: キーの順・知っている項目・いいねの数だけの違いでは同じ）", () => {
  const base = recordFingerprints(samplePost())[OTHER_FIELDS_KEY];
  const othersOf = (post) => recordFingerprints(post)[OTHER_FIELDS_KEY];
  assert.notEqual(othersOf({ ...samplePost(), bytes: Buffer.from([1, 2, 4]) }), base, "値");
  const { point, ...renamed } = samplePost();
  assert.notEqual(othersOf({ ...renamed, point2: point }), base, "名前");
  assert.notEqual(othersOf({ ...samplePost(), extra: true }), base, "足した");
  const { bytes: _bytes, ...removed } = samplePost();
  assert.notEqual(othersOf(removed), base, "外した");
  // 対照
  const reversed = Object.fromEntries(Object.entries(samplePost()).reverse());
  assert.deepEqual(recordFingerprints(reversed), recordFingerprints(samplePost()));
  assert.equal(othersOf({ ...samplePost(), caption: "雲" }), base);
  assert.deepEqual(recordFingerprints({ ...samplePost(), likesCount: 100 }), recordFingerprints(samplePost()));
});

test("U3a 投稿に OTHER_FIELDS_KEY や __proto__ という名前の項目があっても、まとめる側に入る（ぶつからない・値が変われば変わる）", () => {
  const same = recordFingerprints({ caption: "空", [OTHER_FIELDS_KEY]: "a" });
  assert.deepEqual(Object.keys(same), [OTHER_FIELDS_KEY, "caption"]);
  assert.notEqual(recordFingerprints({ caption: "空", [OTHER_FIELDS_KEY]: "b" })[OTHER_FIELDS_KEY], same[OTHER_FIELDS_KEY]);
  // JSON.parse は __proto__ を自分のキーとして作る
  const proto = recordFingerprints(JSON.parse('{"caption":"空","__proto__":1}'));
  assert.deepEqual(Object.keys(proto), [OTHER_FIELDS_KEY, "caption"]);
  assert.notEqual(recordFingerprints(JSON.parse('{"caption":"空","__proto__":2}'))[OTHER_FIELDS_KEY], proto[OTHER_FIELDS_KEY]);
});

test("U3a 大きさ: 知らない項目が 16,000 個あっても、鍵は知っている項目と OTHER_FIELDS_KEY だけ（対照: fingerprintFields は項目の数だけ増える）", () => {
  const post = samplePost();
  for (let i = 0; i < 16000; i++) post[`x${String(i).padStart(5, "0")}`] = true;
  const knownCount = Object.keys(fingerprintFields(knownOnlyPost())).length;
  assert.equal(Object.keys(recordFingerprints(post)).length, knownCount + 1);
  assert.ok(Object.keys(fingerprintFields(post)).length > 16000);
});

test("U3a diffFields との組: 知らない項目が変わると、名前は出さず otherCount が 1（対照: キャプションなら caption の名前）", () => {
  const before = recordFingerprints(samplePost());
  assert.deepEqual(diffFields(before, recordFingerprints({ ...samplePost(), extra: true, more: 1 })), {
    names: [],
    otherCount: 1,
  });
  assert.deepEqual(diffFields(before, recordFingerprints({ ...samplePost(), caption: "雲" })), { names: ["caption"], otherCount: 0 });
  assert.deepEqual(diffFields(before, recordFingerprints(samplePost())), { names: [], otherCount: 0 });
});

test("U3a recordFingerprints: postData が配列でないオブジェクトでなければ、fingerprintFields と同じ文言の TypeError（対照: {} は {}）", () => {
  for (const bad of [null, undefined, [], "x", 1]) {
    let expected;
    try {
      fingerprintFields(bad);
    } catch (err) {
      expected = err.message;
    }
    assert.throws(() => recordFingerprints(bad), (err) => err instanceof TypeError && err.message === expected, String(bad));
  }
  assert.deepEqual(recordFingerprints({}), {});
});

// MARK: - diffFields（作業 2.2）

/** 指紋の作り物（見ただけで作り物と分かる形）。 */
const HASH_A = "a".repeat(64);
const HASH_B = "b".repeat(64);

/** Post.swift の toFirestoreData（124 行目から）が書く 28 項目。部品と別に書き写した物。 */
const POST_SWIFT_FIELDS = [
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
];

test("diffFields: 同じ指紋なら、違う項目は無い", () => {
  const hashes = { userId: HASH_A, caption: HASH_A, extra: HASH_A };
  assert.deepEqual(diffFields(hashes, { ...hashes }), { names: [], otherCount: 0 });
  assert.deepEqual(diffFields({}, {}), { names: [], otherCount: 0 });
});

test("diffFields: 知っている名前だけが違えば、その名前を文字の順で返す", () => {
  const before = { skyType: HASH_A, userId: HASH_A, caption: HASH_A, hashtags: HASH_A };
  const after = { skyType: HASH_B, userId: HASH_A, caption: HASH_B, hashtags: HASH_A };
  assert.deepEqual(diffFields(before, after), { names: ["caption", "skyType"], otherCount: 0 });
});

test("diffFields: 知らない名前が違えば数だけを返し、返り値に名前が出ない", () => {
  const before = { caption: HASH_A, leakmark_field: HASH_A, "leakmark/other": HASH_A };
  const after = { caption: HASH_A, leakmark_field: HASH_B, "leakmark/other": HASH_B };
  const result = diffFields(before, after);
  assert.deepEqual(result, { names: [], otherCount: 2 });
  assert.ok(!JSON.stringify(result).includes("leakmark"));
  // 知っている名前と混ざっても、知らない名前は数だけ
  const mixed = diffFields(before, { ...after, caption: HASH_B });
  assert.deepEqual(mixed, { names: ["caption"], otherCount: 2 });
  assert.ok(!JSON.stringify(mixed).includes("leakmark"));
});

test("diffFields: 片方にしかないキーも違う項目に数える（どちらの向きも。値が undefined の欄も）", () => {
  assert.deepEqual(diffFields({ caption: HASH_A }, {}), { names: ["caption"], otherCount: 0 });
  assert.deepEqual(diffFields({}, { caption: HASH_A }), { names: ["caption"], otherCount: 0 });
  assert.deepEqual(diffFields({ extra: HASH_A }, {}), { names: [], otherCount: 1 });
  assert.deepEqual(diffFields({}, { extra: HASH_A }), { names: [], otherCount: 1 });
  assert.deepEqual(diffFields({ caption: undefined }, {}), { names: ["caption"], otherCount: 0 });
  // 対照: 両方にあって同じなら数えない
  assert.deepEqual(diffFields({ caption: HASH_A, extra: HASH_A }, { caption: HASH_A, extra: HASH_A }), {
    names: [],
    otherCount: 0,
  });
});

test("diffFields: __proto__・constructor・toString などの名前は、知っている名前として扱わない（数だけ）", () => {
  const protoNames = ["__proto__", "constructor", "toString", "hasOwnProperty", "valueOf", "__defineGetter__"];
  const before = Object.fromEntries(protoNames.map((name) => [name, HASH_A]));
  const after = Object.fromEntries(protoNames.map((name) => [name, HASH_B]));
  // 試験の前提: __proto__ も自分のキーとして入っている（{ __proto__: … } と書くと入らないので fromEntries で作る）
  assert.deepEqual(Object.keys(before), protoNames);
  assert.deepEqual(diffFields(before, after), { names: [], otherCount: protoNames.length });
  assert.deepEqual(diffFields(before, {}), { names: [], otherCount: protoNames.length });
  assert.deepEqual(diffFields({}, after), { names: [], otherCount: protoNames.length });
  // 対照: 知っている名前なら名前が出る
  assert.deepEqual(diffFields({ caption: HASH_A }, { caption: HASH_B }), { names: ["caption"], otherCount: 0 });
});

test("diffFields: Post.swift の 28 項目は、どれも知っている名前として返す", () => {
  assert.equal(POST_SWIFT_FIELDS.length, 28);
  assert.equal(new Set(POST_SWIFT_FIELDS).size, 28);
  for (const name of POST_SWIFT_FIELDS) {
    assert.deepEqual(diffFields({ [name]: HASH_A }, { [name]: HASH_B }), { names: [name], otherCount: 0 }, name);
  }
  const all = diffFields(
    Object.fromEntries(POST_SWIFT_FIELDS.map((name) => [name, HASH_A])),
    Object.fromEntries(POST_SWIFT_FIELDS.map((name) => [name, HASH_B]))
  );
  assert.deepEqual(all, { names: [...POST_SWIFT_FIELDS].sort(), otherCount: 0 });
});

test("diffFields: 引数が配列でないオブジェクトでなければ、固定の文言の TypeError（対照: オブジェクトなら投げない）", () => {
  for (const bad of [null, undefined, [], ["caption"], "caption", 0]) {
    assert.throws(() => diffFields(bad, {}), isFixedTypeError, `before ${String(bad)}`);
    assert.throws(() => diffFields({}, bad), isFixedTypeError, `after ${String(bad)}`);
  }
  assert.doesNotThrow(() => diffFields({}, {}));
  assert.doesNotThrow(() => diffFields({ caption: HASH_A }, { caption: HASH_B }));
});

// MARK: - 作業 2.2 の引数

test("引数（作業 2.2）: TypeError の文に、渡された値を入れない", () => {
  const cases = [
    () => fingerprintFields("leakmark-data"),
    () => diffFields("leakmark-before", {}),
    () => diffFields({}, ["leakmark-after"]),
    () => decide("leakmark-direction", null, null),
    () => decide("hold", "leakmark-original", null),
    () => decide("restore", null, ["leakmark-held"]),
    () => decide("hold", originalObject(), heldObject({ custom: "leakmark-custom" })),
    () => heldCustom("leakmark-custom"),
    () => restoredCustom(["leakmark-custom"]),
  ];
  cases.forEach((run, i) => {
    assert.throws(run, (err) => {
      assert.ok(isFixedTypeError(err), `固定の文言でない ${i}`);
      assert.ok(!err.message.includes("leakmark"), `値が入っている ${i}`);
      return true;
    });
  });
});

// MARK: - U5・U6: 時刻の作り物（作業 2.3）

/** 時刻の起点（丸い作り物の秒。本物の通報の日時ではない）。 */
const BASE_SECONDS = 1700000000;

/** 24 時間のミリ秒（部品と別に、数で書く）。 */
const DAY_MS = 86400000;

/** 本物の Timestamp を作る（型は遅延で借りる）。 */
function ts(seconds, nanoseconds = 0) {
  const { Timestamp } = loadFirestoreTypes();
  return new Timestamp(seconds, nanoseconds);
}

/** 期待するミリ秒（部品と別に書く: 秒 × 1000 ＋ ナノ秒をミリ秒へ切り捨て）。 */
function msOf(seconds, nanoseconds = 0) {
  return seconds * 1000 + Math.floor(nanoseconds / 1000000);
}

/**
 * 手作りの、Timestamp に似たクラス。本物では作れない値（範囲外・整数でないナノ秒、整数でない秒）を作るために使う。
 * 本物と同じく、seconds・nanoseconds は prototype の getter、toMillis はメソッド（ふつうのオブジェクトでない）。
 * 範囲の中の値なら、本物の Timestamp と同じ答えになることを対照で見る（U5 の「手作りの Timestamp」の試験）。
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

/**
 * 読めない時刻の各種（[名前, 値]）。呼ぶたびに作る。値としての undefined は入れない（欄が無いのと同じ扱いになる所があるため、
 * 使う試験で別に書く）。
 */
function unreadableTimes() {
  const toMillis = () => BASE_SECONDS * 1000;
  return [
    ["null", null],
    ["文字列", String(BASE_SECONDS)],
    ["空文字", ""],
    ["数（秒）", BASE_SECONDS],
    ["数（ミリ秒）", BASE_SECONDS * 1000],
    ["真偽", true],
    ["配列", [ts(BASE_SECONDS)]],
    ["Date", new Date(BASE_SECONDS * 1000)],
    ["ふつうのオブジェクト（コンソールで書いた map）", { seconds: BASE_SECONDS, nanoseconds: 0 }],
    ["toMillis を持つふつうのオブジェクト", { seconds: BASE_SECONDS, nanoseconds: 0, toMillis }],
    ["toMillis を持つ prototype が null のオブジェクト", Object.assign(Object.create(null), { seconds: BASE_SECONDS, nanoseconds: 0, toMillis })],
    ["ナノ秒が 1e9", new HandmadeTimestamp(BASE_SECONDS, 1000000000)],
    ["ナノ秒が負", new HandmadeTimestamp(BASE_SECONDS, -1)],
    ["ナノ秒が整数でない", new HandmadeTimestamp(BASE_SECONDS, 0.5)],
    ["秒が整数でない", new HandmadeTimestamp(BASE_SECONDS + 0.5, 0)],
  ];
}

/** 並びの全部の入れ替え（要素は同じ物を使う）。 */
function permutations(items) {
  if (items.length <= 1) return [items.slice()];
  const orders = [];
  items.forEach((item, index) => {
    const rest = [...items.slice(0, index), ...items.slice(index + 1)];
    for (const order of permutations(rest)) orders.push([item, ...order]);
  });
  return orders;
}

// MARK: - U5: 今の結果（作業 2.3）

/** 結果の 2 欄だけを持つ要素（通報か控えの中身の作り物）。 */
function reviewed(result, at) {
  return { reviewResult: result, reviewedAt: at };
}

/**
 * 作った後に書かれた通報（更新時刻が作成時刻の 1 秒後）。結果の数え方（design.md「postModerationCore」）で、
 * 中身の 2 項目を数える側。
 */
function writtenLater(data) {
  return reportOf(data, ts(BASE_SECONDS - 600), ts(BASE_SECONDS - 599));
}

/**
 * 今の結果を取る（要素は全部、作った後に書かれた通報として渡す・控えは無し）。
 * 投げたら AssertionError にする（投げないことも一緒に見るため）。
 */
function latestOf(entries) {
  let answer;
  assert.doesNotThrow(() => {
    answer = latestResult({ reports: entries.map(writtenLater), record: null });
  });
  return answer;
}

/** 今の結果を、通報（ReportSnap）と控えをそのまま渡して取る。投げたら AssertionError にする。 */
function latestWith(reports, record) {
  let answer;
  assert.doesNotThrow(() => {
    answer = latestResult({ reports, record });
  });
  return answer;
}

/** 決まった結果の期待（broken: false）。 */
function settled(result, seconds, nanoseconds = 0) {
  return { result, reviewedAtMs: msOf(seconds, nanoseconds), broken: false };
}

/** 保全中（壊れた・食い違い）の期待。時刻は読めた物。 */
function brokenAt(seconds, nanoseconds = 0) {
  return { result: "hold", reviewedAtMs: msOf(seconds, nanoseconds), broken: true };
}

/** 保全中で、読めた時刻が 1 つも無いときの期待。 */
const BROKEN_NO_TIME = Object.freeze({ result: "hold", reviewedAtMs: null, broken: true });

/** まだ結果が無いときの期待。 */
const NOT_YET = Object.freeze({ result: null, reviewedAtMs: null, broken: false });

/**
 * 数えない要素（結果の 2 欄が無い、通報と控えの中身の作り物）。呼ぶたびに作る。
 * ほかの時刻の欄（createdAt・hiddenAt）は、どの試験の結果の時刻よりも新しくしておく（読み違えたら答えが変わるように）。
 */
function uncountedEntries() {
  return [
    { postId: POST_ID, reason: "aaaa", reporterId: OTHER, reportedUserId: OWNER, createdAt: ts(BASE_SECONDS + 86400) },
    { postId: POST_ID, ownerId: OWNER, originalVisibility: "public", hiddenAt: ts(BASE_SECONDS + 172800) },
    {},
    { reviewResult: undefined, reviewedAt: undefined },
  ];
}

test("U5 後から書いた方が勝つ（3 件の並びを全部入れ替えても同じ答え。対照: 時刻を付け替えると答えも替わる）", () => {
  const entries = [
    reviewed("violation", ts(BASE_SECONDS)),
    reviewed("hold", ts(BASE_SECONDS + 60)),
    reviewed("no_violation", ts(BASE_SECONDS + 120)),
  ];
  for (const order of permutations(entries)) {
    assert.deepEqual(latestOf(order), settled("no_violation", BASE_SECONDS + 120));
  }
  // 対照: いちばん新しい時刻を violation に付け替えると、violation が勝つ
  const swapped = [
    reviewed("violation", ts(BASE_SECONDS + 120)),
    reviewed("hold", ts(BASE_SECONDS + 60)),
    reviewed("no_violation", ts(BASE_SECONDS)),
  ];
  for (const order of permutations(swapped)) {
    assert.deepEqual(latestOf(order), settled("violation", BASE_SECONDS + 120));
  }
  // 1 件だけの hold は、決まった結果（broken: false）
  assert.deepEqual(latestOf([reviewed("hold", ts(BASE_SECONDS))]), settled("hold", BASE_SECONDS));
});

test("U5 前後は秒 → ナノ秒の順に比べる（同じミリ秒の中でも 1 ナノ秒後が勝つ・秒が後なら、ナノ秒が小さくても勝つ）", () => {
  // 同じミリ秒（ナノ秒が 1 と 2）でも、後の方が勝つ（ミリ秒に丸めてから比べると、同じ時刻の食い違いになってしまう）
  for (const order of permutations([reviewed("violation", ts(BASE_SECONDS, 1)), reviewed("no_violation", ts(BASE_SECONDS, 2))])) {
    assert.deepEqual(latestOf(order), settled("no_violation", BASE_SECONDS, 2));
  }
  // 秒が後なら、ナノ秒が 0 でも勝つ
  for (const order of permutations([
    reviewed("violation", ts(BASE_SECONDS, 999999999)),
    reviewed("no_violation", ts(BASE_SECONDS + 1, 0)),
  ])) {
    assert.deepEqual(latestOf(order), settled("no_violation", BASE_SECONDS + 1, 0));
  }
  // ミリ秒は切り捨て（999999999 ナノ秒は 999 ミリ秒。msOf を使わずに書く）
  assert.deepEqual(latestOf([reviewed("violation", ts(BASE_SECONDS, 999999999))]), {
    result: "violation",
    reviewedAtMs: BASE_SECONDS * 1000 + 999,
    broken: false,
  });
});

test("U5 同じ時刻で結果が食い違う → hold・broken: true・その時刻（対照: 同じ結果なら、その結果で broken: false）", () => {
  // 別に作った、同じ秒とナノ秒の Timestamp（同じ物を 2 度使わない）
  for (const order of permutations([reviewed("violation", ts(BASE_SECONDS, 5)), reviewed("no_violation", ts(BASE_SECONDS, 5))])) {
    assert.deepEqual(latestOf(order), brokenAt(BASE_SECONDS, 5));
  }
  // 3 件のうち 2 件が同じで、1 件だけ違っても食い違い
  for (const order of permutations([
    reviewed("violation", ts(BASE_SECONDS, 5)),
    reviewed("violation", ts(BASE_SECONDS, 5)),
    reviewed("hold", ts(BASE_SECONDS, 5)),
  ])) {
    assert.deepEqual(latestOf(order), brokenAt(BASE_SECONDS, 5));
  }
  // 対照: 同じ時刻で同じ結果
  for (const result of ["no_violation", "violation", "hold"]) {
    assert.deepEqual(
      latestOf([reviewed(result, ts(BASE_SECONDS, 5)), reviewed(result, ts(BASE_SECONDS, 5))]),
      settled(result, BASE_SECONDS, 5),
      result
    );
  }
});

test("U5 古い時刻の食い違いは、それより新しい結果があれば答えに出ない（並びを入れ替えても）", () => {
  const entries = [
    reviewed("violation", ts(BASE_SECONDS)),
    reviewed("hold", ts(BASE_SECONDS)),
    reviewed("no_violation", ts(BASE_SECONDS + 60)),
  ];
  for (const order of permutations(entries)) {
    assert.deepEqual(latestOf(order), settled("no_violation", BASE_SECONDS + 60));
  }
});

test("U5 古い壊れた値と、それより新しい正しい結果 → hold・broken: true（壊れた要素が先頭でも末尾でも。対照: 壊れた 1 件を外す・直すと、新しい結果）", () => {
  const newer = reviewed("no_violation", ts(BASE_SECONDS + 3600));
  const olderBroken = [
    ["知らない結果", reviewed("approved", ts(BASE_SECONDS))],
    ["結果が null", reviewed(null, ts(BASE_SECONDS))],
    ["時刻だけ", { reviewedAt: ts(BASE_SECONDS) }],
  ];
  for (const [name, broken] of olderBroken) {
    assert.deepEqual(latestOf([broken, newer]), brokenAt(BASE_SECONDS + 3600), `先頭 ${name}`);
    assert.deepEqual(latestOf([newer, broken]), brokenAt(BASE_SECONDS + 3600), `末尾 ${name}`);
  }
  // 時刻の読めない壊れた値（どちらが古いか決められない物）も、新しい正しい結果があっても hold
  const untimedBroken = [
    ["結果だけ", { reviewResult: "violation" }],
    ["時刻が null", reviewed("violation", null)],
    ["時刻がふつうのオブジェクト", reviewed("violation", { seconds: BASE_SECONDS, nanoseconds: 0 })],
  ];
  for (const [name, broken] of untimedBroken) {
    assert.deepEqual(latestOf([broken, newer]), brokenAt(BASE_SECONDS + 3600), `先頭 ${name}`);
    assert.deepEqual(latestOf([newer, broken]), brokenAt(BASE_SECONDS + 3600), `末尾 ${name}`);
  }
  // 対照: 壊れた 1 件を外す
  assert.deepEqual(latestOf([newer]), settled("no_violation", BASE_SECONDS + 3600));
  // 対照: 古い方を正しい結果に直す（1 か所だけ）
  assert.deepEqual(latestOf([reviewed("violation", ts(BASE_SECONDS)), newer]), settled("no_violation", BASE_SECONDS + 3600));
  assert.deepEqual(latestOf([newer, reviewed("violation", ts(BASE_SECONDS))]), settled("no_violation", BASE_SECONDS + 3600));
});

test("U5 壊れた値の各種 → hold・broken: true（片方だけ・null・知らない結果・読めない時刻。対照: 1 か所だけ直すと、その結果で broken: false）", () => {
  const at = () => ts(BASE_SECONDS, 7);
  const atMs = msOf(BASE_SECONDS, 7);
  /** [名前, 壊れた要素, 壊れたときの reviewedAtMs]。どれも 1 か所だけ直すと reviewed("violation", at()) になる。 */
  const cases = [
    ["結果だけ（時刻の欄が無い）", { reviewResult: "violation" }, null],
    ["時刻だけ（結果の欄が無い）", { reviewedAt: at() }, atMs],
    ["結果が値として undefined・時刻あり", reviewed(undefined, at()), atMs],
    ["時刻が値として undefined・結果あり", reviewed("violation", undefined), null],
    ["結果が null", reviewed(null, at()), atMs],
    ["時刻が null", reviewed("violation", null), null],
  ];
  for (const bad of ["Violation", "VIOLATION", "violation ", " hold", "no-violation", "pending", "", 0, 1, true, ["violation"], { result: "violation" }]) {
    cases.push([`知らない結果 ${JSON.stringify(bad)}`, reviewed(bad, at()), atMs]);
  }
  for (const [name, value] of unreadableTimes()) {
    cases.push([`読めない時刻（${name}）`, reviewed("violation", value), null]);
  }
  for (const [name, broken, brokenMs] of cases) {
    assert.deepEqual(latestOf([broken]), { result: "hold", reviewedAtMs: brokenMs, broken: true }, name);
  }
  // 対照: 1 か所だけ直した要素
  assert.deepEqual(latestOf([reviewed("violation", at())]), settled("violation", BASE_SECONDS, 7));
});

test("U5 null は「無い」でなく壊れた値（両方 null → hold。対照: 両方の欄が無い・両方 undefined → 数えない）", () => {
  assert.deepEqual(latestOf([reviewed(null, null)]), BROKEN_NO_TIME);
  assert.deepEqual(latestOf([{}]), NOT_YET);
  assert.deepEqual(latestOf([reviewed(undefined, undefined)]), NOT_YET);
  // 正しい結果と並んでいても
  const valid = reviewed("violation", ts(BASE_SECONDS));
  assert.deepEqual(latestOf([valid, reviewed(null, null)]), brokenAt(BASE_SECONDS));
  assert.deepEqual(latestOf([reviewed(null, null), valid]), brokenAt(BASE_SECONDS));
  assert.deepEqual(latestOf([valid, {}]), settled("violation", BASE_SECONDS));
  assert.deepEqual(latestOf([{}, valid]), settled("violation", BASE_SECONDS));
});

test("U5 手作りの Timestamp は、範囲の中なら本物と同じに読む（範囲外を断る試験の前提。範囲の端: 999999999 は読める・1e9 と -1 は読めない）", () => {
  const { Timestamp } = loadFirestoreTypes();
  // 前提: 本物の Timestamp は、範囲外のナノ秒をコンストラクタで断る（だから範囲外は手作りで作る）
  assert.throws(() => new Timestamp(BASE_SECONDS, 1000000000));
  assert.throws(() => new Timestamp(BASE_SECONDS, -1));
  for (const nanos of [0, 1, 999999, 1000000, 999999999]) {
    const real = latestOf([reviewed("violation", ts(BASE_SECONDS, nanos))]);
    assert.deepEqual(real, settled("violation", BASE_SECONDS, nanos), String(nanos));
    assert.deepEqual(latestOf([reviewed("violation", new HandmadeTimestamp(BASE_SECONDS, nanos))]), real, String(nanos));
  }
  assert.deepEqual(latestOf([reviewed("violation", new HandmadeTimestamp(BASE_SECONDS, 1000000000))]), BROKEN_NO_TIME);
  assert.deepEqual(latestOf([reviewed("violation", new HandmadeTimestamp(BASE_SECONDS, -1))]), BROKEN_NO_TIME);
});

test("U5 まだ無い → result: null・reviewedAtMs: null・broken: false（空の配列・どれも 2 欄が無い。対照: 1 件に結果を書けばその結果）", () => {
  assert.deepEqual(latestOf([]), NOT_YET);
  assert.deepEqual(latestOf(uncountedEntries()), NOT_YET);
  assert.deepEqual(
    latestOf([...uncountedEntries(), reviewed("no_violation", ts(BASE_SECONDS))]),
    settled("no_violation", BASE_SECONDS)
  );
});

test("U5 数えない要素が混ざっても答えが変わらない（決まった結果・同じ時刻の食い違い・壊れた値のどれでも、先頭・間・末尾で）", () => {
  const bases = [
    [[reviewed("violation", ts(BASE_SECONDS)), reviewed("no_violation", ts(BASE_SECONDS + 60))], settled("no_violation", BASE_SECONDS + 60)],
    [[reviewed("violation", ts(BASE_SECONDS + 60)), reviewed("hold", ts(BASE_SECONDS + 60))], brokenAt(BASE_SECONDS + 60)],
    [[reviewed("approved", ts(BASE_SECONDS)), reviewed("no_violation", ts(BASE_SECONDS + 60))], brokenAt(BASE_SECONDS + 60)],
  ];
  for (const [base, expected] of bases) {
    assert.deepEqual(latestOf(base), expected, "混ぜる前");
    assert.deepEqual(latestOf([...uncountedEntries(), ...base]), expected, "先頭");
    assert.deepEqual(latestOf([base[0], ...uncountedEntries(), base[1]]), expected, "間");
    assert.deepEqual(latestOf([...base, ...uncountedEntries()]), expected, "末尾");
  }
});

test("U5 壊れたときの reviewedAtMs は、読めた時刻のうち最も新しいもの（壊れた要素の読めた時刻も入れる。1 つも無ければ null）", () => {
  // 知らない結果（時刻は読める）の方が新しい → その時刻
  for (const order of permutations([reviewed("violation", ts(BASE_SECONDS)), reviewed("approved", ts(BASE_SECONDS + 60))])) {
    assert.deepEqual(latestOf(order), brokenAt(BASE_SECONDS + 60));
  }
  // 正しい結果の方が新しい → 正しい結果の時刻
  for (const order of permutations([reviewed("violation", ts(BASE_SECONDS + 60)), reviewed("approved", ts(BASE_SECONDS))])) {
    assert.deepEqual(latestOf(order), brokenAt(BASE_SECONDS + 60));
  }
  // 壊れた要素どうしで、読める時刻は 1 つだけ → その時刻
  for (const order of permutations([reviewed("violation", null), reviewed(null, ts(BASE_SECONDS, 3))])) {
    assert.deepEqual(latestOf(order), brokenAt(BASE_SECONDS, 3));
  }
  // 読めた時刻が 1 つも無い → null
  assert.deepEqual(latestOf([reviewed("violation", String(BASE_SECONDS)), { reviewResult: "hold" }]), BROKEN_NO_TIME);
});

test("U5 引数: 入力・reports・要素・要素の data・控えの形が違えば、固定の文言の TypeError（対照: 正しい形なら投げない）", () => {
  const valid = writtenLater(reviewed("violation", ts(BASE_SECONDS)));
  // 入力そのもの（配列・null・オブジェクトでない値。旧の「配列を渡す」形も断る）
  for (const bad of [undefined, null, [], [valid], "violation", 1, true]) {
    assert.throws(() => latestResult(bad), isFixedTypeError, String(bad));
  }
  // reports が配列でない
  for (const bad of [undefined, null, {}, { 0: valid, length: 1 }, "violation", 1, true]) {
    assert.throws(() => latestResult({ reports: bad, record: null }), isFixedTypeError, String(bad));
  }
  // 要素が配列でないオブジェクトでない・要素の data が配列でないオブジェクトでない
  const hole = [];
  hole[1] = valid;
  const badLists = [[null], [undefined], ["violation"], [1], [true], [[valid]], hole, [valid, null]];
  for (const data of [undefined, null, "x", 1, [reviewed("violation", ts(BASE_SECONDS))]]) {
    badLists.push([reportOf(data, ts(BASE_SECONDS - 600), ts(BASE_SECONDS - 599))]);
  }
  for (const badList of badLists) {
    assert.throws(() => latestResult({ reports: badList, record: null }), isFixedTypeError);
  }
  // 控えが null でも配列でないオブジェクトでもない（欄が無い＝undefined も断る）
  for (const bad of [undefined, "x", 1, true, [reviewed("violation", ts(BASE_SECONDS))]]) {
    assert.throws(() => latestResult({ reports: [], record: bad }), isFixedTypeError, String(bad));
  }
  assert.throws(() => latestResult({ reports: [] }), isFixedTypeError);
  // 対照: 同じ形で、正しい値にする
  assert.deepEqual(latestWith([], null), NOT_YET);
  assert.deepEqual(latestWith([writtenLater({})], null), NOT_YET);
  assert.deepEqual(latestWith([valid], null), settled("violation", BASE_SECONDS));
  assert.deepEqual(latestWith([valid, writtenLater({})], {}), settled("violation", BASE_SECONDS));
});

test("U5 通報は、作った後に書かれた 2 項目だけを数える（作成と更新が同じ・更新が前・どちらかが読めない → 数えない。対照: 更新が 1 ナノ秒後なら数える）", () => {
  const created = () => ts(BASE_SECONDS, 500);
  /** 2 項目の各種。数えないときは、どれも「まだ無い」 */
  const values = [
    ["violation", reviewed("violation", ts(BASE_SECONDS + 60))],
    ["no_violation", reviewed("no_violation", ts(BASE_SECONDS + 60))],
    ["hold", reviewed("hold", ts(BASE_SECONDS + 60))],
    ["知らない結果", reviewed("ok", ts(BASE_SECONDS + 60))],
    ["結果だけ", { reviewResult: "violation" }],
    ["時刻だけ", { reviewedAt: ts(BASE_SECONDS + 60) }],
    ["両方 null", reviewed(null, null)],
  ];
  /** [名前, 作成時刻, 更新時刻]。どれも数えない */
  const notLater = [
    ["同じ時刻", created(), created()],
    ["更新が 1 ナノ秒前", created(), ts(BASE_SECONDS, 499)],
    ["更新が 1 秒前（ナノ秒は大きい）", created(), ts(BASE_SECONDS - 1, 999999999)],
    ["更新の欄が無い", created(), undefined],
    ["作成の欄が無い", undefined, ts(BASE_SECONDS + 1)],
  ];
  for (const [name, value] of unreadableTimes()) {
    notLater.push([`更新が読めない（${name}）`, created(), value]);
    notLater.push([`作成が読めない（${name}）`, value, ts(BASE_SECONDS + 1)]);
  }
  for (const [valueName, data] of values) {
    for (const [timeName, createTime, updateTime] of notLater) {
      assert.deepEqual(latestWith([reportOf(data, createTime, updateTime)], null), NOT_YET, `${valueName}・${timeName}`);
    }
  }
  // 対照: 更新が 1 ナノ秒後（同じ秒）・秒が後（ナノ秒は小さい）なら数える
  for (const updateTime of [ts(BASE_SECONDS, 501), ts(BASE_SECONDS + 1, 0)]) {
    assert.deepEqual(
      latestWith([reportOf(reviewed("violation", ts(BASE_SECONDS + 60)), created(), updateTime)], null),
      settled("violation", BASE_SECONDS + 60)
    );
    assert.deepEqual(latestWith([reportOf(reviewed("ok", ts(BASE_SECONDS + 60)), created(), updateTime)], null), brokenAt(BASE_SECONDS + 60));
    assert.deepEqual(latestWith([reportOf({ reviewResult: "violation" }, created(), updateTime)], null), BROKEN_NO_TIME);
  }
});

test("U5 数えない通報の 2 項目は答えに出ない（数える通報・控えと並べても。並びを入れ替えても）", () => {
  const counted = writtenLater(reviewed("violation", ts(BASE_SECONDS)));
  const asCreated = (data) => reportOf(data, ts(BASE_SECONDS + 7200), ts(BASE_SECONDS + 7200));
  const notCounted = [
    asCreated(reviewed("no_violation", ts(BASE_SECONDS + 3600))),
    asCreated(reviewed("hold", ts(BASE_SECONDS))),
    asCreated(reviewed("ok", ts(BASE_SECONDS + 3600))),
    asCreated({ reviewResult: "no_violation" }),
  ];
  for (const other of notCounted) {
    for (const order of permutations([counted, other])) {
      assert.deepEqual(latestWith(order, null), settled("violation", BASE_SECONDS));
    }
    // 控えの結果と並べても
    assert.deepEqual(latestWith([other], reviewed("violation", ts(BASE_SECONDS))), settled("violation", BASE_SECONDS));
  }
  // 対照: 同じ 2 項目を、作った後に書いた通報にすると答えに出る
  for (const order of permutations([counted, writtenLater(reviewed("no_violation", ts(BASE_SECONDS + 3600)))])) {
    assert.deepEqual(latestWith(order, null), settled("no_violation", BASE_SECONDS + 3600));
  }
});

test("U5 控えは時刻を見ずに数える（通報との間でも後から書いた方が勝つ・同じ時刻で食い違えば hold・壊れていれば hold。控えの 2 欄が無ければ数えない）", () => {
  const report = (result, seconds) => writtenLater(reviewed(result, ts(BASE_SECONDS + seconds)));
  // 控えだけ
  assert.deepEqual(latestWith([], reviewed("violation", ts(BASE_SECONDS))), settled("violation", BASE_SECONDS));
  assert.deepEqual(latestWith([], { postId: POST_ID, ownerId: OWNER, hiddenAt: ts(BASE_SECONDS + 999) }), NOT_YET);
  // 控えが新しい → 控え／通報が新しい → 通報
  assert.deepEqual(latestWith([report("violation", 0)], reviewed("no_violation", ts(BASE_SECONDS + 60))), settled("no_violation", BASE_SECONDS + 60));
  assert.deepEqual(latestWith([report("violation", 60)], reviewed("no_violation", ts(BASE_SECONDS))), settled("violation", BASE_SECONDS + 60));
  // 同じ時刻で食い違う → hold（対照: 同じ結果なら、その結果）
  assert.deepEqual(latestWith([report("violation", 60)], reviewed("hold", ts(BASE_SECONDS + 60))), brokenAt(BASE_SECONDS + 60));
  assert.deepEqual(latestWith([report("hold", 60)], reviewed("hold", ts(BASE_SECONDS + 60))), settled("hold", BASE_SECONDS + 60));
  // 控えが壊れている → hold（通報の結果が新しくても）
  assert.deepEqual(latestWith([report("violation", 60)], reviewed("ok", ts(BASE_SECONDS))), brokenAt(BASE_SECONDS + 60));
  assert.deepEqual(latestWith([report("violation", 60)], { reviewResult: "violation" }), brokenAt(BASE_SECONDS + 60));
});

// MARK: - U6: 24 時間の期限（作業 2.3）

/**
 * 通報 1 件（ReportSnap: deadlineOf・latestResult の要素の形）。updateTime を渡さなければ、作ったまま
 * （作成時刻と同じ＝作った後に書かれていない）。
 */
function reportOf(data, createTime, updateTime = createTime) {
  return { data, createTime, updateTime };
}

/** 結果の無い通報の中身の作り物（受け付けた時刻だけ変える）。 */
function openReport(createdAt) {
  return { postId: POST_ID, reason: "aaaa", reporterId: OTHER, reportedUserId: OWNER, createdAt };
}

/** 期限を取る。投げたら AssertionError にする（時刻の形では投げないことも一緒に見るため）。 */
function deadlineFor(reports) {
  let answer;
  assert.doesNotThrow(() => {
    answer = deadlineOf(reports);
  });
  return answer;
}

/** 期待する期限（部品と別に書く: 受け付けた時刻のミリ秒 ＋ 24 時間）。 */
function deadlineAt(seconds, nanoseconds = 0) {
  return msOf(seconds, nanoseconds) + DAY_MS;
}

test("U6 結果の無い通報のうち、いちばん早い期限（結果のある、もっと早い通報は無視。並びを入れ替えても。対照: その結果を外すと、その期限）", () => {
  const reviewedEarliest = reportOf(
    { ...openReport(ts(BASE_SECONDS)), reviewResult: "violation", reviewedAt: ts(BASE_SECONDS + 600) },
    ts(BASE_SECONDS),
    ts(BASE_SECONDS + 600)
  );
  const openA = reportOf(openReport(ts(BASE_SECONDS + 3600)), ts(BASE_SECONDS + 3600));
  const openB = reportOf(openReport(ts(BASE_SECONDS + 7200)), ts(BASE_SECONDS + 7200));
  for (const order of permutations([reviewedEarliest, openA, openB])) {
    assert.equal(deadlineFor(order), deadlineAt(BASE_SECONDS + 3600));
  }
  // 対照: いちばん早い通報の結果を外す
  const reopened = reportOf(openReport(ts(BASE_SECONDS)), ts(BASE_SECONDS));
  for (const order of permutations([reopened, openA, openB])) {
    assert.equal(deadlineFor(order), deadlineAt(BASE_SECONDS));
  }
});

test("U6 期限は受け付けた時刻 ＋ 24 時間（ナノ秒はミリ秒へ切り捨て）", () => {
  // msOf を使わずに書く
  assert.equal(deadlineFor([reportOf(openReport(undefined), ts(BASE_SECONDS))]), BASE_SECONDS * 1000 + 86400000);
  assert.equal(deadlineFor([reportOf(openReport(undefined), ts(BASE_SECONDS, 1999999))]), BASE_SECONDS * 1000 + 1 + 86400000);
  assert.equal(deadlineFor([reportOf(openReport(undefined), ts(BASE_SECONDS, 999999999))]), BASE_SECONDS * 1000 + 999 + 86400000);
});

test("U6 過ぎた期限も、そのまま返す（今の時刻と比べない）", () => {
  const deadline = deadlineFor([reportOf(openReport(ts(BASE_SECONDS)), ts(BASE_SECONDS))]);
  assert.equal(deadline, deadlineAt(BASE_SECONDS));
  // 前提: この期限は、もう過ぎている
  assert.ok(deadline < Date.now());
});

test("U6 受け付けた時刻は createTime だけ（createdAt は見ない）", () => {
  const anyCreatedAt = [
    ["欄が無い", withoutField(openReport(null), "createdAt")],
    ["値が undefined", openReport(undefined)],
    ...unreadableTimes().map(([name, value]) => [name, openReport(value)]),
    ["createTime より早い", openReport(ts(BASE_SECONDS + 60))],
    ["createTime より遅い", openReport(ts(BASE_SECONDS + 180))],
    ["createTime と同じ", openReport(ts(BASE_SECONDS + 120))],
  ];
  for (const [name, data] of anyCreatedAt) {
    assert.equal(deadlineFor([reportOf(data, ts(BASE_SECONDS + 120))]), deadlineAt(BASE_SECONDS + 120), name);
  }
});

test("U6 createTime が読めなければ、投げずに 0（欄が無い・undefined・null・壊れた値。createdAt が読めても。対照: createTime が読めればそれ）", () => {
  const badCreatedAt = [
    withoutField(openReport(null), "createdAt"),
    openReport(null),
    openReport({ seconds: BASE_SECONDS, nanoseconds: 0 }),
    openReport(ts(BASE_SECONDS + 60)),
  ];
  for (const data of badCreatedAt) {
    for (const [name, createTime] of [["undefined", undefined], ...unreadableTimes()]) {
      assert.equal(deadlineFor([reportOf(data, createTime)]), 0, name);
    }
    // createTime の欄が無い要素
    assert.equal(deadlineFor([{ data }]), 0);
    // 対照: createTime が読める
    assert.equal(deadlineFor([reportOf(data, ts(BASE_SECONDS))]), deadlineAt(BASE_SECONDS));
  }
  // 0 は、ほかの通報の期限より早い（並びを入れ替えても 0）
  for (const order of permutations([reportOf(openReport(ts(BASE_SECONDS)), ts(BASE_SECONDS)), reportOf(openReport(null), null)])) {
    assert.equal(deadlineFor(order), 0);
  }
});

test("U6 全部の通報に結果がある → null（対照: 1 件の結果を外すと、その期限）", () => {
  const done = (seconds, result) =>
    reportOf({ ...openReport(ts(seconds)), reviewResult: result, reviewedAt: ts(seconds + 60) }, ts(seconds), ts(seconds + 60));
  assert.equal(deadlineFor([done(BASE_SECONDS, "violation"), done(BASE_SECONDS + 60, "no_violation"), done(BASE_SECONDS + 120, "hold")]), null);
  assert.equal(
    deadlineFor([
      done(BASE_SECONDS, "violation"),
      reportOf(openReport(ts(BASE_SECONDS + 60)), ts(BASE_SECONDS + 60)),
      done(BASE_SECONDS + 120, "hold"),
    ]),
    deadlineAt(BASE_SECONDS + 60)
  );
});

test("U6 空の配列 → null（対照: 結果の無い通報が 1 件あれば、その期限）", () => {
  assert.equal(deadlineFor([]), null);
  assert.equal(deadlineFor([reportOf(openReport(ts(BASE_SECONDS)), ts(BASE_SECONDS))]), deadlineAt(BASE_SECONDS));
});

test("U6 壊れた結果の通報は、結果の無い側に数える（片方だけ・null・知らない結果・読めない時刻。対照: 正しい結果なら数えない）", () => {
  const later = reportOf(openReport(ts(BASE_SECONDS + 3600)), ts(BASE_SECONDS + 3600));
  // 作った後に書かれた通報にする（数え方の決まりでなく、値の形で数えないことを見るため）
  const withReview = (review) => reportOf({ ...openReport(ts(BASE_SECONDS)), ...review }, ts(BASE_SECONDS), ts(BASE_SECONDS + 60));
  const brokenReviews = [
    ["結果だけ", { reviewResult: "violation" }],
    ["時刻だけ", { reviewedAt: ts(BASE_SECONDS + 60) }],
    ["結果が null", { reviewResult: null, reviewedAt: ts(BASE_SECONDS + 60) }],
    ["時刻が null", { reviewResult: "violation", reviewedAt: null }],
    ["知らない結果", { reviewResult: "Violation", reviewedAt: ts(BASE_SECONDS + 60) }],
    ["読めない時刻（ふつうのオブジェクト）", { reviewResult: "violation", reviewedAt: { seconds: BASE_SECONDS + 60, nanoseconds: 0 } }],
    ["読めない時刻（範囲外のナノ秒）", { reviewResult: "violation", reviewedAt: new HandmadeTimestamp(BASE_SECONDS + 60, 1000000000) }],
    ["読めない時刻（文字列）", { reviewResult: "violation", reviewedAt: String(BASE_SECONDS + 60) }],
  ];
  for (const [name, review] of brokenReviews) {
    for (const order of permutations([withReview(review), later])) {
      assert.equal(deadlineFor(order), deadlineAt(BASE_SECONDS), name);
    }
  }
  // 対照: 正しい結果（3 種類）なら数えない
  for (const result of ["no_violation", "violation", "hold"]) {
    assert.equal(
      deadlineFor([withReview({ reviewResult: result, reviewedAt: ts(BASE_SECONDS + 60) }), later]),
      deadlineAt(BASE_SECONDS + 3600),
      result
    );
  }
});

test("U6 receivedTimeOf: createTime の秒とナノ秒を返す（createdAt は見ない）。読めなければ null。形が違えば固定の文言の TypeError", () => {
  assert.deepEqual(receivedTimeOf(reportOf(openReport(ts(BASE_SECONDS + 60)), ts(BASE_SECONDS, 7))), { seconds: BASE_SECONDS, nanoseconds: 7 });
  assert.deepEqual(receivedTimeOf(reportOf(openReport(undefined), ts(BASE_SECONDS, 7))), { seconds: BASE_SECONDS, nanoseconds: 7 });
  for (const [name, value] of [["undefined", undefined], ...unreadableTimes()]) {
    assert.equal(receivedTimeOf(reportOf(openReport(ts(BASE_SECONDS)), value)), null, name);
  }
  assert.equal(receivedTimeOf({ data: openReport(ts(BASE_SECONDS)) }), null);
  for (const bad of [undefined, null, "x", 1, [reportOf(openReport(ts(BASE_SECONDS)), ts(BASE_SECONDS))]]) {
    assert.throws(() => receivedTimeOf(bad), isFixedTypeError, String(bad));
  }
});

test("U6 作った後に書かれていない結果は、結果の無い側に数える（作成と更新が同じ・更新が前・更新が読めない。対照: 更新が後なら数えない）", () => {
  const later = reportOf(openReport(ts(BASE_SECONDS + 3600)), ts(BASE_SECONDS + 3600));
  const data = { ...openReport(ts(BASE_SECONDS)), reviewResult: "no_violation", reviewedAt: ts(BASE_SECONDS + 60) };
  const notWrittenLater = [
    ["同じ時刻", ts(BASE_SECONDS)],
    ["更新が前", ts(BASE_SECONDS - 1)],
    ["更新の欄が無い", undefined],
    ...unreadableTimes(),
  ];
  for (const [name, updateTime] of notWrittenLater) {
    for (const order of permutations([reportOf(data, ts(BASE_SECONDS), updateTime), later])) {
      assert.equal(deadlineFor(order), deadlineAt(BASE_SECONDS), name);
    }
  }
  // 対照: 更新が 1 ナノ秒後なら、結果のある通報として数えない
  for (const order of permutations([reportOf(data, ts(BASE_SECONDS), ts(BASE_SECONDS, 1)), later])) {
    assert.equal(deadlineFor(order), deadlineAt(BASE_SECONDS + 3600));
  }
});

test("U6 引数: reports が配列でない・要素か data が配列でないオブジェクトでなければ、固定の文言の TypeError（対照: 時刻の形では投げない）", () => {
  const valid = reportOf(openReport(ts(BASE_SECONDS)), ts(BASE_SECONDS));
  for (const bad of [undefined, null, {}, { 0: valid, length: 1 }, "x", 1]) {
    assert.throws(() => deadlineOf(bad), isFixedTypeError, String(bad));
  }
  const hole = [];
  hole[1] = valid;
  for (const badList of [[null], [undefined], ["x"], [[valid]], hole, [valid, null]]) {
    assert.throws(() => deadlineOf(badList), isFixedTypeError);
  }
  for (const badData of [undefined, null, [], [openReport(ts(BASE_SECONDS))], "x", 0]) {
    assert.throws(() => deadlineOf([reportOf(badData, ts(BASE_SECONDS))]), isFixedTypeError, String(badData));
  }
  assert.throws(() => deadlineOf([{ createTime: ts(BASE_SECONDS) }]), isFixedTypeError);
  // 対照: data が配列でないオブジェクトなら、時刻がどんな形でも投げない
  assert.equal(deadlineFor([reportOf({}, undefined)]), 0);
  assert.equal(deadlineFor([{ data: {} }]), 0);
  assert.equal(deadlineFor([reportOf({}, ts(BASE_SECONDS))]), deadlineAt(BASE_SECONDS));
  assert.equal(deadlineFor([valid]), deadlineAt(BASE_SECONDS));
});

// MARK: - U19 の部品: 作った後に書き換えられたか（作業 7.2・pending の「作った後に書き換えられた通報」の件数）

test("U19 writtenAfterCreation: 更新時刻が作成時刻より後のときだけ true（同じ・前・どちらかが読めない → false。対照: 1 ナノ秒後・秒が後なら true）", () => {
  const created = () => ts(BASE_SECONDS, 500);
  // 中身は見ない（結果の 2 項目があっても無くても同じ答え）
  const contents = [{}, reviewed("violation", ts(BASE_SECONDS + 60)), { postId: POST_ID, reason: "spam" }];
  /** [名前, 作成時刻, 更新時刻]。どれも false */
  const notLater = [
    ["同じ時刻", created(), created()],
    ["更新が 1 ナノ秒前", created(), ts(BASE_SECONDS, 499)],
    ["更新が 1 秒前（ナノ秒は大きい）", created(), ts(BASE_SECONDS - 1, 999999999)],
    ["更新の欄が無い", created(), undefined],
    ["作成の欄が無い", undefined, ts(BASE_SECONDS + 1)],
  ];
  for (const [name, value] of unreadableTimes()) {
    notLater.push([`更新が読めない（${name}）`, created(), value]);
    notLater.push([`作成が読めない（${name}）`, value, ts(BASE_SECONDS + 1)]);
  }
  for (const data of contents) {
    for (const [name, createTime, updateTime] of notLater) {
      assert.equal(writtenAfterCreation(reportOf(data, createTime, updateTime)), false, name);
    }
    // 対照: 更新が 1 ナノ秒後（同じ秒）・秒が後（ナノ秒は小さい）なら true
    assert.equal(writtenAfterCreation(reportOf(data, created(), ts(BASE_SECONDS, 501))), true);
    assert.equal(writtenAfterCreation(reportOf(data, created(), ts(BASE_SECONDS + 1, 0))), true);
  }
});

test("U19 writtenAfterCreation: 今の結果に数える通報と、いつも同じ答え（結果の数え方と食い違わない）", () => {
  const data = reviewed("violation", ts(BASE_SECONDS + 60));
  const cases = [
    [ts(BASE_SECONDS), ts(BASE_SECONDS)],
    [ts(BASE_SECONDS), ts(BASE_SECONDS, 1)],
    [ts(BASE_SECONDS, 1), ts(BASE_SECONDS)],
    [ts(BASE_SECONDS), undefined],
    [undefined, ts(BASE_SECONDS)],
    [ts(BASE_SECONDS), ts(BASE_SECONDS + 3600)],
  ];
  for (const [createTime, updateTime] of cases) {
    const report = reportOf(data, createTime, updateTime);
    const counted = latestWith([report], null).result !== null;
    assert.equal(writtenAfterCreation(report), counted, `${String(createTime)}・${String(updateTime)}`);
  }
});

test("U19 writtenAfterCreation: 引数が配列でないオブジェクトでなければ、固定の文言の TypeError（対照: data が無くても時刻だけで答える）", () => {
  for (const bad of [undefined, null, "x", 1, [reportOf({}, ts(BASE_SECONDS), ts(BASE_SECONDS + 1))]]) {
    assert.throws(() => writtenAfterCreation(bad), isFixedTypeError, String(bad));
  }
  assert.equal(writtenAfterCreation({ createTime: ts(BASE_SECONDS), updateTime: ts(BASE_SECONDS + 1) }), true);
  assert.equal(writtenAfterCreation({}), false);
});

// MARK: - U7: 合言葉（作業 2.3）

/** 合言葉の対象の写真の作り物（置き場所と世代だけ）。 */
function target(storagePath, generation) {
  return { path: storagePath, generation };
}

/** よく使う対象の写真（呼ぶたびに作る）。 */
function sampleObjects() {
  return [
    target(current("posts", "public", "sky-1.jpg"), "1"),
    target(current("thumbnails", "public", "small-1.jpg"), "2"),
    target(current("originals", "public", "full-1.jpg"), "3"),
  ];
}

/** よく使う指紋の作り物（呼ぶたびに作る）。 */
function sampleHashes() {
  return { caption: HASH_A, userId: HASH_B, images: HASH_A };
}

/** 合言葉を取る。投げたら AssertionError にする。 */
function wordOf(purpose, objects, fieldHashes) {
  let word;
  assert.doesNotThrow(() => {
    word = confirmWord(purpose, { objects, fieldHashes });
  });
  return word;
}

/**
 * 合言葉の作り方を、部品と別に書いたもの。並べ替えた後の [置き場所, 世代] と [キー, 指紋] を受け取り、
 * [用途, 写真, 指紋] の JSON の sha256 の 16 進の頭 8 桁を返す（値は直に書かず、ここで作る）。
 */
function expectedWord(purpose, sortedPairs, sortedEntries) {
  const text = JSON.stringify([purpose, sortedPairs, sortedEntries]);
  return createHash("sha256").update(text, "utf8").digest("hex").slice(0, 8);
}

/** 合言葉の形（16 進の小文字 8 桁）。 */
const WORD_SHAPE = /^[0-9a-f]{8}$/;

test("U7 形: 16 進の小文字 8 桁（delete・accept、fieldHashes が null・{}・指紋あり、写真が 0 枚でも）", () => {
  for (const purpose of ["delete", "accept"]) {
    for (const fieldHashes of [null, {}, sampleHashes()]) {
      for (const objects of [[], sampleObjects()]) {
        assert.match(wordOf(purpose, objects, fieldHashes), WORD_SHAPE);
      }
    }
  }
});

test("U7 同じ対象なら同じ（別に作った、同じ中身の引数でも）", () => {
  assert.equal(wordOf("delete", sampleObjects(), sampleHashes()), wordOf("delete", sampleObjects(), sampleHashes()));
  assert.equal(wordOf("accept", sampleObjects(), null), wordOf("accept", sampleObjects(), null));
  assert.equal(wordOf("delete", [], {}), wordOf("delete", [], {}));
});

test("U7 世代が 1 つ違えば違う（どの写真の世代でも。対照: 同じ世代なら同じ）", () => {
  const base = wordOf("delete", sampleObjects(), sampleHashes());
  for (let index = 0; index < 3; index += 1) {
    const changed = sampleObjects();
    changed[index] = target(changed[index].path, String(Number(changed[index].generation) + 1));
    assert.notEqual(wordOf("delete", changed, sampleHashes()), base, String(index));
  }
  assert.equal(wordOf("delete", sampleObjects(), sampleHashes()), base);
});

test("U7 置き場所が違えば違う（ファイル名・公開範囲・持ち主・形・運営だけの場所。対照: 同じ置き場所なら同じ）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const base = wordOf("delete", [target(p1, "1")], null);
  const others = [
    current("posts", "public", "sky-2.jpg"),
    current("posts", "followers", "sky-1.jpg"),
    current("posts", "public", "sky-1.jpg", OTHER),
    legacy("posts", "sky-1.jpg"),
    `moderation/${OWNER}/${POST_ID}/posts/public/sky-1.jpg`,
  ];
  others.forEach((other, i) => {
    assert.notEqual(wordOf("delete", [target(other, "1")], null), base, `置き場所 ${i}`);
  });
  // 写真が 1 枚増えても違う
  assert.notEqual(wordOf("delete", [target(p1, "1"), target(current("posts", "public", "sky-2.jpg"), "1")], null), base);
  // 対照: 同じ置き場所
  assert.equal(wordOf("delete", [target(current("posts", "public", "sky-1.jpg"), "1")], null), base);
});

test("U7 いいねの数だけ違う 2 つの文書から作った指紋なら同じ（対照: キャプションだけ違う 2 つの文書なら違う）", () => {
  // 同じ指紋を 2 回渡すと、作りによらず緑になるので、違う文書 2 つから指紋を作る
  const before = samplePost();
  const liked = { ...samplePost(), likesCount: before.likesCount + 1 };
  assert.notEqual(liked.likesCount, before.likesCount); // 前提: 文書は違う
  const recaptioned = { ...samplePost(), caption: "雲" };
  assert.notEqual(recaptioned.caption, before.caption); // 前提: 文書は違う
  for (const purpose of ["delete", "accept"]) {
    assert.equal(
      wordOf(purpose, sampleObjects(), fingerprintFields(liked)),
      wordOf(purpose, sampleObjects(), fingerprintFields(before)),
      purpose
    );
    assert.notEqual(
      wordOf(purpose, sampleObjects(), fingerprintFields(recaptioned)),
      wordOf(purpose, sampleObjects(), fingerprintFields(before)),
      purpose
    );
  }
});

test("U7 delete 用と accept 用は違う（同じ対象でも。対照: 同じ用途なら同じ）", () => {
  for (const fieldHashes of [null, {}, sampleHashes()]) {
    for (const objects of [[], sampleObjects()]) {
      assert.notEqual(wordOf("delete", objects, fieldHashes), wordOf("accept", objects, fieldHashes));
      assert.equal(wordOf("accept", objects, fieldHashes), wordOf("accept", objects, fieldHashes));
      assert.equal(wordOf("delete", objects, fieldHashes), wordOf("delete", objects, fieldHashes));
    }
  }
});

test("U7 objects の並びと fieldHashes の入れた順が違っても同じ（同じ置き場所で世代だけ違う 2 つの並びも。対照: 指紋の値を入れ替えると違う）", () => {
  const base = wordOf("delete", sampleObjects(), sampleHashes());
  for (const order of permutations(sampleObjects())) {
    assert.equal(wordOf("delete", order, sampleHashes()), base);
  }
  assert.equal(wordOf("delete", sampleObjects(), { images: HASH_A, userId: HASH_B, caption: HASH_A }), base);
  assert.equal(wordOf("delete", sampleObjects(), { userId: HASH_B, images: HASH_A, caption: HASH_A }), base);
  // 同じ置き場所で世代だけ違う 2 つ（置き場所が同じでも、世代で並びが決まる）
  const p1 = current("posts", "public", "sky-1.jpg");
  assert.equal(wordOf("delete", [target(p1, "1"), target(p1, "2")], null), wordOf("delete", [target(p1, "2"), target(p1, "1")], null));
  // 対照: 指紋の値を入れ替える（キーと値の組が変わる）と違う
  assert.notEqual(wordOf("delete", sampleObjects(), { caption: HASH_B, userId: HASH_A, images: HASH_A }), base);
});

test("U7 fieldHashes が null（文書が無い）と {}（項目の無い文書）で違う（対照: null どうし・{} どうしは同じ）", () => {
  for (const purpose of ["delete", "accept"]) {
    for (const objects of [[], sampleObjects()]) {
      assert.notEqual(wordOf(purpose, objects, null), wordOf(purpose, objects, {}));
      assert.equal(wordOf(purpose, objects, null), wordOf(purpose, objects, null));
      assert.equal(wordOf(purpose, objects, {}), wordOf(purpose, objects, {}));
    }
  }
});

test("U7 写真は置き場所と世代だけを見る（PhotoObject をそのまま渡せる。大きさや属性が違っても同じ。対照: 世代が違えば違う）", () => {
  // originalObject は U4 の作り物（path・generation・size・crc32c・md5Hash・headers・custom）
  const photoObject = originalObject();
  const base = wordOf("delete", [target(photoObject.path, photoObject.generation)], sampleHashes());
  assert.equal(wordOf("delete", [photoObject], sampleHashes()), base);
  assert.equal(wordOf("delete", [originalObject({ size: 1, crc32c: CRC_B, md5Hash: null, headers: {}, custom: {} })], sampleHashes()), base);
  assert.notEqual(wordOf("delete", [originalObject({ generation: "2" })], sampleHashes()), base);
});

test("U7 作り方: [用途, 置き場所 → 世代の順に並べた [置き場所, 世代], キーの順に並べた [キー, 指紋]] の JSON の sha256 の頭 8 桁（試験の中で別に作り直して比べる）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const t1 = current("thumbnails", "public", "small-1.jpg");
  const o1 = current("originals", "public", "full-1.jpg");
  // 渡す順は、並べ替える前の順にする（部品が並べ替えることも一緒に見る）
  const objects = [target(t1, "2"), target(p1, "9"), target(o1, "3"), target(p1, "10")];
  const fieldHashes = { userId: HASH_B, caption: HASH_A, images: HASH_A };
  // 並べ替えた後の順（文字の順: originals < posts < thumbnails。同じ置き場所は世代の文字の順で "10" < "9"）
  const sortedPairs = [
    [o1, "3"],
    [p1, "10"],
    [p1, "9"],
    [t1, "2"],
  ];
  const sortedEntries = [
    ["caption", HASH_A],
    ["images", HASH_A],
    ["userId", HASH_B],
  ];
  for (const purpose of ["delete", "accept"]) {
    assert.equal(wordOf(purpose, objects, fieldHashes), expectedWord(purpose, sortedPairs, sortedEntries), purpose);
    assert.equal(wordOf(purpose, objects, null), expectedWord(purpose, sortedPairs, null), purpose);
    assert.equal(wordOf(purpose, [], {}), expectedWord(purpose, [], []), purpose);
  }
});

test("U7 渡したものを変えない（objects の並び・要素・fieldHashes の中身と順）", () => {
  const objects = [target(current("thumbnails", "public", "small-1.jpg"), "2"), target(current("posts", "public", "sky-1.jpg"), "1")];
  const fieldHashes = { userId: HASH_B, caption: HASH_A };
  const beforeObjects = structuredClone(objects);
  const beforeHashes = structuredClone(fieldHashes);
  const firstElement = objects[0];
  wordOf("delete", objects, fieldHashes);
  assert.deepEqual(objects, beforeObjects);
  assert.equal(objects[0], firstElement);
  assert.deepEqual(fieldHashes, beforeHashes);
  assert.deepEqual(Object.keys(fieldHashes), ["userId", "caption"]);
});

test("U7 引数: purpose が delete・accept 以外なら固定の文言の TypeError（対照: 2 つは通る）", () => {
  for (const bad of ["Delete", "DELETE", "delete ", "restore", "hide", "", undefined, null, 1, ["delete"]]) {
    assert.throws(() => confirmWord(bad, { objects: sampleObjects(), fieldHashes: null }), isFixedTypeError, String(bad));
  }
  assert.match(wordOf("delete", sampleObjects(), null), WORD_SHAPE);
  assert.match(wordOf("accept", sampleObjects(), null), WORD_SHAPE);
});

test("U7 引数: 2 つ目の引数・objects・要素・fieldHashes の形が違えば固定の文言の TypeError（対照: 1 か所だけ直すと通る）", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  // 2 つ目の引数
  for (const bad of [undefined, null, [], "x"]) {
    assert.throws(() => confirmWord("delete", bad), isFixedTypeError, String(bad));
  }
  // objects
  for (const bad of [undefined, null, {}, { 0: target(p1, "1"), length: 1 }, "x"]) {
    assert.throws(() => confirmWord("delete", { objects: bad, fieldHashes: null }), isFixedTypeError, String(bad));
  }
  // 要素（正しい要素の後ろに 1 つ）
  const badElements = [
    null,
    undefined,
    "x",
    [p1, "1"],
    {},
    target("", "1"),
    target(p1, ""),
    target(p1, 1),
    target(p1, 1n),
    target(p1, null),
    target(1, "1"),
    { path: p1 },
    { generation: "1" },
  ];
  badElements.forEach((bad, i) => {
    assert.throws(() => confirmWord("delete", { objects: [target(p1, "1"), bad], fieldHashes: null }), isFixedTypeError, `要素 ${i}`);
  });
  const hole = [];
  hole[1] = target(p1, "1");
  assert.throws(() => confirmWord("delete", { objects: hole, fieldHashes: null }), isFixedTypeError);
  // fieldHashes（欄が無いのも、null と同じにしない）
  const badHashes = [
    undefined,
    [],
    [["caption", HASH_A]],
    "x",
    0,
    { caption: 1 },
    { caption: null },
    { caption: HASH_A, images: undefined },
    { caption: [HASH_A] },
  ];
  badHashes.forEach((bad, i) => {
    assert.throws(() => confirmWord("delete", { objects: [target(p1, "1")], fieldHashes: bad }), isFixedTypeError, `指紋 ${i}`);
  });
  assert.throws(() => confirmWord("delete", { objects: [target(p1, "1")] }), isFixedTypeError);
  // 対照: 1 か所だけ直す
  assert.match(wordOf("delete", [], null), WORD_SHAPE);
  assert.match(wordOf("delete", [target(p1, "1")], null), WORD_SHAPE);
  assert.match(wordOf("delete", [target(p1, "1"), target(p1, "2")], null), WORD_SHAPE);
  assert.match(wordOf("delete", [target(p1, "1")], { caption: HASH_A }), WORD_SHAPE);
  assert.match(wordOf("delete", [target(p1, "1")], { caption: "" }), WORD_SHAPE);
});

// MARK: - 作業 2.3 の引数

test("引数（作業 2.3）: TypeError の文に、渡された値を入れない", () => {
  const p1 = current("posts", "public", "sky-1.jpg");
  const cases = [
    () => latestResult("leakmark-entries"),
    () => latestResult(["leakmark-entry"]),
    // 作業 4.1a で増えた断り方
    () => latestResult({ reports: "leakmark-reports", record: null }),
    () => latestResult({ reports: ["leakmark-report"], record: null }),
    () => latestResult({ reports: [{ data: "leakmark-data" }], record: null }),
    () => latestResult({ reports: [], record: "leakmark-record" }),
    () => receivedTimeOf("leakmark-received"),
    () => deadlineOf("leakmark-reports"),
    () => deadlineOf(["leakmark-report"]),
    () => deadlineOf([{ data: "leakmark-data" }]),
    () => confirmWord("leakmark-purpose", { objects: [], fieldHashes: null }),
    () => confirmWord("delete", "leakmark-target"),
    () => confirmWord("delete", { objects: "leakmark-objects", fieldHashes: null }),
    () => confirmWord("delete", { objects: [{ path: "leakmark-path", generation: "" }], fieldHashes: null }),
    () => confirmWord("delete", { objects: [target(p1, "1")], fieldHashes: { leakmark_key: 424242 } }),
    () => confirmWord("delete", { objects: [target(p1, "1")], fieldHashes: "leakmark-hashes" }),
  ];
  cases.forEach((run, i) => {
    assert.throws(run, (err) => {
      assert.ok(isFixedTypeError(err), `固定の文言でない ${i}`);
      assert.ok(!err.message.includes("leakmark"), `値が入っている ${i}`);
      assert.ok(!err.message.includes("424242"), `値が入っている ${i}`);
      return true;
    });
  });
});
