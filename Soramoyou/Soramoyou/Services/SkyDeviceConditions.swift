//
//  SkyDeviceConditions.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの端末の状態の部品（Kiro sky-photo-auto-album タスク 11.1・設計の「係と端末の状態」の節）
//
//  - 温度・低電力モード・メモリの警告を、スキャン（タスク 11.4）と係（タスク 14）へ知らせる。
//    スキャンを止める・一時止める・「電池の減りが早まる」と示す・差分スキャンを始めない、を決めるのは使う側（12.3〜12.6）。
//    この部品は、今の値と知らせだけを渡す（アプリが背面に回ったとき〔D11〕と空き容量の不足〔12.7〕は扱わない）
//  - 温度は OS の 4 段のうち serious 以上を「高い」、fair 以下を「ふつう」にする（12.4）。
//    OS が新しい段を足したら、serious より上は「高い」、下は「ふつう」に倒す（段は数の順に熱くなる）
//  - 温度と低電力は、「高い／ふつう」「オン／オフ」が前と変わったときだけ流す（2026-11-27 の利用者の決定）。
//    メモリの警告は、来るたびに流す
//  - 使う側の順番：先に events() で流れを取り、その後で thermal・isLowPowerMode を読む
//    （逆の順だと、読んでから流れを取るまでの間の変化を落とす）
//  - 知らせの中身（userInfo）は読まない。知らせを受けたら、その場で今の値を OS へ聞き直す（SDK のヘッダーの決まり）
//  - テストでは、知らせの係と、温度・低電力を聞く口を差し替える（使う側のテストの偽物は、タスク 10.1 の偽物のファイル）
//

import Foundation
import UIKit

// MARK: - 値の型

/// 端末の温度の段（12.4）。OS の 4 段を、スキャンに要る 2 つにまとめたもの
enum SkyThermalLevel: Equatable, Sendable {
    /// OS の nominal・fair（スキャンを続けてよい）
    case normal
    /// OS の serious・critical（スキャンを一時止める）
    case high

    /// OS の温度の段から作る。serious 以上を「高い」にする（12.4）。
    /// 段は数の順に熱くなるので、知らない段も serious との大小で振り分ける（switch にすると、知らない段の行き先を別に決めることになる）
    init(_ state: ProcessInfo.ThermalState) {
        self = state.rawValue >= ProcessInfo.ThermalState.serious.rawValue ? .high : .normal
    }
}

/// 端末の状態の知らせ（12.3〜12.6）
enum SkyDeviceConditionEvent: Equatable, Sendable {
    /// 温度の段が変わった（中身は変わった後の段）
    case thermalChanged(SkyThermalLevel)
    /// 低電力モードが変わった（中身は変わった後の値。true がオン）
    case lowPowerChanged(Bool)
    /// OS からメモリの不足の警告を受けた
    case memoryWarning
}

// MARK: - 口

/// 端末の状態の口（設計の「係と端末の状態」の節）。使う側のテストでは偽物に替える
protocol SkyDeviceConditionsProviding: Sendable {
    /// 今の温度の段（読むたびに OS へ聞く）
    var thermal: SkyThermalLevel { get }
    /// 今、低電力モードがオンか（読むたびに OS へ聞く）
    var isLowPowerMode: Bool { get }
    /// 端末の状態の知らせの流れ。呼ぶたびに別の流れを返す（1 つの流れを読むのは 1 か所だけにする）。
    /// 読むのをやめると（読んでいる Task を止める・流れを手放す）、OS の知らせの受け取りも外れる
    func events() -> AsyncStream<SkyDeviceConditionEvent>
}

// MARK: - 本物

/// OS の端末の状態を読む本物の部品
struct SystemDeviceConditions: SkyDeviceConditionsProviding {
    /// 知らせを受ける係（既定は .default。テストでは自前の係を渡す）
    private let center: NotificationCenter
    /// 今の温度の段を OS へ聞く口
    private let readThermalState: @Sendable () -> ProcessInfo.ThermalState
    /// 今の低電力モードを OS へ聞く口
    private let readLowPowerMode: @Sendable () -> Bool

    /// - Parameters:
    ///   - center: 知らせを受ける係。既定は .default
    ///   - readThermalState: 今の温度の段を聞く口。既定は ProcessInfo
    ///   - readLowPowerMode: 今の低電力モードを聞く口。既定は ProcessInfo
    init(
        center: NotificationCenter = .default,
        readThermalState: @escaping @Sendable () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState },
        readLowPowerMode: @escaping @Sendable () -> Bool = { ProcessInfo.processInfo.isLowPowerModeEnabled }
    ) {
        self.center = center
        self.readThermalState = readThermalState
        self.readLowPowerMode = readLowPowerMode
    }

    var thermal: SkyThermalLevel {
        SkyThermalLevel(readThermalState())
    }

    var isLowPowerMode: Bool {
        readLowPowerMode()
    }

    func events() -> AsyncStream<SkyDeviceConditionEvent> {
        let center = center
        let readThermalState = readThermalState
        let readLowPowerMode = readLowPowerMode
        // 組み立ての中身は、流れを返す前にその場で動く＝登録は events() が戻る前に済んでいる
        return AsyncStream { continuation in
            // ヘッダーの決まり：温度の知らせを受ける前に thermalState を読む。読んだ値を、この流れの最初の「前の値」にする
            // （登録が済んだ後で読み直して上書きする＝下の rebaseline）
            let relay = SkyDeviceConditionsRelay(
                continuation: continuation,
                thermal: SkyThermalLevel(readThermalState()),
                isLowPowerMode: readLowPowerMode()
            )
            // queue: nil＝知らせを出した道筋（温度と低電力は global queue・メモリの警告は main）の上で、その場で受ける。
            // 別の道筋へ回さないので、知らせから流れへ入るまでの間に取りこぼしの隙間ができない
            let thermalToken = center.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: nil
            ) { _ in
                relay.thermalNotified { SkyThermalLevel(readThermalState()) }
            }
            let lowPowerToken = center.addObserver(
                forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: nil
            ) { _ in
                relay.lowPowerNotified { readLowPowerMode() }
            }
            let memoryToken = center.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
            ) { _ in
                relay.memoryWarned()
            }
            relay.keep([thermalToken, lowPowerToken, memoryToken])
            // 登録の前に読んでから登録が済むまでのすき間で変わった分は、知らせが届かない。
            // 前の値が古いまま残ると、使う側がこの後で読む今の値（たとえば高い）と食い違い、
            // 元に戻ったときに「前と同じ」と見て流さず、使う側が止まったままになる。登録の後で読み直して上書きする（流さない）
            relay.rebaseline(
                thermal: { SkyThermalLevel(readThermalState()) },
                isLowPowerMode: { readLowPowerMode() }
            )
            // 読むのをやめたら、3 つとも外す
            continuation.onTermination = { _ in
                relay.removeObservers(from: center)
            }
        }
    }
}

// MARK: - 1 つの流れの中継

/// 1 つの流れの「前の値」と出口。
/// 温度と低電力の知らせは global queue から同時に来うるので、聞き直す・前の値と比べる・流すを 1 つの鍵の中で行う
/// （鍵の外で流すと、後から来た知らせの値が先に流れて、順が入れ替わりうる）
private final class SkyDeviceConditionsRelay: @unchecked Sendable {
    private let lock = NSLock()
    private let continuation: AsyncStream<SkyDeviceConditionEvent>.Continuation
    /// この流れで最後に渡した温度の段（最初は登録の後で読み直した値）
    private var thermal: SkyThermalLevel
    /// この流れで最後に渡した低電力モード（最初は登録の後で読み直した値）
    private var isLowPowerMode: Bool
    /// 知らせの受け取りの札（外すときに使う）
    private var tokens: [NSObjectProtocol] = []

    init(continuation: AsyncStream<SkyDeviceConditionEvent>.Continuation, thermal: SkyThermalLevel, isLowPowerMode: Bool) {
        self.continuation = continuation
        self.thermal = thermal
        self.isLowPowerMode = isLowPowerMode
    }

    /// 温度の知らせを受けた。聞き直した段が前と違うときだけ流す
    func thermalNotified(_ read: () -> SkyThermalLevel) {
        lock.withLock {
            let now = read()
            guard now != thermal else { return }
            thermal = now
            continuation.yield(.thermalChanged(now))
        }
    }

    /// 低電力の知らせを受けた。聞き直した値が前と違うときだけ流す
    func lowPowerNotified(_ read: () -> Bool) {
        lock.withLock {
            let now = read()
            guard now != isLowPowerMode else { return }
            isLowPowerMode = now
            continuation.yield(.lowPowerChanged(now))
        }
    }

    /// メモリの警告を受けた。来るたびに流す
    func memoryWarned() {
        lock.withLock {
            _ = continuation.yield(.memoryWarning)
        }
    }

    /// 登録の後で、前の値を今の値で上書きする。流さない（使う側は、この後で今の値を読む）。
    /// 鍵の中で読むので、同じときに来た知らせの処理と入り混じらない
    func rebaseline(thermal readThermal: () -> SkyThermalLevel, isLowPowerMode readLowPower: () -> Bool) {
        lock.withLock {
            thermal = readThermal()
            isLowPowerMode = readLowPower()
        }
    }

    /// 受け取りの札を預かる
    func keep(_ newTokens: [NSObjectProtocol]) {
        lock.withLock {
            tokens = newTokens
        }
    }

    /// 受け取りを外す。札は鍵の中で取り出して空にし（札→受け取りの処理→この中継、の輪を切る）、外すのは鍵の外で行う
    func removeObservers(from center: NotificationCenter) {
        let taken: [NSObjectProtocol] = lock.withLock {
            let current = tokens
            tokens = []
            return current
        }
        for token in taken {
            center.removeObserver(token)
        }
    }
}
