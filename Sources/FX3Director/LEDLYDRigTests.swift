import Foundation

/// One simulated transport per search. Keep separate reports to detect cross-lamp writes.
@MainActor private final class RigLink: LEDLYDTransport {
    let devices: [LEDLYDDevice]
    var onDisconnect: ((String) -> Void)?
    var duringConnect: (@MainActor () async -> Void)?
    var failConnect = false, closed = false
    var connections: [LEDLYDDevice] = []
    var writes: [[UInt8]] = []
    var report: [UInt8] = [1, 1, 60, 55, 0, 0, 100, 1, 0, 0]
    var scriptedReads: [[UInt8]] = []

    init(_ devices: [LEDLYDDevice]) { self.devices = devices }
    func scan() async throws -> [LEDLYDDevice] { devices }
    func connect(_ device: LEDLYDDevice) async throws {
        connections.append(device)
        let hook = duringConnect
        duringConnect = nil
        await hook?()
        if failConnect { throw LEDLYDError("Simulated connection failure") }
    }
    func read() async throws -> [UInt8] {
        if !scriptedReads.isEmpty { report = scriptedReads.removeFirst() }
        return report
    }
    func write(_ bytes: [UInt8]) async throws {
        writes.append(bytes)
        report = bytes
    }
    func disconnect() { closed = true }
}

@MainActor extension Tests {
    static func ledlydRig() async -> Bool {
        var ok = true
        func check(_ name: String, _ c: Bool) { print(c ? "ok    LEDLYD rig \(name)" : "FAIL  LEDLYD rig \(name)"); ok = ok && c }
        let a = LEDLYDDevice(id: UUID(), name: "LTF_MWRGB")
        let alias = LEDLYDDevice(id: a.id, name: "Alternate name")
        let b = LEDLYDDevice(id: UUID(), name: a.name)
        let c = LEDLYDDevice(id: UUID(), name: "Bough_Systems")
        var links: [RigLink] = []
        let rig = LEDLYDRig {
            LEDLYDController(makeTransport: {
                let link = RigLink([a, alias, b, c])
                links.append(link)
                return link
            }, settleDelay: 0, retryDelays: [0])
        }
        check("idle until a search", links.isEmpty && rig.lamps.isEmpty && rig.selected == nil)
        await rig.scan()
        guard let firstLink = links.last else { return false }
        check("deduplicates by device ID while keeping same-named lamps", rig.available == [a, b, c])
        await rig.add(LEDLYDDevice(id: UUID(), name: a.name))
        check("rejects unknown devices", firstLink.connections.isEmpty && rig.lamps.isEmpty)

        // Finish B's connection while A is still waiting. No scheduling or sleep needed.
        firstLink.duringConnect = {
            check("exposes the connecting row", rig.selected?.phase == .connecting && rig.selected?.device == a)
            await rig.scan()
            await rig.add(a)
            await rig.add(alias)
            check("reserves a pending device across searches", rig.available == [b, c] && rig.lamps.count == 1)
            links.last?.report[0] = 2
            await rig.add(b)
            check("second lamp connects independently", rig.lamps.first?.phase == .connecting && rig.selected?.phase == .ready)
        }
        await rig.add(a)
        guard rig.lamps.count == 2, let first = rig.lamps.first, let second = rig.lamps.last,
              let secondLink = links.last else { return false }
        check("late connection keeps the newer selection", rig.selected === second && first.phase == .ready && first.id != second.id)
        check("adding lights never writes", firstLink.connections == [a] && secondLink.connections == [b] && links.allSatisfy { $0.writes.isEmpty })

        let warm = LEDLYDSetting(brightness: 40, kelvin: 3200)
        let blue = LEDLYDSetting(brightness: 75, hue: 230, saturation: 80)
        check("one colour lamp never unlocks another", second.supportsColour && !first.supportsColour && first.adjust(blue) == nil)
        let one = first.adjust(warm), two = second.adjust(blue)
        check("both workers can run", first.phase == .updating && second.phase == .updating && one != nil && two != nil)
        await one?.value
        await two?.value
        check("each lamp verifies only its own edit", first.reading?.setting == warm && second.reading?.setting == blue &&
              firstLink.writes.count == 1 && secondLink.writes.count == 1)

        // A passes preflight, then reports two different brightness levels below the request.
        var interim = firstLink.report, actual = firstLink.report
        interim[2] = 51
        actual[2] = 57
        firstLink.scriptedReads = [firstLink.report, interim, actual]
        await first.adjust(.init(brightness: 60, kelvin: 3200))?.value
        let reported = LEDLYDSetting(brightness: 57, kelvin: 3200)
        check("mismatch automatically refreshes only the affected lamp",
              first.phase == .ready && first.usingLampReading && first.reading?.setting == reported && first.target == reported &&
              !firstLink.closed && firstLink.writes.count == 2 && second.phase == .ready &&
              second.reading?.setting == blue && secondLink.writes.count == 1)
        let dimBlue = LEDLYDSetting(brightness: 65, hue: 230, saturation: 80)
        await second.adjust(dimBlue)?.value
        check("other lamp still accepts edits while the first shows its reported value",
              first.phase == .ready && first.usingLampReading && firstLink.writes.count == 2 && second.phase == .ready &&
              second.reading?.setting == dimBlue && secondLink.writes.count == 2 && !secondLink.closed)
        firstLink.report[2] = 56
        await first.refresh()
        check("refresh updates the displayed value without resending or reconnecting",
              first.phase == .ready && first.error == nil && first.reading?.brightness == 56 && first.target.brightness == 56 &&
              !firstLink.closed && firstLink.connections == [a] && firstLink.writes.count == 2)

        await rig.scan()
        guard let failing = links.last else { return false }
        failing.failConnect = true
        await rig.add(c)
        guard let failed = rig.selected else { return false }
        check("failed connection leaves an identifiable row", failed.device == c && failed.error != nil && failing.closed && rig.lamps.count == 3)
        await rig.scan()
        guard let search = links.last else { return false }
        check("failed row still reserves its device", rig.available.isEmpty)
        rig.remove(failed)
        check("removing failed row allows retry", rig.available == [c] && rig.selected === second)
        rig.cancelScan()
        check("cancelling search leaves lamps alone", search.closed && rig.available.isEmpty && first.phase == .ready && second.phase == .ready)

        firstLink.onDisconnect?("Lost connection")
        check("one lost connection leaves the other lamp live", first.device == a && first.error != nil && second.reading?.setting == dimBlue && !secondLink.closed)
        rig.remove(first)
        check("removing another row preserves selection", rig.selected === second && rig.lamps.count == 1)
        await rig.scan()
        guard let replacement = links.last else { return false }
        await rig.add(a)
        check("re-added lamp gets a fresh session", rig.selected?.device == a && rig.selected?.id != first.id && replacement.writes.isEmpty)
        await rig.scan()
        guard let openSearch = links.last else { return false }
        let pending = second.adjust(.init(brightness: 50, hue: 230, saturation: 80))
        rig.disconnectAll()
        await pending?.value
        check("disconnect all cancels edits, lamps and search", pending != nil && openSearch.closed && replacement.closed && secondLink.closed &&
              secondLink.writes.count == 2 && rig.lamps.isEmpty && rig.selectedID == nil && rig.scanner.phase == .idle)
        return ok
    }
}
