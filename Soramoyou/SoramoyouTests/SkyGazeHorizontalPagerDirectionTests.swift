//
//  SkyGazeHorizontalPagerDirectionTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の中の横めくりが、自分の払いを断るかを決める見立て
//  （`SkyGazeHorizontalPagerDirection.verdict(for:)`）の単体試験 ⭐️（sky-gaze 4.2）
//
//  この見立ては、縦のページ送りの中に置いた横めくりが「縦寄りの払い」を自分の pan の始まりで断り、
//  外の縦のめくりへ渡すための、45 度の線を書いた 1 か所だけの関数（SkyGazeHorizontalPager.swift の「向きの見立て」）。
//  線を 2 か所に書かない作りなので、ここが変わると横めくりの取り合いが全部変わる。
//  関数の説明コメントに書かれた動きを、そのまま固定する（関数は変えない）。
//  - 始点からの動きの長さが `decisionDistance`（6pt）未満なら決めない（動き 0 を含む）
//  - 縦の成分が横より大きければ縦寄り（縦から 45 度未満）。ちょうど 45 度（同じ大きさ）は縦寄りとみなさない
//  - 向きの正負は問わない（上下左右・4 つの斜めで同じ答えになる）
//
//  ⚠️ 速さ（velocity）で決める道（動きが小さくて決まらないとき）は、中のスクロールの private な `isVerticalLeaning` の中にあり、
//     ここからは呼べない。この試験が固定するのは、その道でも使われる `verdict(for:)` の線だけ。
//

@testable import Soramoyou
import XCTest

final class SkyGazeHorizontalPagerDirectionTests: XCTestCase {
    private typealias Direction = SkyGazeHorizontalPagerDirection

    // MARK: - 決め始める長さ

    /// 決め始める長さは 6pt（前の見分け役の値をそのまま残している。説明コメントのとおり）
    func test決め始める長さは6pt() {
        XCTAssertEqual(Direction.decisionDistance, 6)
    }

    /// 動きがちょうど 0 のときは決めない（指を置いただけ）
    func testちょうど0は決めない() {
        XCTAssertEqual(Direction.verdict(for: .zero), .undecided)
    }

    /// 決め始める長さより短い動きは、どの向きでも決めない（置いた指のわずかなぶれで向きを取り違えないため）
    func test決め始める長さより短い動きは決めない() {
        // 縦だけ・横だけ
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: 0, y: 5.9)), .undecided)
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: 0, y: -5.9)), .undecided)
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: 5.9, y: 0)), .undecided)
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: -5.9, y: 0)), .undecided)
        // 斜め（長さはちょうど 5。縦の方が大きくても、短いので決めない）
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: 3, y: 4)), .undecided)
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: -3, y: -4)), .undecided)
        // とても小さいぶれ
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: -0.5, y: -1)), .undecided)
    }

    /// 長さがちょうど決め始める長さなら決める（`>=`）。そのすぐ手前は決めない
    ///
    /// 境目は軸に沿った点で取る（斜めの点は、長さの計算の浮動小数のずれで、ちょうどにならないことがあるため）。
    func test決め始める長さちょうどで決めるそのすぐ手前は決めない() {
        let distance = Direction.decisionDistance
        // ちょうど
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: 0, y: distance)), .vertical)
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: distance, y: 0)), .notVertical)
        // すぐ手前（表せる一番近い小さい値）
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: 0, y: distance.nextDown)), .undecided)
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: distance.nextDown, y: 0)), .undecided)
    }

    // MARK: - 4 つの向き

    /// 真上・真下は縦寄り、真左・真右は縦寄りでない（向きの正負は問わない）
    func test4つの向き() {
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: 0, y: -10)), .vertical, "真上")
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: 0, y: 10)), .vertical, "真下")
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: -10, y: 0)), .notVertical, "真左")
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: 10, y: 0)), .notVertical, "真右")
    }

    // MARK: - 45 度の線

    /// ちょうど 45 度（縦と横が同じ大きさ）は、4 つの斜めのどれでも縦寄りとみなさない
    func testちょうど45度は縦寄りとみなさない() {
        for (x, y) in [(10.0, 10.0), (-10.0, 10.0), (10.0, -10.0), (-10.0, -10.0), (231.0, 231.0)] {
            XCTAssertEqual(
                Direction.verdict(for: CGPoint(x: x, y: y)),
                .notVertical,
                "(\(x), \(y)) は 45 度の線の上なので縦寄りでない"
            )
        }
    }

    /// 45 度の線を、縦の側へほんの少しでも越えたら縦寄り。横の側へ越えたら縦寄りでない
    func test45度の線のすぐ両側() {
        let side: CGFloat = 10
        // 縦の成分が横より表せる最小だけ大きい
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: side, y: side.nextUp)), .vertical)
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: -side, y: -side.nextUp)), .vertical)
        // 横の成分が縦より表せる最小だけ大きい
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: side.nextUp, y: side)), .notVertical)
        XCTAssertEqual(Direction.verdict(for: CGPoint(x: -side.nextUp, y: -side)), .notVertical)
    }

    // MARK: - 縦寄り・横寄り

    /// 縦寄り（縦から 45 度未満）の斜めは、4 つの斜めのどれでも縦寄り
    ///
    /// 縦から 30・40 度は、見本の測定（12/17）で「この部品では縦に進んだ」角度。長さは測定と同じ 231pt。
    func test縦寄りの斜めは縦寄り() {
        for degrees in [10.0, 30.0, 40.0, 44.0] {
            for (signX, signY) in [(1.0, -1.0), (-1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)] {
                let point = Self.point(degreesFromVertical: degrees, length: 231, signX: signX, signY: signY)
                XCTAssertEqual(
                    Direction.verdict(for: point),
                    .vertical,
                    "縦から \(degrees) 度・(\(point.x), \(point.y)) は縦寄り"
                )
            }
        }
    }

    /// 横寄り（縦から 45 度より大きい）の斜めは、4 つの斜めのどれでも縦寄りでない
    func test横寄りの斜めは縦寄りでない() {
        for degrees in [46.0, 50.0, 60.0, 80.0] {
            for (signX, signY) in [(1.0, -1.0), (-1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)] {
                let point = Self.point(degreesFromVertical: degrees, length: 231, signX: signX, signY: signY)
                XCTAssertEqual(
                    Direction.verdict(for: point),
                    .notVertical,
                    "縦から \(degrees) 度・(\(point.x), \(point.y)) は縦寄りでない"
                )
            }
        }
    }

    // MARK: - Helpers

    /// 縦からの角度と長さから、始点からの動きを作る（横 = 長さ·sinθ、縦 = 長さ·cosθ。向きは符号で決める）
    /// - Parameters:
    ///   - degreesFromVertical: 縦からの角度（度。0 が真上・真下）
    ///   - length: 動きの長さ（pt）
    ///   - signX: 横の向き（+1 が右・-1 が左）
    ///   - signY: 縦の向き（+1 が下・-1 が上）
    private static func point(degreesFromVertical: Double, length: Double, signX: Double, signY: Double) -> CGPoint {
        let radians = degreesFromVertical * Double.pi / 180
        return CGPoint(x: signX * length * sin(radians), y: signY * length * cos(radians))
    }
}
