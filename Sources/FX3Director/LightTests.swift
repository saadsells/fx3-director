import Foundation
import Network

/// A stand-in for the amaran app: one light that remembers what it was told.
final class FakeAmaran: @unchecked Sendable {
    private var l: NWListener!; private let q = DispatchQueue(label: "fake")
    private var sleep = true, intensity = 200, cct = 6500
    func start() async -> Int {
        let p = NWParameters.tcp
        p.requiredInterfaceType = .loopback
        p.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
        l = try! NWListener(using: p)
        l.newConnectionHandler = { c in c.start(queue: self.q); self.next(c) }
        return await withCheckedContinuation { k in
            l.stateUpdateHandler = { if case .ready = $0 { k.resume(returning: Int(self.l.port!.rawValue)) } }
            l.start(queue: q)
        }
    }
    private func next(_ c: NWConnection) {
        c.receiveMessage { d, _, _, e in
            guard let d, e == nil, let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
            let type = m["type"] as! String, a = m["args"] as? [String: Any] ?? [:], node = m["node_id"] as? String
            var data: Any = [String: Any](), code = 0
            switch type {
            case "get_device_list": data = ["data": [["node_id": "400J5-F2C008", "name": "Key light"], ["node_id": "b22a5c87949e41e495adacda9baac379", "name": "All"]]]
            case "get_node_config": data = ["node_id": node!, "data": ["product_cct_min": 2700, "product_cct_max": 6500, "hsi_support": true]]
            case "get_intensity": data = self.intensity
            case "get_cct": data = self.cct
            case "set_hsi": self.intensity = a["intensity"] as! Int
            case "get_sleep": data = self.sleep
            case "set_sleep": self.sleep = a["sleep"] as! Bool
            case "set_intensity": self.intensity = a["intensity"] as! Int
            case "set_cct": self.cct = a["cct"] as! Int; if let i = a["intensity"] as? Int { self.intensity = i }
            default: code = 1
            }
            func out(_ o: [String: Any]) {
                let x = NWConnection.ContentContext(identifier: "t", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
                c.send(content: try! JSONSerialization.data(withJSONObject: o), contentContext: x, completion: .idempotent)
            }
            out(["event": "status_push"]) // noise the client must ignore
            out(["code": code, "message": code == 0 ? "OK" : "unknown", "request": ["type": type], "data": ["type": type, "data": data]])
            self.next(c)
        }
    }
}

extension Tests {
    static func lights() async -> Bool {
        var ok = true
        func check(_ n: String, _ c: Bool) { print(c ? "ok    \(n)" : "FAIL  \(n)"); ok = ok && c }
        let fake = FakeAmaran(), a = Amaran()
        a.fixedPort = await fake.start()
        await a.connect()
        check("finds the light, skips groups", a.lights.count == 1 && a.lights.first?.name == "Key light" && a.state == .ready)
        check("reads its state", a.lights.first?.on == false && a.lights.first?.brightness == 20 && a.lights.first?.kelvin == 6500)
        let l = try? await a.set("400J5-F2C008", on: true, brightness: 45, kelvin: 3200)
        check("on, brightness and kelvin read back", l?.on == true && l?.brightness == 45 && l?.kelvin == 3200)
        let m = try? await a.set("400J5-F2C008", kelvin: 9000)
        check("kelvin kept in the light's range", m?.kelvin == 6500 && m?.brightness == 45)
        let h = try? await a.set("400J5-F2C008", brightness: 10, hue: 30, saturation: 60)
        check("colour", h?.hue == 30 && h?.saturation == 60 && h?.brightness == 10)
        return ok
    }

    /// `--lighttest`: steps the real light while the real camera watches with fixed settings, then restores it.
    static func realLight() async -> Bool {
        let f = FrameStore(), cam = Camera(frames: f), a = Amaran()
        cam.start(); await a.connect()
        for _ in 0..<75 where !cam.isReady { try? await Task.sleep(for: .milliseconds(200)) }
        guard cam.isReady, let was = a.lights.first else { print("camera \(cam.link), lights \(a.state)"); return false }
        try? await Task.sleep(for: .seconds(2))
        print("light: \(was)")
        var seen: [String: FrameStats] = [:]
        for (n, b, k, h, s) in [("8% 5500K", 8.0, 5500, 0, 0), ("30% 5500K", 30, 5500, 0, 0), ("60% 5500K", 60, 5500, 0, 0), ("30% 2700K", 30, 2700, 0, 0), ("30% blue 100", 30, 5500, 230, 100), ("30% orange 100", 30, 5500, 25, 100)] {
            do {
                let g = try await a.set(was.id, on: true, brightness: b, kelvin: k, hue: h, saturation: s)
                try? await Task.sleep(for: .milliseconds(1300))
                seen[n] = f.live.flatMap(FrameStats.init)
                print("\(n): light says \(g.brightness ?? -1)% \(g.kelvin ?? 0)K | camera \(seen[n].map { String(format: "brightness %.0f RGB %.0f/%.0f/%.0f", $0.mean, $0.r, $0.g, $0.b) } ?? "no frame")")
            } catch { print("\(n): \(error.localizedDescription)") }
        }
        let back = try? await a.set(was.id, on: was.on, brightness: was.brightness, kelvin: was.kelvin)
        print("restored: \(back?.brightness ?? -1)% \(back?.kelvin ?? 0)K on=\(back?.on ?? false)")
        cam.shutdown(); try? await Task.sleep(for: .seconds(1))
        return (seen["60% 5500K"]?.mean ?? 0) > (seen["8% 5500K"]?.mean ?? 999)
    }
}
