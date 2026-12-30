import Foundation
import CoreBluetooth

@MainActor private final class RecoveryLink: LEDLYDReconnectable {
    // A fresh scan would return a different device with the same name.
    let advertised = LEDLYDDevice(id: UUID(), name: "LTF_MWRGB")
    var onDisconnect: ((String) -> Void)?
    var onLinkLoss: ((String) -> Void)?
    var duringReconnect: (() -> Void)?
    var duringWrite: (() -> Void)?
    var reconnectError: Error?
    var loseRead: Int?, loseWrite = false
    var scans = 0, reads = 0, closed = false
    var connections: [LEDLYDDevice] = [], reconnections: [LEDLYDDevice] = []
    var writes: [[UInt8]] = []
    var report: [UInt8] = [1, 1, 60, 55, 0, 0, 100, 1, 0, 0]

    func scan() async throws -> [LEDLYDDevice] { scans += 1; return [advertised] }
    func connect(_ device: LEDLYDDevice) async throws { connections.append(device) }
    func reconnect(_ device: LEDLYDDevice) async throws {
        reconnections.append(device)
        duringReconnect?()
        if let reconnectError { throw reconnectError }
    }
    func read() async throws -> [UInt8] {
        reads += 1
        if reads == loseRead { throw LEDLYDLinkLoss("Read interrupted") }
        return report
    }
    func write(_ bytes: [UInt8]) async throws {
        writes.append(bytes)
        duringWrite?()
        if loseWrite { throw LEDLYDLinkLoss("Write interrupted") }
        report = bytes
    }
    func disconnect() { closed = true }
}

@MainActor private final class RecoveryRun {
    let original = RecoveryLink()
    var links: [RecoveryLink] = []
    var prepare: ((RecoveryLink, Int) -> Void)?

    func connected() async -> LEDLYDController {
        let c = LEDLYDController(makeTransport: { [self] in
            let link = links.isEmpty ? original : RecoveryLink()
            if !links.isEmpty {
                link.report = [1, 1, 41, 38, 0, 0, 100, 1, 0, 77]
                prepare?(link, links.count)
            }
            links.append(link)
            return link
        }, settleDelay: 0, retryDelays: [0, 0], reconnectDelays: [0, 0])
        await c.scan()
        await c.connect(original.advertised)
        return c
    }

    var sameDeviceOnly: Bool {
        original.scans == 1 && original.connections == [original.advertised] && original.reconnections.isEmpty &&
        links.dropFirst().allSatisfy { $0.scans == 0 && $0.connections.isEmpty && $0.reconnections == [original.advertised] }
    }
}

@MainActor extension Tests {
    static func ledlydRecovery() async -> Bool {
        var ok = true
        func check(_ name: String, _ c: Bool) { print(c ? "ok    LEDLYD \(name)" : "FAIL  LEDLYD \(name)"); ok = ok && c }
        @MainActor func settle(_ c: LEDLYDController) async {
            let until = ContinuousClock.now + .seconds(1)
            while c.phase == .reconnecting && ContinuousClock.now < until { await Task.yield() }
        }
        let fresh = LEDLYDSetting(brightness: 41, kelvin: 3800)
        let edit = LEDLYDSetting(brightness: 35, kelvin: 4600)
        func att(_ code: CBATTError.Code) -> NSError { NSError(domain: CBATTErrorDomain, code: code.rawValue) }
        check("a busy lamp can recover but permission errors are terminal",
              !LEDLYDBluetooth.refused(att(.prepareQueueFull)) && !LEDLYDBluetooth.refused(att(.insufficientResources)) &&
              LEDLYDBluetooth.refused(att(.writeNotPermitted)) && LEDLYDBluetooth.refused(att(.insufficientAuthorization)))
        do {
            let run = RecoveryRun(), c = await run.connected()
            let lost = run.original.onLinkLoss, closed = run.original.onDisconnect
            lost?("Out of range")
            check("reconnecting blocks new edits", c.phase == .reconnecting && c.adjust(edit) == nil)
            await settle(c)
            let link = run.links.last
            check("idle loss reconnects by identifier and reads fresh values without a write",
                  run.links.count == 2 && run.original.closed && run.sameDeviceOnly && link?.reads == 1 &&
                  link?.writes.isEmpty == true && c.phase == .ready && c.target == fresh && c.reading?.setting == fresh && c.usingLampReading)
            lost?("Late loss")
            closed?("Late disconnect")
            check("old callbacks cannot close the replacement", c.phase == .ready && c.error == nil && link?.closed == false)
            await c.adjust(edit)?.value
            check("fresh edit uses the replacement's report", c.reading?.setting == edit && run.original.writes.isEmpty &&
                  link?.writes == [[1, 1, 35, 46, 0, 0, 100, 1, 0, 77]])
        }
        for (stage, read, writes) in [("refresh", 2, 0), ("preflight", 2, 0), ("write", 0, 1), ("verification", 3, 1)] {
            let run = RecoveryRun(), c = await run.connected()
            run.original.loseRead = read
            run.original.loseWrite = stage == "write"
            run.original.duringWrite = { [weak c] in c?.adjust(.init(brightness: 70, kelvin: 3200)) }
            if stage == "refresh" { await c.refresh() } else { await c.adjust(edit)?.value }
            await settle(c)
            check("loss during \(stage) drops all pending commands", run.original.writes.count == writes &&
                  run.links.count == 2 && run.sameDeviceOnly && run.links.last?.writes.isEmpty == true &&
                  c.phase == .ready && c.error == nil && c.target == fresh && c.reading?.setting == fresh)
        }
        do {
            let run = RecoveryRun(), c = await run.connected()
            run.prepare = { link, n in if n == 1 { link.loseRead = 1 } }
            run.original.onLinkLoss?("Link lost")
            await settle(c)
            check("loss on the first recovery read uses a new transport for the second attempt",
                  run.links.count == 3 && run.sameDeviceOnly && run.links[1].closed && c.phase == .ready && c.target == fresh)
        }
        for terminal in [false, true] {
            let run = RecoveryRun(), c = await run.connected()
            run.prepare = { link, _ in
                link.duringReconnect = { [weak link] in
                    if terminal { link?.onDisconnect?("Bluetooth off") }
                    else { link?.onLinkLoss?("Signal lost") }
                }
            }
            run.original.onLinkLoss?("Link lost")
            await settle(c)
            check(terminal ? "Bluetooth off cancels the remaining attempts" : "a loss callback during recovery cannot restart the budget",
                  run.links.count == (terminal ? 2 : 3) && c.phase == .idle && c.canReconnect == !terminal &&
                  run.links.dropFirst().allSatisfy { $0.reads == 0 && $0.writes.isEmpty && $0.closed })
        }
        do {
            let run = RecoveryRun(), c = await run.connected()
            run.prepare = { [weak c] link, _ in link.duringReconnect = { c?.disconnect() } }
            run.original.onLinkLoss?("Link lost")
            await settle(c)
            check("disconnect cancels recovery and ignores late success", run.links.count == 2 && run.links.last?.closed == true &&
                  c.phase == .idle && c.reading == nil && c.error == nil && run.links.allSatisfy { $0.writes.isEmpty })
        }
        for terminal in [false, true] {
            let run = RecoveryRun(), c = await run.connected()
            run.prepare = { link, _ in
                if terminal { link.reconnectError = LEDLYDError("Unavailable") }
                else { link.reconnectError = LEDLYDLinkLoss("Still out of range") }
            }
            run.original.onLinkLoss?("Link lost")
            await settle(c)
            check(terminal ? "terminal error stops retries immediately" : "recovery stops at the attempt limit",
                  run.links.count == (terminal ? 2 : 3) && run.sameDeviceOnly && c.phase == .idle && c.error != nil &&
                  run.links.allSatisfy { $0.closed && $0.writes.isEmpty })
            if !terminal {
                run.prepare = nil
                c.retryConnection()
                await settle(c)
                check("manual retry after exhaustion reads the same lamp without writing",
                      run.links.count == 4 && run.sameDeviceOnly && c.phase == .ready && c.target == fresh &&
                      c.error == nil && run.links.last?.writes.isEmpty == true)
            }
        }
        return ok
    }
}
