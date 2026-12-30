import Foundation
import Combine

/// Each lamp keeps the transport that discovered it. Searching again cannot
/// interrupt a connection, change a light or share another lamp's pending edits.
@MainActor final class LEDLYDRig: ObservableObject {
    @Published private(set) var lamps: [LEDLYDController] = []
    @Published private(set) var scanner: LEDLYDController
    @Published var selectedID: UUID?
    private let makeController: @MainActor () -> LEDLYDController

    init(makeController: @escaping @MainActor () -> LEDLYDController) {
        self.makeController = makeController
        scanner = makeController()
    }

    var selected: LEDLYDController? { lamps.first { $0.id == selectedID } }

    var available: [LEDLYDDevice] {
        guard scanner.phase == .choosing else { return [] }
        // A failed row still owns its device until the user removes it.
        var seen = Set(lamps.compactMap { $0.device?.id })
        return scanner.devices.filter { seen.insert($0.id).inserted }
    }

    func scan() async {
        // scan() creates a fresh transport, even when repeating a search.
        await scanner.scan()
    }

    func add(_ device: LEDLYDDevice) async {
        guard available.contains(device) else { return }
        let lamp = scanner
        scanner = makeController()
        lamps.append(lamp)
        selectedID = lamp.id
        // Publish the row before waiting. A second lamp can connect in the meantime.
        await lamp.connect(device)
    }

    func remove(_ lamp: LEDLYDController) {
        guard let index = lamps.firstIndex(where: { $0 === lamp }) else { return }
        lamp.disconnect()
        lamps.remove(at: index)
        if selectedID == lamp.id { selectedID = lamps.last?.id }
    }

    func cancelScan() { scanner.disconnect() }

    func disconnectAll() {
        cancelScan()
        for lamp in lamps { lamp.disconnect() }
        lamps.removeAll()
        selectedID = nil
    }
}
