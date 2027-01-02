// Whoop.swift – Whoop-Band direkt per Bluetooth (ohne Whoop-App, ohne Abo)
//
// Etappe 1: koppeln + Live-Puls + Akku + Firmware. Etappe 2: Verlauf holen (WhoopHistory.swift).
// Protokoll nach den Community-Projekten NOOP (muftiarfan/noop) und openwhoop (Spezifikation aus b-nnett/goose),
// hier eigenständig neu geschrieben:
//   - Whoop 5.0/MG: Service fd4b0001-…, Befehle an fd4b0002 (immer .withResponse), Notifies fd4b0003/4/5/7
//   - Whoop 4.0:    Service 61080001-… (hier nur Standard-Puls 2A37, eigenes Protokoll später)
//   - Frame: aa 01 | len u16 LE | 00 01 | CRC16-Modbus(Header 0..<6) | Payload (auf 4 aufgefüllt) | CRC32(Payload)
//   - Live-Puls: cmd 3 [1] (Realtime-HR an) + cmd 63 [1]; BPM kommt als Paket-Typ 40, k=10, Byte 17
//   - Das Band hat nur EINEN Bluetooth-Platz: läuft die Whoop-App, kommen leere Daten.

import SwiftUI
import CoreBluetooth
#if canImport(UIKit)
import UIKit
#endif

enum WhoopProto {
    static let service5 = CBUUID(string: "fd4b0001-cce1-4033-93ce-002d5875f58a")
    static let command5 = CBUUID(string: "fd4b0002-cce1-4033-93ce-002d5875f58a")
    static let notify5: Set<CBUUID> = Set(["fd4b0003", "fd4b0004", "fd4b0005", "fd4b0007"].map { CBUUID(string: "\($0)-cce1-4033-93ce-002d5875f58a") })
    static let service4 = CBUUID(string: "61080001-8d6d-82b8-614a-1c8cb0f8dcc6")
    static let hrService = CBUUID(string: "180D")
    static let hrChar = CBUUID(string: "2A37")
    static let batteryService = CBUUID(string: "180F")
    static let batteryChar = CBUUID(string: "2A19")
    static let infoService = CBUUID(string: "180A")
    static let modelChar = CBUUID(string: "2A24")
    static let firmwareChar = CBUUID(string: "2A26")

    // Befehle (Paket-Typ 35)
    static let cmdHello: UInt8 = 145
    static let cmdRealtimeHR: UInt8 = 3
    static let cmdR10R11Realtime: UInt8 = 63
    static let cmdSendHistory: UInt8 = 22
    static let cmdGetDataRange: UInt8 = 34
    static let cmdSetClock: UInt8 = 10
    static let cmdHistoryResult: UInt8 = 23

    nonisolated static func crc16Modbus(_ b: some Sequence<UInt8>) -> UInt16 {
        var c: UInt16 = 0xFFFF
        for x in b {
            c ^= UInt16(x)
            for _ in 0..<8 { c = (c & 1) != 0 ? (c >> 1) ^ 0xA001 : c >> 1 }
        }
        return c
    }

    nonisolated static func crc32(_ b: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for x in b {
            c ^= UInt32(x)
            for _ in 0..<8 { c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB8_8320 : c >> 1 }
        }
        return ~c
    }

    /// Befehls-Frame für Whoop 5.0. hello(seq 1) ergibt aa0108000001e671 23019101 363e5c8d.
    nonisolated static func commandFrame(seq: UInt8, cmd: UInt8, data: [UInt8]) -> Data {
        var payload: [UInt8] = [35, seq, cmd] + data
        while payload.count % 4 != 0 { payload.append(0) }
        let len = UInt16(payload.count + 4)
        var head: [UInt8] = [0xAA, 0x01, UInt8(len & 0xFF), UInt8(len >> 8), 0x00, 0x01]
        let h = crc16Modbus(head)
        head += [UInt8(h & 0xFF), UInt8(h >> 8)]
        let p = crc32(payload)
        return Data(head + payload + [UInt8(p & 0xFF), UInt8((p >> 8) & 0xFF), UInt8((p >> 16) & 0xFF), UInt8(p >> 24)])
    }

    /// Sammelt Notify-Bytes und gibt vollständige Payloads zurück (Header-CRC geprüft, bei Fehler Neusuche ab nächstem 0xAA).
    nonisolated struct Deframer {
        private var buf: [UInt8] = []
        /// Für die Diagnose: verworfene Bytes und erkannte Frames
        private(set) var dropped = 0
        private(set) var frames = 0

        mutating func push(_ d: Data) -> [[UInt8]] {
            buf += d
            var out: [[UInt8]] = []
            while true {
                guard let start = buf.firstIndex(of: 0xAA) else { dropped += buf.count; buf.removeAll(); break }
                if start > 0 { dropped += start; buf.removeFirst(start) }
                guard buf.count >= 8 else { break }
                let crc = UInt16(buf[6]) | UInt16(buf[7]) << 8
                guard crc16Modbus(buf[0..<6]) == crc else { dropped += 1; buf.removeFirst(); continue }
                let len = Int(buf[2]) | Int(buf[3]) << 8
                guard len >= 4, len < 65_536 else { dropped += 1; buf.removeFirst(); continue }
                guard buf.count >= 8 + len else { break }
                out.append(Array(buf[8..<(8 + len - 4)]))
                frames += 1
                buf.removeFirst(8 + len)
            }
            if buf.count > 140_000 { dropped += buf.count; buf.removeAll() }
            return out
        }
    }
}

@Observable
final class WhoopBand: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = WhoopBand()
    private static let savedKey = "whoop.peripheral"

    enum State: Equatable { case off, idle, scanning, connecting, connected, failed(String) }

    var state: State = .idle
    var bpm: Int? = nil
    var bpmAt: Date? = nil
    /// letzter bekannter Akkustand, bleibt nach dem Trennen gespeichert (Übersicht zeigt ihn immer)
    var battery: Int? = UserDefaults.standard.object(forKey: "whoop.battery") as? Int
    var firmware: String? = nil
    var model: String? = nil
    var name: String? = nil
    var generation: String? = nil
    var sessionMin: Int? = nil
    var sessionMax: Int? = nil
    var log: [String] = []
    var syncing = false
    var clockDrift: Int? = nil

    var hasSavedBand: Bool { UserDefaults.standard.string(forKey: Self.savedKey) != nil }

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var commandChar: CBCharacteristic?
    @ObservationIgnored private var deframers: [CBUUID: WhoopProto.Deframer] = [:]
    @ObservationIgnored private var framedChars: Set<CBUUID> = []
    @ObservationIgnored private var charNotes: [CBUUID: (n: Int, bytes: Int)] = [:]
    @ObservationIgnored private var clockSetThisConnection = false
    @ObservationIgnored private var seq: UInt8 = 0
    @ObservationIgnored private var helloSent = false
    @ObservationIgnored private var wantConnect = false
    @ObservationIgnored private var lastHistAt = Date.distantPast
    @ObservationIgnored private var historyBlocks = 0
    @ObservationIgnored private var seenTypes: Set<UInt8> = []

    // MARK: Steuerung

    func connect() {
        wantConnect = true
        if central == nil { central = CBCentralManager(delegate: self, queue: nil) }   // startet in centralManagerDidUpdateState
        else { startIfReady() }
    }

    func disconnect() {
        wantConnect = false
        central?.stopScan()
        if let p = peripheral {
            if let c = commandChar {   // Live-Puls am Band wieder aus (spart Akku)
                write(c, on: p, cmd: WhoopProto.cmdR10R11Realtime, data: [0])
                write(c, on: p, cmd: WhoopProto.cmdRealtimeHR, data: [0])
            }
            central?.cancelPeripheralConnection(p)
        }
        state = .idle
    }

    /// Etappe 2: gespeicherten Verlauf vom Band holen (siehe WhoopHistory.swift)
    func syncHistory() {
        guard let p = peripheral, let c = commandChar, !syncing else { return }
        syncing = true
        setScreenAwake(true)   // iOS pausiert Bluetooth, wenn der Bildschirm ausgeht → Sync bricht ab
        historyBlocks = 0
        lastHistAt = .now
        WhoopHistory.shared.begin()
        seenTypes = []
        // Live-Stream während des Syncs aus (goose: Sensor-Streams stören den History-Transfer)
        write(c, on: p, cmd: WhoopProto.cmdR10R11Realtime, data: [0])
        write(c, on: p, cmd: WhoopProto.cmdRealtimeHR, data: [0])
        fixClockIfNeeded()
        write(c, on: p, cmd: WhoopProto.cmdGetDataRange, data: [])   // Vorabfrage, Antwort landet im Protokoll
        write(c, on: p, cmd: WhoopProto.cmdSendHistory, data: [])
        note("Verlauf angefordert …")
        Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(2))
                guard let self, self.syncing else { return }
                if Date.now.timeIntervalSince(self.lastHistAt) > 45 { self.finishSync("Band sendet nichts mehr") }
            }
        }
    }

    private func finishSync(_ reason: String) {
        guard syncing else { return }
        syncing = false
        setScreenAwake(false)
        for (u, cn) in charNotes.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            let d = deframers[u]
            WhoopHistory.shared.noteDiag("kanal \(u.uuidString.prefix(8).lowercased()): \(cn.n) Meldungen, \(cn.bytes) B, \(d?.frames ?? 0) Frames, \(d?.dropped ?? 0) B verworfen")
        }
        let summary = WhoopHistory.shared.commit()
        note("\(reason): \(summary)")
        if let p = peripheral, let c = commandChar, p.state == .connected {   // Live-Puls wieder an
            write(c, on: p, cmd: WhoopProto.cmdRealtimeHR, data: [1])
            write(c, on: p, cmd: WhoopProto.cmdR10R11Realtime, data: [1])
        }
    }

    private func setScreenAwake(_ on: Bool) {
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = on
        #endif
    }

    /// Band-Uhr stellen, wenn sie falsch geht (z. B. Jahr 2000 nach langer Zeit ohne Whoop-App).
    /// Die alte Abweichung wird gemerkt, damit schon gespeicherte Daten richtig eingeordnet werden.
    private func fixClockIfNeeded() {
        guard let p = peripheral, let c = commandChar, !clockSetThisConnection else { return }
        // Abweichung bekannt und klein → nichts tun. Unbekannt (kein k10-Paket) → trotzdem stellen, iPhone-Zeit stimmt.
        if let d = clockDrift, abs(d) <= 30 { return }
        clockSetThisConnection = true
        let d = clockDrift ?? 0
        if clockDrift != nil { UserDefaults.standard.set(d, forKey: WhoopHistory.rtcOffsetKey) }
        let now = UInt32(Date.now.timeIntervalSince1970)
        let b: [UInt8] = [UInt8(now & 0xFF), UInt8((now >> 8) & 0xFF), UInt8((now >> 16) & 0xFF), UInt8(now >> 24), 0, 0, 0, 0]
        write(c, on: p, cmd: WhoopProto.cmdSetClock, data: b)   // SET_CLOCK: u32 Sekunden + u32 Sub-Sekunden (LE)
        note(clockDrift == nil ? "Band-Uhr gestellt" : "Band-Uhr gestellt (lag \(d) s daneben)")
        clockDrift = nil   // wird mit dem nächsten Live-Puls neu gemessen
        WhoopHistory.shared.clockDrift = nil
    }

    /// Gespeichertes Band vergessen (danach neu suchen)
    func forget() {
        disconnect()
        UserDefaults.standard.removeObject(forKey: Self.savedKey)
        peripheral = nil
        name = nil; firmware = nil; model = nil; battery = nil; UserDefaults.standard.removeObject(forKey: "whoop.battery"); generation = nil; bpm = nil
    }

    private func startIfReady() {
        guard wantConnect, let central, central.state == .poweredOn else { return }
        if let p = peripheral, p.state == .connected || p.state == .connecting { return }
        if let s = UserDefaults.standard.string(forKey: Self.savedKey), let id = UUID(uuidString: s),
           let p = central.retrievePeripherals(withIdentifiers: [id]).first {
            note("Verbinde mit gespeichertem Band …")
            attach(p)
            return
        }
        note("Suche Whoop-Band …")
        state = .scanning
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    private func attach(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        name = p.name ?? name
        state = .connecting
        helloSent = false
        commandChar = nil
        deframers = [:]
        framedChars = []
        charNotes = [:]
        clockSetThisConnection = false
        central?.connect(p, options: nil)
    }

    private func note(_ s: String) {
        log.append(s)
        if log.count > 40 { log.removeFirst(log.count - 40) }
    }

    private func nextSeq() -> UInt8 {
        seq = seq == 255 ? 1 : seq + 1
        return seq
    }

    private func write(_ c: CBCharacteristic, on p: CBPeripheral, cmd: UInt8, data: [UInt8]) {
        p.writeValue(WhoopProto.commandFrame(seq: nextSeq(), cmd: cmd, data: data), for: c, type: .withResponse)
    }

    private func startLiveHR() {
        guard let p = peripheral, let c = commandChar else { return }
        if !helloSent {
            helloSent = true
            write(c, on: p, cmd: WhoopProto.cmdHello, data: [1])
        }
        write(c, on: p, cmd: WhoopProto.cmdRealtimeHR, data: [1])
        write(c, on: p, cmd: WhoopProto.cmdR10R11Realtime, data: [1])
        note("Live-Puls angefordert")
        Task { @MainActor [weak self] in   // kurz warten (Live-Paket liefert evtl. die Abweichung), dann Uhr stellen
            try? await Task.sleep(for: .seconds(2))
            guard let self, !self.syncing else { return }
            self.fixClockIfNeeded()
        }
    }

    private func setBPM(_ v: Int) {
        guard (25...240).contains(v) else { return }
        bpm = v
        bpmAt = .now
        sessionMin = min(sessionMin ?? v, v)
        sessionMax = max(sessionMax ?? v, v)
        WhoopHistory.shared.addLive(v)
    }

    // MARK: CBCentralManagerDelegate (queue: nil → Main-Thread)

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn:
                if state == .off { state = .idle }
                startIfReady()
            case .unauthorized: state = .failed("Bluetooth nicht erlaubt – Einstellungen → Pulse → Bluetooth")
            case .poweredOff: state = .off
            case .unsupported: state = .failed("Bluetooth nicht verfügbar")
            default: break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        MainActor.assumeIsolated {
            let n = advName ?? peripheral.name ?? ""
            let isWhoop = services.contains(WhoopProto.service5) || services.contains(WhoopProto.service4) || n.uppercased().contains("WHOOP")
            guard isWhoop, state == .scanning else { return }
            central.stopScan()
            name = n.isEmpty ? "WHOOP" : n
            note("Gefunden: \(name ?? "WHOOP") (\(RSSI) dBm)")
            attach(peripheral)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.savedKey)
            note("Verbunden, lese Dienste …")
            peripheral.discoverServices(nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let msg = error?.localizedDescription ?? "Verbindung fehlgeschlagen"
        MainActor.assumeIsolated { state = .failed(msg); note(msg) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let msg = error?.localizedDescription
        MainActor.assumeIsolated {
            commandChar = nil
            helloSent = false
            finishSync("Verbindung weg")
            note("Getrennt" + (msg.map { ": \($0)" } ?? ""))
            if wantConnect {   // Band kurz weg (Reichweite) → einmal neu verbinden, iOS wartet von selbst
                state = .connecting
                central.connect(peripheral, options: nil)
            } else {
                state = .idle
            }
        }
    }

    // MARK: CBPeripheralDelegate

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for s in peripheral.services ?? [] {
                if s.uuid == WhoopProto.service5 { generation = "Whoop 5.0 / MG" }
                if s.uuid == WhoopProto.service4 { generation = generation ?? "Whoop 4.0" }
                peripheral.discoverCharacteristics(nil, for: s)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error {
            let msg = error.localizedDescription
            MainActor.assumeIsolated { note("Fehler \(service.uuid): \(msg)") }
            return
        }
        MainActor.assumeIsolated {
            for c in service.characteristics ?? [] {
                switch c.uuid {
                case WhoopProto.command5: commandChar = c
                case WhoopProto.hrChar, WhoopProto.batteryChar:
                    peripheral.setNotifyValue(true, for: c)
                    peripheral.readValue(for: c)
                case WhoopProto.firmwareChar, WhoopProto.modelChar:
                    peripheral.readValue(for: c)
                default:
                    // alle meldenden Kanäle des Whoop-Dienstes abonnieren, nicht nur die bekannten
                    if service.uuid == WhoopProto.service5 || WhoopProto.notify5.contains(c.uuid),
                       c.properties.contains(.notify) || c.properties.contains(.indicate) {
                        framedChars.insert(c.uuid)
                        peripheral.setNotifyValue(true, for: c)
                    }
                }
                if c.uuid == WhoopProto.command5, c.properties.contains(.notify) || c.properties.contains(.indicate) {
                    framedChars.insert(c.uuid)
                    peripheral.setNotifyValue(true, for: c)
                }
            }
            if commandChar != nil, state != .connected {
                state = .connected
                // Hello erst nach dem Abonnieren: kurze Pause, damit die Notifies aktiv sind
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(500))
                    self?.startLiveHR()
                }
            } else if service.uuid == WhoopProto.hrService, state != .connected {
                state = .connected   // Whoop 4.0: zumindest Standard-Puls
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard let error else { return }
        let msg = "Abo \(characteristic.uuid.uuidString.prefix(8)): \(error.localizedDescription)"
        MainActor.assumeIsolated { note(msg) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let error else { return }
        let msg = "Schreiben: \(error.localizedDescription)"
        MainActor.assumeIsolated { note(msg) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let v = characteristic.value, !v.isEmpty else { return }
        let uuid = characteristic.uuid
        MainActor.assumeIsolated { handle(uuid, v) }
    }

    private func handle(_ uuid: CBUUID, _ v: Data) {
        let b = [UInt8](v)
        switch uuid {
        case WhoopProto.hrChar:   // Standard-Puls: Flags-Bit 0 → 16 Bit
            if b.count >= 2 { setBPM(b[0] & 1 == 0 ? Int(b[1]) : (b.count >= 3 ? Int(b[1]) | Int(b[2]) << 8 : 0)) }
        case WhoopProto.batteryChar:
            battery = Int(b[0])
            UserDefaults.standard.set(Int(b[0]), forKey: "whoop.battery")
        case WhoopProto.firmwareChar: firmware = String(decoding: b, as: UTF8.self).trimmingCharacters(in: .controlCharacters)
        case WhoopProto.modelChar: model = String(decoding: b, as: UTF8.self).trimmingCharacters(in: .controlCharacters)
        default:
            guard framedChars.contains(uuid) || WhoopProto.notify5.contains(uuid) else { return }
            let cn = charNotes[uuid] ?? (0, 0)
            charNotes[uuid] = (cn.n + 1, cn.bytes + v.count)
            var d = deframers[uuid] ?? WhoopProto.Deframer()
            let payloads = d.push(v)
            deframers[uuid] = d
            for p in payloads { handlePayload(p) }
        }
    }

    private func handlePayload(_ p: [UInt8]) {
        guard let type = p.first else { return }
        switch type {
        case 40 where p.count > 17 && p[1] == 10:   // REALTIME_DATA, k=10 → BPM
            setBPM(Int(p[17]))
            if clockDrift == nil {   // Band-Uhr (u32 LE an 7) gegen iPhone-Uhr
                let ts = Int(p[7]) | Int(p[8]) << 8 | Int(p[9]) << 16 | Int(p[10]) << 24
                clockDrift = ts - Int(Date.now.timeIntervalSince1970)
                WhoopHistory.shared.clockDrift = clockDrift
            }
        case 47:   // HISTORICAL_DATA
            lastHistAt = .now
            WhoopHistory.shared.add(p)
        case 49, 56:   // METADATA / PUFFIN_METADATA: payload[2] = 1 Start, 2 Block-Ende, 3 komplett
            lastHistAt = .now
            WhoopHistory.shared.noteMeta(p)
            let kind = p.count > 2 ? p[2] : 0
            if kind == 2, let per = peripheral, let c = commandChar {
                historyBlocks += 1
                let body: [UInt8] = p.count >= 21 ? Array(p[13..<21]) : [UInt8](repeating: 0, count: 8)
                write(c, on: per, cmd: WhoopProto.cmdHistoryResult, data: [1] + body)
            }
            if kind == 3 { finishSync("Verlauf komplett (\(historyBlocks) Blöcke)") }
        case 36 where p.count > 4, 38 where p.count > 4:   // (PUFFIN_)COMMAND_RESPONSE: [36, seq, cmd, seq, result]
            let names: [UInt8: String] = [0: "abgelehnt", 1: "ok", 2: "läuft", 3: "nicht unterstützt"]
            let cmd = p[2]
            if p[4] == 0 || p[4] == 3 || [10, 11, 22, 23, 34].contains(cmd) {
                let line = "Befehl \(cmd): " + (names[p[4]] ?? "Ergebnis \(p[4])")
                if cmd != 23 || p[4] != 1 { note(line) }
                WhoopHistory.shared.noteDiag("resp \(type) cmd \(cmd) → \(p[4]): " + p.prefix(24).map { String(format: "%02x", $0) }.joined())
            }
        case 48 where p.count > 3:   // EVENT
            let id = Int(p[2]) | Int(p[3]) << 8
            if id == 9 { note("Band am Handgelenk") }
            if id == 10 { note("Band abgenommen – kein Puls") }
        default: break
        }
        if syncing, !seenTypes.contains(type) {   // jeden Pakettyp einmal fürs Protokoll
            seenTypes.insert(type)
            WhoopHistory.shared.noteDiag("typ \(type) k\(p.count > 1 ? p[1] : 0) (\(p.count) B)")
        }
    }
}

// MARK: - Ansicht (Mehr → Whoop)

struct WhoopView: View {
    @State private var band = WhoopBand.shared

    var body: some View {
        Page {
            TopHeader(title: "Whoop", sub: band.generation ?? "Band per Bluetooth, ohne Abo")

            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "heart.fill").font(.system(size: 26)).foregroundStyle(Theme.accent)
                        .symbolEffect(.pulse, isActive: band.state == .connected && band.bpm != nil)
                    Text(band.bpm.map { "\($0)" } ?? "–")
                        .font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText())
                    Text("bpm").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.muted)
                }
                .animation(.snappy, value: band.bpm)
                if let lo = band.sessionMin, let hi = band.sessionMax {
                    Text("Min \(lo) · Max \(hi)").font(.system(size: 14)).foregroundStyle(Theme.muted)
                }
                Text(statusText).font(.system(size: 14)).foregroundStyle(isError ? Theme.danger : Theme.muted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .card()

            VStack(spacing: 10) {
                switch band.state {
                case .connected, .connecting, .scanning:
                    Button("Trennen") { band.disconnect() }.buttonStyle(.pill)
                default:
                    Button(band.hasSavedBand ? "Verbinden" : "Band suchen") { band.connect() }.buttonStyle(.pill)
                }
                if band.hasSavedBand {
                    Button("Band vergessen") { band.forget() }
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.danger)
                }
            }
            .frame(maxWidth: .infinity)

            WhoopHistoryCard()

            VStack(alignment: .leading, spacing: 8) {
                Text("Band").font(.system(size: 16, weight: .bold))
                row("Name", band.name)
                row("Modell", band.model)
                row("Firmware", band.firmware)
                row("Akku", band.battery.map { "\($0) %" })
                row("Uhr-Abweichung", band.clockDrift.map { "\($0) s" })
            }
            .card()

            VStack(alignment: .leading, spacing: 6) {
                Text("So klappt's").font(.system(size: 16, weight: .bold))
                Text("Band laden und anlegen. Die Whoop-App darf nicht verbunden sein, das Band hat nur einen Bluetooth-Platz. Fragt iOS nach Koppeln, bestätigen.")
                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
            }
            .card()

            if !band.log.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Protokoll").font(.system(size: 16, weight: .bold))
                    ForEach(Array(band.log.suffix(12).enumerated()), id: \.offset) { _, l in
                        Text(l).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
        }
    }

    private var isError: Bool { if case .failed = band.state { return true }; return false }

    private var statusText: String {
        switch band.state {
        case .off: return "Bluetooth ist aus"
        case .idle: return band.hasSavedBand ? "Nicht verbunden" : "Noch kein Band gekoppelt"
        case .scanning: return "Suche Band … (Band nah ans iPhone)"
        case .connecting: return "Verbinde …"
        case .connected: return band.bpm == nil ? "Verbunden – warte auf Puls (Band anlegen)" : "Live"
        case .failed(let m): return m
        }
    }

    private func row(_ label: String, _ value: String?) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.muted)
            Spacer()
            Text(value ?? "–").monospacedDigit()
        }
        .font(.system(size: 15))
    }
}
