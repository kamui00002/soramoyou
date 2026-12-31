//
//  SkyGazeVoiceOverPagingTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の VoiceOver の入れ物（`SkyGazeVoiceOverPaging`）を、読み上げの木から読む試験 ⭐️（sky-gaze 6.6・要件 13.1）
//
//  View を `UIHostingController` に載せて `UIWindow` に置き、読み上げの木（accessibilityElements）をたどって、
//  入れ物（識別子 "SkyGazeVoiceOver.page.<ID>"）に付いた操作（accessibilityCustomActions）の名前を読む。
//
//  確かめること:
//  a. 真ん中のページ: 「次の空」「前の空」の両方がある。選ぶと、行き先で move が 1 回・announcer が期待の文で 1 回呼ばれる
//  b. 先頭のページ: 「前の空」が無く「次の空」がある／最後のページ: 「次の空」が無く「前の空」がある
//  c. 行き先の文が nil: move は呼ばれ、announcer は呼ばれない
//  d. 行き先の有無が変わっても、中身の View が作り直されない（onAppear が増えない・@State の値が残る）。
//     描き直した後は、操作の有無が新しい並びに合う（次ができる・前が消える）
//     ＝操作を content の枝の分岐で付けると、中身の木ごと作り直されて何枚目か・読み込みの状態が消える見込みのため、その見張り
//
//  期待の文字は、ここに直接書く。通信・Firebase には触らない。
//

@testable import Soramoyou
import SwiftUI
import UIKit
import XCTest

@MainActor
final class SkyGazeVoiceOverPagingTests: XCTestCase {
    // MARK: - Properties

    /// 試験の View を載せた窓（後片付けで外す）
    private var window: UIWindow?

    /// 読み上げの自動操作の印を立てる前の値（後片付けで、この値に必ず戻す）
    private var savedAutomationEnabled: Bool?
    /// 読み上げの自動操作の印を書く関数（後片付けで戻すために控える）
    private var setAutomationEnabled: AXSSetAutomationEnabled?

    /// `_AXSAutomationEnabled` の形（C の BOOL を返す）
    private typealias AXSAutomationEnabled = @convention(c) () -> Bool
    /// `_AXSSetAutomationEnabled` の形（C の BOOL を受ける）
    private typealias AXSSetAutomationEnabled = @convention(c) (Bool) -> Void

    /// 読み上げの自動操作の印を立てる
    ///
    /// SwiftUI は、VoiceOver か自動操作（UI テストなど）が動いているときだけ読み上げの木を作る。単体の試験ではどちらも動いていないので、
    /// 木が空のまま（2026-12-24 に測った書き出しで、窓の上の View の読み上げの子が 0 だった）。
    /// KIF・AccessibilitySnapshot と同じく、libAccessibility の `_AXSSetAutomationEnabled(1)` で印を立てる。
    /// 立てる前の値を控え、tearDown で必ず元に戻す（シミュレーターの設定に残さないため）。記号が引けなければ XCTFail で事実を出す。
    override func setUp() {
        super.setUp()
        let simulatorRoot = ProcessInfo.processInfo.environment["IPHONE_SIMULATOR_ROOT"] ?? ""
        let paths = ["/usr/lib/libAccessibility.dylib", simulatorRoot + "/usr/lib/libAccessibility.dylib"]
        guard let handle = paths.lazy.compactMap({ dlopen($0, RTLD_NOW) }).first else {
            XCTFail("libAccessibility を開けない（試した道: \(paths)・dlerror: \(dlerror().map { String(cString: $0) } ?? "なし")）")
            return
        }
        guard let getSymbol = dlsym(handle, "_AXSAutomationEnabled"),
              let setSymbol = dlsym(handle, "_AXSSetAutomationEnabled")
        else {
            XCTFail("_AXSAutomationEnabled・_AXSSetAutomationEnabled が引けない（dlerror: \(dlerror().map { String(cString: $0) } ?? "なし")）")
            return
        }
        let getAutomation = unsafeBitCast(getSymbol, to: AXSAutomationEnabled.self)
        let setAutomation = unsafeBitCast(setSymbol, to: AXSSetAutomationEnabled.self)
        savedAutomationEnabled = getAutomation()
        setAutomationEnabled = setAutomation
        setAutomation(true)
    }

    override func tearDown() {
        window?.isHidden = true
        window = nil
        // 読み上げの自動操作の印を、立てる前の値に戻す
        if let saved = savedAutomationEnabled, let setAutomation = setAutomationEnabled {
            setAutomation(saved)
        }
        savedAutomationEnabled = nil
        setAutomationEnabled = nil
        super.tearDown()
    }

    // MARK: - a. 真ん中のページ

    func testMiddlePageHasBothActionsInOrder() throws {
        let calls = Calls()
        host(pagingView(page: .post("b"), pages: [.post("a"), .post("b"), .post("c")], calls: calls))
        let container = try XCTUnwrap(findContainer("SkyGazeVoiceOver.page.b"), "入れ物（SkyGazeVoiceOver.page.b）が読み上げの木に無い")
        XCTAssertEqual(actionNames(of: container), ["次の空", "前の空"])
    }

    func testChoosingNextMovesAndAnnouncesOnce() throws {
        let calls = Calls()
        host(pagingView(page: .post("b"), pages: [.post("a"), .post("b"), .post("c")], calls: calls))
        let container = try XCTUnwrap(findContainer("SkyGazeVoiceOver.page.b"))
        try perform("次の空", on: container)
        XCTAssertEqual(calls.moves, [.post("c")])
        XCTAssertEqual(calls.announced, ["次の先の文"])
    }

    func testChoosingPreviousMovesAndAnnouncesOnce() throws {
        let calls = Calls()
        host(pagingView(page: .post("b"), pages: [.post("a"), .post("b"), .post("c")], calls: calls))
        let container = try XCTUnwrap(findContainer("SkyGazeVoiceOver.page.b"))
        try perform("前の空", on: container)
        XCTAssertEqual(calls.moves, [.post("a")])
        XCTAssertEqual(calls.announced, ["前の先の文"])
    }

    // MARK: - b. 端のページ

    func testFirstPageHasOnlyNext() throws {
        host(pagingView(page: .post("a"), pages: [.post("a"), .post("b")], calls: Calls()))
        let container = try XCTUnwrap(findContainer("SkyGazeVoiceOver.page.a"))
        XCTAssertEqual(actionNames(of: container), ["次の空"])
    }

    func testLastPageHasOnlyPrevious() throws {
        host(pagingView(page: .finished, pages: [.post("a"), .finished], calls: Calls()))
        let container = try XCTUnwrap(findContainer("SkyGazeVoiceOver.page.finished"))
        XCTAssertEqual(actionNames(of: container), ["前の空"])
    }

    // MARK: - c. 行き先の文が nil

    func testNilAnnouncementMovesButDoesNotAnnounce() throws {
        let calls = Calls()
        // 行き先 .post("gone") は、文が nil になる行き先（pagingView の announcement を参照）
        host(pagingView(page: .post("a"), pages: [.post("a"), .post("gone")], calls: calls))
        let container = try XCTUnwrap(findContainer("SkyGazeVoiceOver.page.a"))
        try perform("次の空", on: container)
        XCTAssertEqual(calls.moves, [.post("gone")])
        XCTAssertEqual(calls.announced, [], "文が nil なのに読ませた")
    }

    // MARK: - d. 行き先の有無が変わっても中身を作り直さない

    func testGainingANextPageKeepsTheContentAlive() throws {
        let holder = PagesHolder(pages: [.post("a"), .post("b")])
        let recorder = ProbeRecorder()
        host(ProbeHost(holder: holder, page: .post("b"), recorder: recorder))

        // 描き直す前: 「前の空」だけ・中身は 1 回だけ出ている
        let before = try XCTUnwrap(findContainer("SkyGazeVoiceOver.page.b"))
        XCTAssertEqual(actionNames(of: before), ["前の空"])
        XCTAssertEqual(recorder.appearCount, 1, "描き直す前に、中身が 1 回出ていない（見張りが効かない）")
        let firstToken = try XCTUnwrap(recorder.tokens.first)

        // 1 巡のページが足される＝b に次ができる
        holder.pages = [.post("a"), .post("b"), .finished]
        pump()

        let after = try XCTUnwrap(findContainer("SkyGazeVoiceOver.page.b"))
        XCTAssertEqual(actionNames(of: after), ["次の空", "前の空"], "描き直した後に「次の空」が出ない")
        XCTAssertEqual(recorder.appearCount, 1, "行き先が増えただけで、中身が作り直された（onAppear が増えた）")
        XCTAssertEqual(Set(recorder.tokens), [firstToken], "行き先が増えただけで、中身の @State が作り直された")
    }

    func testLosingAPreviousPageKeepsTheContentAlive() throws {
        let holder = PagesHolder(pages: [.post("a"), .post("b"), .post("c")])
        let recorder = ProbeRecorder()
        host(ProbeHost(holder: holder, page: .post("b"), recorder: recorder))

        let before = try XCTUnwrap(findContainer("SkyGazeVoiceOver.page.b"))
        XCTAssertEqual(actionNames(of: before), ["次の空", "前の空"])
        XCTAssertEqual(recorder.appearCount, 1, "描き直す前に、中身が 1 回出ていない（見張りが効かない）")
        let firstToken = try XCTUnwrap(recorder.tokens.first)

        // 先頭のページが抜ける＝b が先頭になり、前が消える
        holder.pages = [.post("b"), .post("c")]
        pump()

        let after = try XCTUnwrap(findContainer("SkyGazeVoiceOver.page.b"))
        XCTAssertEqual(actionNames(of: after), ["次の空"], "描き直した後も「前の空」が残っている")
        XCTAssertEqual(recorder.appearCount, 1, "行き先が減っただけで、中身が作り直された（onAppear が増えた）")
        XCTAssertEqual(Set(recorder.tokens), [firstToken], "行き先が減っただけで、中身の @State が作り直された")
    }

    // MARK: - 試験の View

    /// 呼ばれた記録
    private final class Calls {
        /// move に渡された行き先
        var moves: [SkyGazePage] = []
        /// announcer に渡された文
        var announced: [String] = []
    }

    /// 入れ物を付けた小さな View（中身は文字 1 つ）
    ///
    /// 行き先の文: c → 「次の先の文」・a → 「前の先の文」・それ以外 → nil（c の試験で使う）
    private func pagingView(page: SkyGazePage, pages: [SkyGazePage], calls: Calls) -> some View {
        Text("中身")
            .modifier(SkyGazeVoiceOverPaging(
                page: page,
                pages: pages,
                move: { destination in calls.moves.append(destination) },
                announcement: { destination in
                    switch destination {
                    case .post("c"):
                        "次の先の文"
                    case .post("a"):
                        "前の先の文"
                    default:
                        nil
                    }
                },
                announcer: SkyGazeVoiceOverAnnouncer { text in calls.announced.append(text) }
            ))
    }

    /// 並びを外から変えるための入れ物
    private final class PagesHolder: ObservableObject {
        @Published var pages: [SkyGazePage]

        init(pages: [SkyGazePage]) {
            self.pages = pages
        }
    }

    /// 中身が作り直されたかの記録（中身の View が書く）
    private final class ProbeRecorder {
        /// onAppear の回数
        var appearCount = 0
        /// body が読んだ @State の値（作り直されると、新しい値が混ざる）
        var tokens: [UUID] = []
    }

    /// 中に @State を持つ中身（作り直されると、@State の値が新しくなり、onAppear がもう 1 回呼ばれる）
    private struct ProbeContent: View {
        let recorder: ProbeRecorder
        @State private var token = UUID()

        var body: some View {
            let _ = recorder.tokens.append(token)
            Text("中身")
                .onAppear { recorder.appearCount += 1 }
        }
    }

    /// 並びを観測して、入れ物を付けた中身を描く
    private struct ProbeHost: View {
        @ObservedObject var holder: PagesHolder
        let page: SkyGazePage
        let recorder: ProbeRecorder

        var body: some View {
            ProbeContent(recorder: recorder)
                .modifier(SkyGazeVoiceOverPaging(
                    page: page,
                    pages: holder.pages,
                    move: { _ in },
                    announcement: { _ in nil },
                    announcer: SkyGazeVoiceOverAnnouncer { _ in }
                ))
        }
    }

    // MARK: - 載せる・読む

    /// View を窓に載せて、描き終わるまで回す
    private func host(_ view: some View) {
        let controller = UIHostingController(rootView: view)
        let newWindow = if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            UIWindow(windowScene: scene)
        } else {
            UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        }
        newWindow.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        newWindow.rootViewController = controller
        newWindow.makeKeyAndVisible()
        window = newWindow
        pump()
    }

    /// 描き直しと onAppear が届くまで、少し回す
    private func pump() {
        for _ in 0 ..< 5 {
            window?.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }

    /// 読み上げの木をたどって、識別子が一致する要素を探す
    private func findContainer(_ identifier: String) -> NSObject? {
        guard let root = window?.rootViewController?.view else { return nil }
        var queue: [NSObject] = [root]
        var visited = 0
        while !queue.isEmpty, visited < 2000 {
            let node = queue.removeFirst()
            visited += 1
            if accessibilityIdentifier(of: node) == identifier {
                return node
            }
            queue.append(contentsOf: children(of: node))
        }
        return nil
    }

    /// 要素の識別子を読む
    ///
    /// SwiftUI の読み上げの要素（AccessibilityNode）は、Swift の `as? UIAccessibilityIdentification` では識別子が読めない
    /// （2026-12-24 に測った書き出しで、cast は空・KVC では "SkyGazeVoiceOver.page.b" が返った）。読めないときは、
    /// accessibilityIdentifier の読み口に応えるかを確かめてから KVC で読む。
    private func accessibilityIdentifier(of node: NSObject) -> String? {
        if let identifier = (node as? UIAccessibilityIdentification)?.accessibilityIdentifier, !identifier.isEmpty {
            return identifier
        }
        guard node.responds(to: NSSelectorFromString("accessibilityIdentifier")) else { return nil }
        return node.value(forKey: "accessibilityIdentifier") as? String
    }

    /// 読み上げの木の子（accessibilityElements・数と番号で引く形・画面の子の View）
    private func children(of node: NSObject) -> [NSObject] {
        var result: [NSObject] = []
        if let elements = node.accessibilityElements {
            result.append(contentsOf: elements.compactMap { $0 as? NSObject })
        } else {
            let count = node.accessibilityElementCount()
            if count != NSNotFound, count > 0 {
                for index in 0 ..< count {
                    if let element = node.accessibilityElement(at: index) as? NSObject {
                        result.append(element)
                    }
                }
            }
        }
        if let view = node as? UIView {
            result.append(contentsOf: view.subviews)
        }
        return result
    }

    /// 要素に付いた操作の名前（付いた順）
    private func actionNames(of element: NSObject) -> [String] {
        (element.accessibilityCustomActions ?? []).map(\.name)
    }

    /// 名前で操作を探して選ぶ
    private func perform(_ name: String, on element: NSObject) throws {
        let action = try XCTUnwrap(
            element.accessibilityCustomActions?.first { $0.name == name },
            "操作「\(name)」が無い（あるのは \(actionNames(of: element))）"
        )
        if let handler = action.actionHandler {
            _ = handler(action)
        } else if let target = action.target as? NSObject {
            _ = target.perform(action.selector, with: action)
        } else {
            XCTFail("操作「\(name)」に、選んだときの処理が無い")
        }
        pump()
    }
}
