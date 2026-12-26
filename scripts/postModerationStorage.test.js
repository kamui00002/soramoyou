//
// postModerationStorage.js の単体試験（偽の bucket で回す。エミュレーター・firebase-admin 不要）⭐️☁️
//
// 実行（リポジトリの直下で）: node --test scripts/postModerationStorage.test.js
//
// .kiro/specs/post-moderation/design.md「Testing Strategy」の U9・U10・U11 のうち、ゲートウェイの分を見る。
//   - U9 : 写しの要求に、元の世代の固定（file の第 2 引数の generation）・行き先の条件（ifGenerationMatch: 0）・
//          ヘッダーの全部・custom がそのまま入る。値の無いヘッダーは渡らない
//          （「鍵が別名になる」は、postModerationCore とつなぐ tasks 3.3 で見る）
//   - U10: 404 と 412 の読み分け。403・500・code なし・文字列の "404"/"412" は同じエラーを投げ直す
//          （断る側＝投げ直すと、通る側＝読み分けるを組にする・要件 11.8）
//   - U11: 一覧のページ送り・末尾が "/" でない接頭辞を断る
// ほかに、引数の形が違うときの TypeError（bucket の口を 1 回も呼ばない）と、stat が作る PhotoObject の形、
// 読んだ属性の世代・大きさの形が違うときに stat が投げること（2026-12-18 に利用者が決めた）を見る。
//
// ⚠️ 偽の bucket は @google-cloud/storage の形を真似ている（getMetadata が [meta]・getFiles が
//    [files, nextQuery, apiResponse]・失敗は code が数値の HTTP ステータスのエラー）。形の根拠は
//    functions/soratomoStorage.test.js と、scripts/post-admin.emulator.test.js での実測（2026-12-18）。
// ⚠️ 置き場所・世代・鍵・ハッシュは、見ただけで作り物と分かる値だけを使う（公開リポジトリ）。
//

"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");

const { createPostPhotoGateway, DEFAULT_PAGE_SIZE } = require("./postModerationStorage");

// MARK: - 作り物の値

/** 作り物の uid（28 文字）と、ほかの人の uid */
const UID = "aaaaaaaaaaaaaaaaaaaaaaaaaaaa";
const OTHER_UID = "cccccccccccccccccccccccccccc";
/** 作り物の投稿 ID（20 文字） */
const POST_ID = "bbbbbbbbbbbbbbbbbbbb";
/** 作り物の読み取り用の鍵 */
const KEY = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
/** 作り物の世代・大きさ・ハッシュ */
const GEN = "1111111111111111";
const CRC = "AAAAAA==";
const MD5 = "AAAAAAAAAAAAAAAAAAAAAA==";

/** 元の場所（今の形）と、運営だけの場所 */
const ORIGINAL = `posts/${UID}/public/a.jpg`;
const HELD = `moderation/${UID}/${POST_ID}/posts/public/a.jpg`;

/** ヘッダー 5 つが全部ある PhotoObject の headers */
const ALL_HEADERS = {
  contentType: "image/jpeg",
  cacheControl: "public, max-age=3600",
  contentDisposition: "inline",
  contentEncoding: "identity",
  contentLanguage: "ja",
};

/**
 * 本物の getMetadata が返す属性に似せたもの（世代と大きさは文字列で届く・カスタム属性は metadata の中）。
 * 比べない項目（bucket・etag・時刻など）も入れて、stat がそれらを PhotoObject に持ち込まないことも見る。
 * @param {string} name
 * @param {object} [overrides]
 */
function fakeMeta(name, overrides = {}) {
  return {
    kind: "storage#object",
    name,
    bucket: "demo-test-bucket",
    generation: GEN,
    metageneration: "1",
    size: "12345",
    crc32c: CRC,
    md5Hash: MD5,
    etag: "CAE=",
    storageClass: "STANDARD",
    timeCreated: "2026-01-01T00:00:00.000Z",
    updated: "2026-01-01T00:00:00.000Z",
    ...ALL_HEADERS,
    metadata: { firebaseStorageDownloadTokens: KEY, note: "x" },
    ...overrides,
  };
}

/** stat が返す形の PhotoObject（copy の src に使う） */
function srcObject(overrides = {}) {
  return {
    path: ORIGINAL,
    generation: GEN,
    size: 12345,
    crc32c: CRC,
    md5Hash: MD5,
    headers: { ...ALL_HEADERS },
    custom: { firebaseStorageDownloadTokens: KEY },
    ...overrides,
  };
}

// MARK: - 偽物

/**
 * @google-cloud/storage の ApiError に似せたエラー。本物は code が HTTP ステータスの数値。
 * @param {number|string|undefined} code
 * @param {string} [message]
 */
function apiError(code, message = `fake error ${String(code)}`) {
  const err = new Error(message);
  if (code !== undefined) err.code = code;
  return err;
}

/** 投げ直しを見るための、組の断る側のエラー（403・500・code なし・文字列の "404"/"412"） */
function rethrownErrors() {
  return [
    ["403", apiError(403, "forbidden")],
    ["500", apiError(500, "backend error")],
    ["code なし", new Error("socket hang up")],
    ['文字列の "404"', apiError("404", "string code 404")],
    ['文字列の "412"', apiError("412", "string code 412")],
  ];
}

/**
 * 偽の bucket。呼ばれ方（引数と回数）を全部 calls に記録し、答えは試験ごとに決める。
 *
 * - file(name, opts): calls.file に { name, opts } を残し、下の 3 つの口を持つ物を返す
 * - getMetadata(): metadataErrors にあればそのエラー、metadata にあれば [属性]、どちらにも無ければ 404
 * - copy(dest, options): copyError があればそれを投げる。無ければ成功
 * - delete(options): deleteError があればそれを投げる。無ければ成功
 * - getFiles(query): names を接頭辞で絞り、maxResults ごとに切って [files, nextQuery, {}] を返す
 *   （autoPaginate: false の本物と同じ形。最後のページの nextQuery は null）。
 *   failGetFilesOnCall の回目では、そのエラーを投げる。ページ送りが止まらない壊れ方に備えて、回数に上限を付ける
 *
 * @param {object} [config]
 * @param {Record<string, object>} [config.metadata] 置き場所 → getMetadata の属性
 * @param {Record<string, Error>} [config.metadataErrors] 置き場所 → getMetadata が投げるエラー
 * @param {Error|null} [config.copyError]
 * @param {Error|null} [config.deleteError]
 * @param {string[]} [config.names] 一覧に出る置き場所
 * @param {{ call: number, error: Error }|null} [config.failGetFilesOnCall]
 */
function makeFakeBucket({
  metadata = {},
  metadataErrors = {},
  copyError = null,
  deleteError = null,
  names = [],
  failGetFilesOnCall = null,
} = {}) {
  const calls = { file: [], getMetadata: [], copy: [], delete: [], getFiles: [] };
  /** getFiles が返した nextQuery（次の回にそのまま渡されたかを見る） */
  const returnedNextQueries = [];
  const bucket = {
    calls,
    returnedNextQueries,
    file(name, opts) {
      calls.file.push({ name, opts });
      return {
        name,
        fakeOpts: opts,
        fakeFromBucket: bucket,
        async getMetadata() {
          calls.getMetadata.push(name);
          if (metadataErrors[name]) throw metadataErrors[name];
          if (!Object.prototype.hasOwnProperty.call(metadata, name)) {
            throw apiError(404, "No such object");
          }
          return [metadata[name]];
        },
        async copy(dest, options) {
          calls.copy.push({
            source: name,
            sourceOpts: opts,
            dest: dest && dest.name,
            destOpts: dest && dest.fakeOpts,
            destFromThisBucket: Boolean(dest) && dest.fakeFromBucket === bucket,
            options,
          });
          if (copyError) throw copyError;
          return [dest, {}];
        },
        async delete(options) {
          calls.delete.push({ name, opts, options });
          if (deleteError) throw deleteError;
          return [{}];
        },
      };
    },
    async getFiles(query = {}) {
      calls.getFiles.push(query);
      if (calls.getFiles.length > 20) {
        throw new Error("偽の bucket: getFiles を呼びすぎ（ページ送りが止まらない）");
      }
      if (failGetFilesOnCall && calls.getFiles.length === failGetFilesOnCall.call) {
        throw failGetFilesOnCall.error;
      }
      // pageToken は「直前のページの最後の名前」。続きはそれより後の名前から始まる。
      const matched = [...names]
        .filter((n) => n.startsWith(query.prefix ?? ""))
        .filter((n) => !query.pageToken || n > query.pageToken)
        .sort();
      const size = query.maxResults ?? 1000;
      const page = matched.slice(0, size);
      const nextQuery = matched.length > size ? { ...query, pageToken: page[page.length - 1] } : null;
      returnedNextQueries.push(nextQuery);
      return [page.map((n) => ({ name: n })), nextQuery, {}];
    },
  };
  return bucket;
}

/** bucket の口が呼ばれた回数の合計（引数の形が違うときに 0 であることを見る） */
function totalCalls(bucket) {
  return Object.values(bucket.calls).reduce((sum, list) => sum + list.length, 0);
}

/** AsyncIterable を配列に集める */
async function collect(iterable) {
  const out = [];
  for await (const item of iterable) out.push(item);
  return out;
}

/** 一覧に出る 5 件（今の形・古い形・サムネイル・元の写真）と、ほかの人の 1 件 */
const PREFIX = `moderation/${UID}/${POST_ID}/`;
const FIVE = [
  `${PREFIX}originals/public/a.jpg`,
  `${PREFIX}posts/c.jpg`,
  `${PREFIX}posts/public/a.jpg`,
  `${PREFIX}posts/public/b.jpg`,
  `${PREFIX}thumbnails/public/a.jpg`,
];
const OTHERS = [`moderation/${OTHER_UID}/${POST_ID}/posts/public/a.jpg`];

// MARK: - 作り方

test("createPostPhotoGateway: bucket が無い・null・オブジェクトでなければ TypeError（既定のバケットへ黙って落ちない）。対照: 渡せば 4 つの口だけを持つ", () => {
  assert.throws(() => createPostPhotoGateway(), TypeError, "引数なし");
  for (const bad of [undefined, null, "demo-test-bucket", 1, () => ({})]) {
    assert.throws(() => createPostPhotoGateway({ bucket: bad }), TypeError, `拒否されるべき: ${typeof bad}`);
  }
  // 対照
  const gateway = createPostPhotoGateway({ bucket: makeFakeBucket() });
  assert.deepEqual(Object.keys(gateway).sort(), ["copy", "list", "remove", "stat"]);
  for (const key of Object.keys(gateway)) assert.equal(typeof gateway[key], "function");
});

test("createPostPhotoGateway: pageSize が正の整数でなければ TypeError。対照: 正の整数なら作れる・既定は 1000", () => {
  for (const bad of [0, -1, 1.5, "2", NaN, null]) {
    assert.throws(
      () => createPostPhotoGateway({ bucket: makeFakeBucket(), pageSize: bad }),
      TypeError,
      `拒否されるべき: ${String(bad)}`
    );
  }
  assert.doesNotThrow(() => createPostPhotoGateway({ bucket: makeFakeBucket(), pageSize: 3 }));
  assert.equal(DEFAULT_PAGE_SIZE, 1000);
});

// MARK: - stat（PhotoObject の形）

test("stat: 属性から PhotoObject を作る（path は渡した値・generation は文字列・size は数値・ヘッダー 5 つ・custom は写し）", async () => {
  // 属性の name をわざと別の置き場所にして、path が name でなく渡した値から来ることを見る
  const meta = fakeMeta(ORIGINAL, { generation: 1111111111111111, name: `posts/${UID}/public/not-requested.jpg` });
  const bucket = makeFakeBucket({ metadata: { [ORIGINAL]: meta } });
  const gateway = createPostPhotoGateway({ bucket });

  const got = await gateway.stat(ORIGINAL);
  assert.deepEqual(got, {
    path: ORIGINAL,
    generation: GEN,
    size: 12345,
    crc32c: CRC,
    md5Hash: MD5,
    headers: { ...ALL_HEADERS },
    custom: { firebaseStorageDownloadTokens: KEY, note: "x" },
  });
  assert.equal(typeof got.generation, "string");
  assert.equal(typeof got.size, "number");
  // custom は浅い写し。呼び手が書き換えても、読んだ属性は変わらない
  assert.notEqual(got.custom, meta.metadata);
  got.custom.note = "changed";
  delete got.custom.firebaseStorageDownloadTokens;
  assert.deepEqual(meta.metadata, { firebaseStorageDownloadTokens: KEY, note: "x" });
  // 読んだのは渡した置き場所の 1 回だけ（世代は付けない）
  assert.deepEqual(bucket.calls.getMetadata, [ORIGINAL]);
  assert.deepEqual(bucket.calls.file, [{ name: ORIGINAL, opts: undefined }]);
});

test("stat: 値の無いヘッダー（undefined・null）は入れない・md5Hash が無ければ null・metadata が無ければ custom は {}", async () => {
  const meta = fakeMeta(ORIGINAL, {
    cacheControl: null,
    contentDisposition: undefined,
    contentEncoding: null,
    contentLanguage: undefined,
    md5Hash: undefined,
    metadata: undefined,
  });
  const gateway = createPostPhotoGateway({ bucket: makeFakeBucket({ metadata: { [ORIGINAL]: meta } }) });

  const got = await gateway.stat(ORIGINAL);
  assert.deepEqual(got.headers, { contentType: "image/jpeg" });
  assert.deepEqual(Object.keys(got.headers), ["contentType"], "undefined・null のキーは残さない");
  assert.equal(got.md5Hash, null);
  assert.deepEqual(got.custom, {});
});

/**
 * stat が属性の形の誤りで投げたことを見る。引数の誤り（TypeError）とは分ける・項目の名前が文にある・
 * 置き場所（uid）と値を文に入れない。
 * @param {string} field "generation" か "size"
 * @param {string} label
 * @param {string[]} leaked 文に出てはいけない文字列
 */
function attributeRejection(field, label, leaked) {
  return (err) => {
    assert.ok(err instanceof Error, `${label}: Error で投げる`);
    assert.ok(!(err instanceof TypeError), `${label}: 引数の誤り（TypeError）とは分ける`);
    assert.ok(err.message.includes(field), `${label}: 項目の名前（${field}）が文にある`);
    for (const text of leaked) assert.ok(!err.message.includes(text), `${label}: 文に出さない: ${text}`);
    return true;
  };
}

test("stat: 属性の generation が正の整数（10 進の文字列か、安全な整数の数値）でなければ、null にせず投げる。対照: 文字列・数値の世代は読める", async () => {
  const bad = [
    ["無い", undefined],
    ["null", null],
    ["空文字", ""],
    ['文字の "undefined"', "undefined"],
    ['文字の "NaN"', "NaN"],
    ['文字の "0"', "0"],
    ["先頭が 0", `0${GEN}`],
    ["負の数の文字", `-${GEN}`],
    ["小数の文字", `${GEN}.5`],
    ["前に空白", ` ${GEN}`],
    ["数値の NaN", Number.NaN],
    ["数値の 0", 0],
    ["数値の小数", 1.5],
    ["桁があふれた数値", 2 ** 64],
    ["オブジェクト", { value: GEN }],
  ];
  for (const [label, generation] of bad) {
    const bucket = makeFakeBucket({ metadata: { [ORIGINAL]: fakeMeta(ORIGINAL, { generation }) } });
    const gateway = createPostPhotoGateway({ bucket });
    await assert.rejects(gateway.stat(ORIGINAL), attributeRejection("generation", label, [UID, GEN]), label);
    assert.deepEqual(bucket.calls.getMetadata, [ORIGINAL], `${label}: 読んだのは 1 回だけ`);
  }
  // 対照: 文字列・数値（安全な整数）・最小の 1 は読める
  for (const [label, generation, expected] of [
    ["文字列", GEN, GEN],
    ["数値", 1111111111111111, GEN],
    ["1", "1", "1"],
  ]) {
    const bucket = makeFakeBucket({ metadata: { [ORIGINAL]: fakeMeta(ORIGINAL, { generation }) } });
    const got = await createPostPhotoGateway({ bucket }).stat(ORIGINAL);
    assert.equal(got.generation, expected, `対照: ${label}`);
  }
});

test("stat: 属性の size が 0 以上の整数（10 進の文字列か、安全な整数の数値）でなければ、null にせず投げる。対照: 文字列・数値・空のファイルの 0 は読める", async () => {
  const bad = [
    ["無い", undefined],
    ["null", null],
    ["空文字", ""],
    ["数字でない文字", "abc"],
    ["負の数の文字", "-12345"],
    ["小数の文字", "12345.5"],
    ["前に空白", " 12345"],
    ["桁があふれた文字", "99999999999999999999"],
    ["数値の NaN", Number.NaN],
    ["数値の無限大", Number.POSITIVE_INFINITY],
    ["数値の負の数", -1],
    ["数値の小数", 1.5],
    ["オブジェクト", { value: "12345" }],
  ];
  for (const [label, size] of bad) {
    const bucket = makeFakeBucket({ metadata: { [ORIGINAL]: fakeMeta(ORIGINAL, { size }) } });
    const gateway = createPostPhotoGateway({ bucket });
    await assert.rejects(gateway.stat(ORIGINAL), attributeRejection("size", label, [UID, "12345"]), label);
    assert.deepEqual(bucket.calls.getMetadata, [ORIGINAL], `${label}: 読んだのは 1 回だけ`);
  }
  // 対照
  for (const [label, size, expected] of [
    ["文字列", "12345", 12345],
    ["数値", 12345, 12345],
    ["空のファイル（文字列の 0）", "0", 0],
    ["空のファイル（数値の 0）", 0, 0],
  ]) {
    const bucket = makeFakeBucket({ metadata: { [ORIGINAL]: fakeMeta(ORIGINAL, { size }) } });
    const got = await createPostPhotoGateway({ bucket }).stat(ORIGINAL);
    assert.equal(got.size, expected, `対照: ${label}`);
  }
});

// MARK: - stat（U10）

test("stat (U10): 404（数値）は null。対照: ある物は読める", async () => {
  const bucket = makeFakeBucket({ metadata: { [ORIGINAL]: fakeMeta(ORIGINAL) } });
  const gateway = createPostPhotoGateway({ bucket });
  assert.equal(await gateway.stat(HELD), null, "無い（404）");
  assert.notEqual(await gateway.stat(ORIGINAL), null, "対照: ある");
  assert.deepEqual(bucket.calls.getMetadata, [HELD, ORIGINAL]);
});

test('stat (U10): 403・500・code なし・文字列の "404"/"412" は、null にせず同じエラーを投げ直す', async () => {
  for (const [label, err] of rethrownErrors()) {
    const bucket = makeFakeBucket({ metadata: { [ORIGINAL]: fakeMeta(ORIGINAL) }, metadataErrors: { [ORIGINAL]: err } });
    const gateway = createPostPhotoGateway({ bucket });
    await assert.rejects(gateway.stat(ORIGINAL), (thrown) => thrown === err, label);
  }
});

// MARK: - copy（U9）

test("copy (U9): 元の世代を固定し（file の第 2 引数）、行き先は ifGenerationMatch: 0、ヘッダー全部と custom をそのまま渡して \"copied\"", async () => {
  const bucket = makeFakeBucket();
  const gateway = createPostPhotoGateway({ bucket });
  const custom = { heldDownloadTokens: KEY, note: "x" };
  const customBefore = { ...custom };

  assert.equal(await gateway.copy(srcObject(), HELD, custom), "copied");

  // file は 元（世代つき）→ 行き先（世代なし）の順に 1 回ずつ
  assert.deepEqual(bucket.calls.file, [
    { name: ORIGINAL, opts: { generation: GEN } },
    { name: HELD, opts: undefined },
  ]);
  assert.equal(bucket.calls.copy.length, 1);
  const [call] = bucket.calls.copy;
  assert.equal(call.source, ORIGINAL);
  assert.deepEqual(call.sourceOpts, { generation: GEN }, "元の世代の固定（sourceGeneration）");
  assert.equal(call.dest, HELD);
  assert.equal(call.destOpts, undefined, "行き先の File には世代を付けない");
  assert.equal(call.destFromThisBucket, true, "行き先は渡された bucket の File");
  // オプションは丸ごと比べる（余計なキーが無いことも見る）
  assert.deepEqual(call.options, {
    ...ALL_HEADERS,
    metadata: { heldDownloadTokens: KEY, note: "x" },
    preconditionOpts: { ifGenerationMatch: 0 },
  });
  assert.deepEqual(custom, customBefore, "渡した custom を書き換えない");
  // 写せたときは、行き先を読み直さない・消さない
  assert.equal(bucket.calls.getMetadata.length, 0);
  assert.equal(bucket.calls.delete.length, 0);
});

test("copy (U9): custom は鍵のキーも含めて、足さず引かずにそのまま渡す（付け替えは呼び手の仕事）", async () => {
  for (const custom of [{ firebaseStorageDownloadTokens: KEY, note: "x" }, { heldDownloadTokens: KEY }, {}]) {
    const bucket = makeFakeBucket();
    const gateway = createPostPhotoGateway({ bucket });
    const expected = { ...custom };
    assert.equal(await gateway.copy(srcObject(), HELD, custom), "copied");
    assert.deepEqual(bucket.calls.copy[0].options.metadata, expected);
  }
});

test("copy (U9): stat で読んだ物をそのまま渡すと、値の無いヘッダーは写しの要求に入らない", async () => {
  const meta = fakeMeta(ORIGINAL, {
    cacheControl: null,
    contentDisposition: undefined,
    contentEncoding: null,
    contentLanguage: undefined,
  });
  const bucket = makeFakeBucket({ metadata: { [ORIGINAL]: meta } });
  const gateway = createPostPhotoGateway({ bucket });

  const src = await gateway.stat(ORIGINAL);
  assert.equal(await gateway.copy(src, HELD, {}), "copied");
  assert.deepEqual(bucket.calls.copy[0].options, {
    contentType: "image/jpeg",
    metadata: {},
    preconditionOpts: { ifGenerationMatch: 0 },
  });
});

test("copy (U9): src.headers に 5 つ以外のキーがあっても、写しの要求には 5 つだけが入る（対照: 5 つは全部入る）", async () => {
  const bucket = makeFakeBucket();
  const gateway = createPostPhotoGateway({ bucket });
  // 写しの動きを変えるキーと、要求の組み立てと重なるキーを混ぜる（stat はこれらを作らないが、呼び手の誤りに備える）
  const headers = {
    ...ALL_HEADERS,
    predefinedAcl: "publicRead",
    userProject: "demo-other",
    destinationKmsKeyName: "demo-key",
    metadata: { firebaseStorageDownloadTokens: KEY },
    preconditionOpts: { ifGenerationMatch: GEN },
  };
  assert.equal(await gateway.copy(srcObject({ headers }), HELD, { heldDownloadTokens: KEY }), "copied");
  assert.deepEqual(bucket.calls.copy[0].options, {
    ...ALL_HEADERS,
    metadata: { heldDownloadTokens: KEY },
    preconditionOpts: { ifGenerationMatch: 0 },
  });
});

// MARK: - copy（U10）

test('copy (U10): 412 で行き先がある → "exists"（行き先を 1 回だけ読み直す）。対照: 412 で行き先が無い → "changed"', async () => {
  // 行き先あり（送り直しで 1 回目が通っていた場合も、ここに入る）
  const withDest = makeFakeBucket({
    copyError: apiError(412, "conditionNotMet"),
    metadata: { [ORIGINAL]: fakeMeta(ORIGINAL), [HELD]: fakeMeta(HELD) },
  });
  assert.equal(await createPostPhotoGateway({ bucket: withDest }).copy(srcObject(), HELD, {}), "exists");
  assert.deepEqual(withDest.calls.getMetadata, [HELD], "読み直すのは行き先だけ・1 回だけ");
  assert.equal(withDest.calls.delete.length, 0);

  // 行き先なし（元の側が変わったとみなす）
  const withoutDest = makeFakeBucket({
    copyError: apiError(412, "conditionNotMet"),
    metadata: { [ORIGINAL]: fakeMeta(ORIGINAL) },
  });
  assert.equal(await createPostPhotoGateway({ bucket: withoutDest }).copy(srcObject(), HELD, {}), "changed");
  assert.deepEqual(withoutDest.calls.getMetadata, [HELD], "読み直すのは行き先だけ・1 回だけ");
  assert.equal(withoutDest.calls.delete.length, 0);
});

test('copy (U10): 404（固定した元の世代がもう無い）→ "changed"。行き先があっても読み直さない', async () => {
  const bucket = makeFakeBucket({
    copyError: apiError(404, "No such object"),
    metadata: { [HELD]: fakeMeta(HELD) },
  });
  assert.equal(await createPostPhotoGateway({ bucket }).copy(srcObject(), HELD, {}), "changed");
  assert.equal(bucket.calls.getMetadata.length, 0);
  assert.equal(bucket.calls.delete.length, 0);
});

test('copy (U10): 403・500・code なし・文字列の "404"/"412" は同じエラーを投げ直し、行き先を読み直さない', async () => {
  for (const [label, err] of rethrownErrors()) {
    const bucket = makeFakeBucket({ copyError: err, metadata: { [HELD]: fakeMeta(HELD) } });
    const gateway = createPostPhotoGateway({ bucket });
    await assert.rejects(gateway.copy(srcObject(), HELD, {}), (thrown) => thrown === err, label);
    assert.equal(bucket.calls.getMetadata.length, 0, `${label}: 読み直さない`);
  }
});

test('copy (U10): 412 の後の読み直しが失敗したら、そのエラーを投げる（「無い」とみなして "changed" にしない）', async () => {
  for (const [label, statErr] of [
    ["403", apiError(403, "forbidden")],
    ["500", apiError(500, "backend error")],
    ["code なし", new Error("socket hang up")],
  ]) {
    const bucket = makeFakeBucket({
      copyError: apiError(412, "conditionNotMet"),
      metadataErrors: { [HELD]: statErr },
    });
    const gateway = createPostPhotoGateway({ bucket });
    await assert.rejects(gateway.copy(srcObject(), HELD, {}), (thrown) => thrown === statErr, label);
    assert.deepEqual(bucket.calls.getMetadata, [HELD]);
  }
});

// MARK: - remove（U10）

test('remove: 世代を条件にして消し "deleted"（ignoreNotFound は渡さない・File に世代は付けない）', async () => {
  const bucket = makeFakeBucket();
  const gateway = createPostPhotoGateway({ bucket });
  assert.equal(await gateway.remove(ORIGINAL, GEN), "deleted");
  assert.deepEqual(bucket.calls.file, [{ name: ORIGINAL, opts: undefined }]);
  assert.equal(bucket.calls.delete.length, 1);
  assert.deepEqual(bucket.calls.delete[0].options, { ifGenerationMatch: GEN }, "条件は読んだ世代だけ");
  assert.equal(bucket.calls.getMetadata.length, 0);
});

test('remove (U10): 404 → "absent"・412 → "changed"。どちらも ignoreNotFound を渡していない', async () => {
  const absent = makeFakeBucket({ deleteError: apiError(404, "No such object") });
  assert.equal(await createPostPhotoGateway({ bucket: absent }).remove(ORIGINAL, GEN), "absent");
  assert.deepEqual(absent.calls.delete[0].options, { ifGenerationMatch: GEN });

  const changed = makeFakeBucket({ deleteError: apiError(412, "conditionNotMet") });
  assert.equal(await createPostPhotoGateway({ bucket: changed }).remove(ORIGINAL, GEN), "changed");
  assert.deepEqual(changed.calls.delete[0].options, { ifGenerationMatch: GEN });
});

test('remove (U10): 403・500・code なし・文字列の "404"/"412" は同じエラーを投げ直す', async () => {
  for (const [label, err] of rethrownErrors()) {
    const bucket = makeFakeBucket({ deleteError: err });
    const gateway = createPostPhotoGateway({ bucket });
    await assert.rejects(gateway.remove(ORIGINAL, GEN), (thrown) => thrown === err, label);
    assert.equal(bucket.calls.delete.length, 1);
  }
});

// MARK: - list（U11）

test("list (U11): 5 件を pageSize 2 で 3 ページに分ける偽物から、5 件すべてを順に読む（ほかの人の分は出ない）", async () => {
  const bucket = makeFakeBucket({ names: [...FIVE, ...OTHERS] });
  const gateway = createPostPhotoGateway({ bucket, pageSize: 2 });
  assert.deepEqual(await collect(gateway.list(PREFIX)), [...FIVE].sort());
  assert.equal(bucket.calls.getFiles.length, 3, "2+2+1 の 3 ページ");
});

test("list (U11): getFiles に autoPaginate:false・接頭辞・maxResults を渡し、続きは返ってきた nextQuery をそのまま渡す", async () => {
  const bucket = makeFakeBucket({ names: FIVE });
  const gateway = createPostPhotoGateway({ bucket, pageSize: 2 });
  await collect(gateway.list(PREFIX));
  const [q1, q2, q3] = bucket.calls.getFiles;
  assert.deepEqual(q1, { prefix: PREFIX, autoPaginate: false, maxResults: 2 });
  assert.equal(q2, bucket.returnedNextQueries[0], "2 ページ目は 1 ページ目が返した nextQuery");
  assert.equal(q3, bucket.returnedNextQueries[1], "3 ページ目は 2 ページ目が返した nextQuery");
  assert.equal(bucket.returnedNextQueries[2], null, "最後のページの nextQuery は null");
  for (const q of [q2, q3]) {
    assert.equal(q.prefix, PREFIX);
    assert.equal(q.autoPaginate, false);
    assert.equal(q.maxResults, 2);
  }
});

test("list (U11): pageSize を省略すると maxResults は 1000", async () => {
  const bucket = makeFakeBucket({ names: FIVE });
  await collect(createPostPhotoGateway({ bucket }).list(PREFIX));
  assert.equal(bucket.calls.getFiles.length, 1);
  assert.equal(bucket.calls.getFiles[0].maxResults, 1000);
});

test('list (U11): 末尾が "/" でない・空・文字列でない接頭辞は TypeError で getFiles 0 回。対照: 末尾が "/" なら getFiles を呼ぶ', async () => {
  const bucket = makeFakeBucket({ names: FIVE });
  const gateway = createPostPhotoGateway({ bucket });
  for (const bad of [PREFIX.slice(0, -1), `moderation/${UID}`, "", undefined, null, 123]) {
    await assert.rejects(
      collect(gateway.list(bad)),
      (err) => err instanceof TypeError && !err.message.includes(UID),
      `拒否されるべき（文に接頭辞の値を入れない）: ${String(bad)}`
    );
  }
  assert.equal(totalCalls(bucket), 0, "断ったときは bucket に触れない");
  // 対照
  assert.deepEqual(await collect(gateway.list(PREFIX)), [...FIVE].sort());
  assert.equal(bucket.calls.getFiles.length, 1);
});

test("list: 一覧の途中の失敗は、同じエラーのまま投げる（読めた分で終わりにしない）", async () => {
  const err = apiError(500, "backend error");
  const bucket = makeFakeBucket({ names: FIVE, failGetFilesOnCall: { call: 2, error: err } });
  const gateway = createPostPhotoGateway({ bucket, pageSize: 2 });
  const seen = [];
  await assert.rejects(
    (async () => {
      for await (const name of gateway.list(PREFIX)) seen.push(name);
    })(),
    (thrown) => thrown === err
  );
  assert.deepEqual(seen, [...FIVE].sort().slice(0, 2), "1 ページ目の分だけ読めていた");
  assert.equal(bucket.calls.getFiles.length, 2);
});

// MARK: - 引数の確かめ（TypeError のとき bucket の口は 0 回）

test("stat: path が空・文字列でなければ TypeError で、bucket に触れない。対照: 正しい形なら読む", async () => {
  const bucket = makeFakeBucket({ metadata: { [ORIGINAL]: fakeMeta(ORIGINAL) } });
  const gateway = createPostPhotoGateway({ bucket });
  for (const bad of ["", undefined, null, 1]) {
    await assert.rejects(gateway.stat(bad), TypeError, `拒否されるべき: ${String(bad)}`);
  }
  assert.equal(totalCalls(bucket), 0);
  // 対照
  assert.notEqual(await gateway.stat(ORIGINAL), null);
  assert.equal(bucket.calls.getMetadata.length, 1);
});

test("copy: src・destPath・custom の形が違えば TypeError で、bucket に触れない。対照: 正しい形なら写す", async () => {
  const cases = [
    ["src が null", [null, HELD, {}]],
    ["src が文字列", [ORIGINAL, HELD, {}]],
    ["src.path が空", [srcObject({ path: "" }), HELD, {}]],
    ["src.path が数値", [srcObject({ path: 1 }), HELD, {}]],
    ["src.generation が空", [srcObject({ generation: "" }), HELD, {}]],
    ["src.generation が数値", [srcObject({ generation: 1111111111111111 }), HELD, {}]],
    ["src.generation が無い", [srcObject({ generation: undefined }), HELD, {}]],
    ["destPath が空", [srcObject(), "", {}]],
    ["destPath が無い", [srcObject(), undefined, {}]],
    ["destPath が数値", [srcObject(), 1, {}]],
    ["custom が null", [srcObject(), HELD, null]],
    ["custom が無い", [srcObject(), HELD, undefined]],
    ["custom が文字列", [srcObject(), HELD, "x"]],
    ["custom が配列", [srcObject(), HELD, []]],
    ["src.headers が無い", [srcObject({ headers: undefined }), HELD, {}]],
    ["src.headers が null", [srcObject({ headers: null }), HELD, {}]],
    ["src.headers が配列", [srcObject({ headers: [] }), HELD, {}]],
  ];
  for (const [label, args] of cases) {
    const bucket = makeFakeBucket();
    const gateway = createPostPhotoGateway({ bucket });
    // 部品の確かめで断ったこと（null の .path を読んで偶然落ちたのではないこと）を、文の頭で見る
    await assert.rejects(
      gateway.copy(...args),
      (err) => err instanceof TypeError && err.message.startsWith("postModerationStorage: "),
      label
    );
    assert.equal(totalCalls(bucket), 0, `${label}: bucket に触れない`);
  }
  // 対照
  const bucket = makeFakeBucket();
  assert.equal(await createPostPhotoGateway({ bucket }).copy(srcObject(), HELD, {}), "copied");
  assert.equal(bucket.calls.copy.length, 1);
});

test("remove: path・generation の形が違えば TypeError で、bucket に触れない（generation は文字列だけ）。対照: 正しい形なら消す", async () => {
  const cases = [
    ["path が空", ["", GEN]],
    ["path が無い", [undefined, GEN]],
    ["path が数値", [1, GEN]],
    ["generation が空", [ORIGINAL, ""]],
    ["generation が無い", [ORIGINAL, undefined]],
    ["generation が null", [ORIGINAL, null]],
    ["generation が数値", [ORIGINAL, 1111111111111111]],
  ];
  for (const [label, args] of cases) {
    const bucket = makeFakeBucket();
    const gateway = createPostPhotoGateway({ bucket });
    await assert.rejects(gateway.remove(...args), TypeError, label);
    assert.equal(totalCalls(bucket), 0, `${label}: bucket に触れない`);
  }
  // 対照
  const bucket = makeFakeBucket();
  assert.equal(await createPostPhotoGateway({ bucket }).remove(ORIGINAL, GEN), "deleted");
  assert.equal(bucket.calls.delete.length, 1);
});
