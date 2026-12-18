//
// 通報対応の道具（post-admin）の写真のゲートウェイ ⭐️☁️
//
// 投稿の写真 1 枚を、Cloud Storage で「読む・写す・消す・一覧する」ための薄い入口。口は 4 つだけ
// （.kiro/specs/post-moderation/design.md「postModerationStorage（写真のゲートウェイ）」の PostPhotoGateway・tasks 2.4）。
//   - stat(path)                  : 1 枚の属性を読む。無ければ（404）null。世代・大きさの形が違えば投げる
//   - list(prefix)                : 接頭辞の下のファイル名（パス）を、ページごとに取りながら 1 つずつ返す（AsyncIterable）
//   - copy(src, destPath, custom) : 元の世代を固定し、行き先がまだ無いときだけ写す。"copied" / "exists" / "changed"
//   - remove(path, generation)    : 読んだ世代を条件にして消す。"deleted" / "absent" / "changed"
// 呼び手（post-admin.js）はこの 4 つの口だけを受け取るので、試験では偽の bucket へ差し替えて、
// 404 や 412 を好きな所で起こせる（試験: scripts/postModerationStorage.test.js）。
//
// - 作り方: createPostPhotoGateway({ bucket, pageSize })。bucket は @google-cloud/storage の Bucket で、
//   main か試験が渡す。**省略はできない**。このファイルは firebase-admin も @google-cloud/storage も読まず、
//   固定のバケット名も書かない（つなぐ先を決めるのは main だけにして、ほかのバケットへ誤って触らないため）。
// - そらともの functions/soratomoStorage.js とは分けた（research.md「写真のゲートウェイを、そらとものものと分ける」）。
//   そらともの口は退会と定期の掃除も使っており、口を足すと、この作業と関係の無い所の確かめ直しが要るため（要件 11.5）。
//   代わりに、一覧のページ送りは 2 か所になる。
//
// ⚠️ 「無い」と読むのは 404 だけ（守る境界「読み込みの失敗を、0 件・『無い』と読み替えない」・要件 5.6）。
//    403・429・500・通信エラー（code が無い・文字列）は、同じエラーのまま投げ直す。権限や一時的な失敗を
//    「もう無かった」と取り違えると、写真が残ったまま済んだと扱われたり、移していない写真を移したと扱ったりするため。
// ⚠️ エラーの判定は err.code === 404 / === 412（数値）だけ。@google-cloud/storage は ApiError の code に
//    HTTP ステータスの数値を入れ、ライブラリ自身の ignoreNotFound も同じ判定をしている（soratomoStorage.js の冒頭と同じ理由）。
//    文字列の "404" / "412" は、その数値とみなさない。
// ⚠️ 412 の根拠: 公式文書（research.md「Storage: 写しと世代の条件」の Objects: rewrite・Status codes）に、
//    ifGenerationMatch の条件が合わないときは 412 conditionNotMet と書いてある。要確認 3 は外れた（2026-12-18）ので、
//    エミュレーターの試験では見ない。412 の読み分けは偽の bucket の単体試験だけで確かめている。
// ⚠️ 写しで元の世代がもう無いときの 404 は、公式文書に明記が無い（推測）。元を消さない側に倒すため "changed" とする。
// ⚠️ 消すときに ignoreNotFound を使わない。使うと 404 でも成功が返り、"deleted" と "absent" を分けられなくなる。
//

"use strict";

// MARK: - 定数

/**
 * 1 回の getFiles で取る件数の既定。Cloud Storage の一覧の 1 ページの既定（と上限）が 1000 件のため、それに合わせる。
 * 試験では小さくして、ページ送りを確かめる。
 */
const DEFAULT_PAGE_SIZE = 1000;

/** 写すときに元から引き継ぐ属性（design.md「写すときの決まり」の 1 と 2）。値のあるものだけを渡す */
const HEADER_KEYS = ["contentType", "cacheControl", "contentDisposition", "contentEncoding", "contentLanguage"];

/**
 * 世代の形。Cloud Storage の世代は正の整数で、属性には 10 進の文字列で届く。
 * 先頭の 0 や空白も断る（SDK は世代を数に直して使うので、" 111" や "0111" は世代 111 を指すおそれがある。未実測）。
 */
const GENERATION_PATTERN = /^[1-9][0-9]*$/;

/** 大きさの形。0 以上の整数を 10 進で書いたもの（空のファイルは "0"） */
const SIZE_PATTERN = /^[0-9]+$/;

// MARK: - 型

/**
 * @typedef {{ path: string, generation: string, size: number, crc32c: string, md5Hash: string|null,
 *   headers: { contentType?: string, cacheControl?: string, contentDisposition?: string,
 *              contentEncoding?: string, contentLanguage?: string },
 *   custom: Record<string, string> }} PhotoObject
 */

/**
 * @typedef {{
 *   stat(path: string): Promise<PhotoObject|null>,
 *   list(prefix: string): AsyncIterable<string>,
 *   copy(src: PhotoObject, destPath: string, custom: Record<string, string>): Promise<"copied"|"exists"|"changed">,
 *   remove(path: string, generation: string): Promise<"deleted"|"absent"|"changed">
 * }} PostPhotoGateway
 */

// MARK: - 小さな確かめ

/**
 * 空でない文字列か。
 * @param {unknown} value
 * @returns {boolean}
 */
function isNonEmptyString(value) {
  return typeof value === "string" && value !== "";
}

/**
 * HTTP ステータスの数値で失敗を見分ける。code が数値でちょうど一致するときだけ true。
 * 文字列の "404" や code の無い失敗は一致しない（上の冒頭コメントの理由）。
 * @param {unknown} err
 * @param {number} status
 * @returns {boolean}
 */
function hasStatus(err, status) {
  return Boolean(err) && err.code === status;
}

/**
 * 引数の形が違うときの TypeError。受け取った値は文に入れず、型だけを書く
 * （custom は読み取り用の鍵の値を持つことがあり、置き場所には uid が入るため・守る境界の要件 8.5）。
 * @param {string} message
 * @param {unknown} value
 * @returns {TypeError}
 */
function argumentError(message, value) {
  return new TypeError(`postModerationStorage: ${message}（受け取った型: ${kindOf(value)}）`);
}

/**
 * エラーの文に書く、値の型の名前（値そのものは書かない）。
 * @param {unknown} value
 * @returns {string}
 */
function kindOf(value) {
  return value === null ? "null" : Array.isArray(value) ? "array" : typeof value;
}

/**
 * stat で読んだ属性の形が違うときのエラー。null（＝無い）に読み替えず、止めるために投げる
 * （守る境界「読み込みの失敗を、0 件・『無い』と読み替えない」）。引数の誤りではないので TypeError にはしない。
 * 置き場所（uid が入る）と値は文に入れず、項目の名前と型だけを書く（argumentError と同じ理由）。
 * @param {"generation"|"size"} field
 * @param {unknown} value
 * @returns {Error}
 */
function attributeError(field, value) {
  return new Error(`postModerationStorage: stat で読んだ属性の ${field} の形が違う（受け取った型: ${kindOf(value)}）`);
}

/**
 * 属性の数（世代・大きさ）を、10 進の文字列にそろえる。文字列はそのまま、安全な整数の数値は文字にする。
 * それ以外（undefined・null・小数・桁があふれた数値・オブジェクトなど）は null。数字だけかは呼び手が確かめる。
 * @param {unknown} value
 * @returns {string|null}
 */
function decimalText(value) {
  if (typeof value === "string") return value;
  if (typeof value === "number" && Number.isSafeInteger(value)) return String(value);
  return null;
}

// MARK: - ゲートウェイ

/**
 * 写真のゲートウェイを作る。
 *
 * @param {{ bucket: object, pageSize?: number }} options
 *   bucket: @google-cloud/storage の Bucket（試験では偽物）。必須。
 *   pageSize: 1 回の getFiles で取る件数（正の整数。既定 1000）
 * @returns {PostPhotoGateway}
 */
function createPostPhotoGateway({ bucket, pageSize = DEFAULT_PAGE_SIZE } = {}) {
  // soratomoStorage.js と違い、省略したら既定のバケットを取る、はしない。
  // つなぐ先を決めるのは main（本番は固定のバケット・試験はエミュレーターのバケット）だけにするため。
  if (bucket === null || typeof bucket !== "object") {
    throw argumentError("bucket は必須（@google-cloud/storage の Bucket を渡す）", bucket);
  }
  if (!Number.isInteger(pageSize) || pageSize < 1) {
    throw argumentError("pageSize は正の整数にする", pageSize);
  }

  /**
   * 1 枚の属性を読む。無ければ（404）null。ほかの失敗は同じエラーのまま投げ直す。
   * 読めた属性の世代・大きさの形が違えば、null にせず投げる（attributeError）。
   * copy の 412 の読み直しからも呼ぶので、口の外に関数として置く。
   *
   * @param {string} path バケット内の置き場所
   * @returns {Promise<PhotoObject|null>}
   * @throws {Error} 世代が正の整数でない・大きさが 0 以上の整数でない
   */
  async function stat(path) {
    if (!isNonEmptyString(path)) {
      throw argumentError("stat の path は空でない文字列にする", path);
    }
    let meta;
    try {
      [meta] = await bucket.file(path).getMetadata();
    } catch (err) {
      if (hasStatus(err, 404)) return null;
      throw err;
    }
    // 世代と大きさは、形を確かめてから持つ（2026-12-18 に利用者が決めた）。
    // ⚠️ @google-cloud/storage（8.4.0 で実測）は、数として読めない世代（"undefined"・"NaN" など）を File の
    //    generation から黙って捨てる。そのまま写すと、読んだ世代の固定が外れ、その時点の最新の世代を写してしまう。
    //    大きさが読めないと、写した先と「同じ」かを比べられない。どちらも「無い」に読み替えず、ここで止める。
    const generation = decimalText(meta.generation);
    if (generation === null || !GENERATION_PATTERN.test(generation)) {
      throw attributeError("generation", meta.generation);
    }
    const sizeText = decimalText(meta.size);
    const size = sizeText === null ? Number.NaN : Number(sizeText);
    if (sizeText === null || !SIZE_PATTERN.test(sizeText) || !Number.isSafeInteger(size)) {
      throw attributeError("size", meta.size);
    }
    // ヘッダーは値のあるものだけを入れる。undefined のキーを残すと、写すときにその属性を「空にする」と
    // 明示して送ることになりかねないため（写す側は headers をそのまま広げる）。
    const headers = {};
    for (const key of HEADER_KEYS) {
      if (meta[key] !== undefined && meta[key] !== null) headers[key] = meta[key];
    }
    return {
      // path は、属性の name でなく渡された値。呼び手が求めた場所の答えであることをはっきりさせる。
      path,
      // 世代は桁の大きい数なので、数値にすると丸まるおそれがある。文字列で持つ（条件に渡すときもそのまま使う）。
      generation,
      // 大きさは、文字列で届いても数値で届いても同じに比べられるよう、数値にそろえる。
      size,
      crc32c: meta.crc32c,
      // md5Hash は無いことがある。無いことを null で表す（比べるのは両方にあるときだけ・状態の表）。
      md5Hash: meta.md5Hash ?? null,
      headers,
      // 呼び手が鍵を付け替えても、読んだ属性（meta.metadata）を書き換えないよう、浅く写す。
      custom: { ...(meta.metadata ?? {}) },
    };
  }

  return {
    stat,

    /**
     * 接頭辞の下のファイル名（バケット内のパス）を、1 ページ取るごとに順に返す。
     * nextQuery が無くなる（null になる）まで、返ってきた nextQuery をそのまま渡して続きを取る。
     * 失敗（権限・通信）は握りつぶさず、そのまま投げる（途中で止まった一覧を「全部」と読み替えない）。
     *
     * @param {string} prefix 末尾が "/" の接頭辞。例: "moderation/{uid}/{postId}/"
     * @returns {AsyncIterable<string>}
     */
    async *list(prefix) {
      // 接頭辞は文字列の前方一致なので、末尾の "/" で区切らないと、ほかの uid・投稿の写真まで拾う。
      // 空の接頭辞はバケット全体の一覧になる。どちらも getFiles を呼ぶ前に断る（soratomoStorage.js と同じ）。
      if (typeof prefix !== "string" || !prefix.endsWith("/")) {
        throw argumentError('list の接頭辞は末尾が "/" の文字列にする', prefix);
      }
      // autoPaginate: false にすると、1 ページ分の [files, nextQuery, apiResponse] が返る。
      let query = { prefix, autoPaginate: false, maxResults: pageSize };
      while (query) {
        const [files, nextQuery] = await bucket.getFiles(query);
        for (const file of files) yield file.name;
        query = nextQuery || null;
      }
    },

    /**
     * 元の世代を固定し、行き先がまだ無いときだけ写す（design.md「写すときの決まり」の 2）。
     * 属性は、元のヘッダー（HEADER_KEYS の 5 つのうち値のあるもの。ほかのキーは渡さない）と、渡された custom を
     * 明示して渡す。custom はキーを足さず引かず
     * そのまま渡す（鍵の付け替えは呼び手の仕事）。
     *
     * - 写せたら "copied"
     * - 412（条件が合わない）: 行き先を読み直し、あれば "exists"、無ければ "changed"。
     *   行き先の条件（ifGenerationMatch: 0）で断られたなら行き先があるはず。行き先が無いのに 412 なら、
     *   元の側が変わったとみなす。読み直しの失敗は投げる（「無い」に読み替えない）
     * - 404: "changed"（固定した元の世代がもう無い。公式文書に明記は無く推測なので、元を消さない側に倒す）
     * - ほか（403・500・code の無い失敗・文字列の "412" など）: 同じエラーを投げ直す
     *
     * @param {PhotoObject} src stat で読んだ元
     * @param {string} destPath 行き先の置き場所
     * @param {Record<string, string>} custom 行き先のカスタム属性（呼び手が鍵を付け替えた後のもの）
     * @returns {Promise<"copied"|"exists"|"changed">}
     */
    async copy(src, destPath, custom) {
      if (src === null || typeof src !== "object") {
        throw argumentError("copy の src は stat で読んだ物にする", src);
      }
      if (!isNonEmptyString(src.path)) {
        throw argumentError("copy の src.path は空でない文字列にする", src.path);
      }
      if (!isNonEmptyString(src.generation)) {
        throw argumentError("copy の src.generation は空でない文字列にする", src.generation);
      }
      if (!isNonEmptyString(destPath)) {
        throw argumentError("copy の destPath は空でない文字列にする", destPath);
      }
      if (custom === null || typeof custom !== "object" || Array.isArray(custom)) {
        throw argumentError("copy の custom はオブジェクトにする", custom);
      }
      if (src.headers === null || typeof src.headers !== "object" || Array.isArray(src.headers)) {
        throw argumentError("copy の src.headers はオブジェクトにする", src.headers);
      }
      // 渡すヘッダーは HEADER_KEYS の 5 つで、値のあるものだけ（stat と同じ決まり）。
      // src.headers をそのまま広げると、predefinedAcl・userProject・destinationKmsKeyName のような
      // 写しの動きを変えるキーが混じったときに、それも要求に載ってしまうため（PhotoObject の型は 5 つだけ）。
      const headers = {};
      for (const key of HEADER_KEYS) {
        if (src.headers[key] !== undefined && src.headers[key] !== null) headers[key] = src.headers[key];
      }
      try {
        // generation を付けた File は、写しの要求に sourceGeneration を載せる（読んだ世代そのものを写す）。
        // preconditionOpts.ifGenerationMatch: 0 は「行き先にまだ無いときだけ」。どちらも 2026-12-18 に
        // エミュレーターに届いた要求で載っていることを確かめた（research.md）。
        await bucket.file(src.path, { generation: src.generation }).copy(bucket.file(destPath), {
          ...headers,
          metadata: custom,
          preconditionOpts: { ifGenerationMatch: 0 },
        });
        return "copied";
      } catch (err) {
        if (hasStatus(err, 412)) {
          // 送り直しで 1 回目が実は通っていた場合も、ここで「行き先あり」として読める。
          return (await stat(destPath)) ? "exists" : "changed";
        }
        if (hasStatus(err, 404)) return "changed";
        throw err;
      }
    },

    /**
     * 読んだ世代を条件にして 1 枚を消す（design.md「写すときの決まり」の 5）。
     * 消したら "deleted"、もう無かった（404）なら "absent"、世代が変わっていた（412）なら "changed"。
     * それ以外の失敗は投げ直す。ignoreNotFound は使わない（冒頭コメント）。
     *
     * @param {string} path バケット内の置き場所
     * @param {string} generation stat で読んだ世代
     * @returns {Promise<"deleted"|"absent"|"changed">}
     */
    async remove(path, generation) {
      if (!isNonEmptyString(path)) {
        throw argumentError("remove の path は空でない文字列にする", path);
      }
      if (!isNonEmptyString(generation)) {
        throw argumentError("remove の generation は空でない文字列にする", generation);
      }
      try {
        await bucket.file(path).delete({ ifGenerationMatch: generation });
        return "deleted";
      } catch (err) {
        if (hasStatus(err, 404)) return "absent";
        if (hasStatus(err, 412)) return "changed";
        throw err;
      }
    },
  };
}

module.exports = {
  DEFAULT_PAGE_SIZE,
  createPostPhotoGateway,
};
