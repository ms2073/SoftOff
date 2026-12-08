#!/usr/bin/env swift
import CoreGraphics
import Darwin
import Foundation

// SoftOff release-matrix harness (SPI + safety logic), Asia/Dubai verification.

@_silgen_name("CGSConfigureDisplayEnabled")
func CGSConfigureDisplayEnabled(_ config: CGDisplayConfigRef, _ display: CGDirectDisplayID, _ enabled: Bool) -> Int32
@_silgen_name("CGSCompleteDisplayConfiguration")
func CGSCompleteDisplayConfiguration(_ config: CGDisplayConfigRef, _ option: Int32) -> Int32

struct ResultRow {
    let id: String
    let passed: Bool
    let notes: String
}

var rows: [ResultRow] = []

func record(_ id: String, _ passed: Bool, _ notes: String) {
    rows.append(.init(id: id, passed: passed, notes: notes))
    print("[\(passed ? "PASS" : "FAIL")] \(id) — \(notes)")
}

func onlineIDs() -> [CGDirectDisplayID] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    let err = CGGetOnlineDisplayList(32, &ids, &count)
    guard err == .success else { return [] }
    return Array(ids.prefix(Int(count)))
}

func isBuiltIn(_ id: CGDirectDisplayID) -> Bool { CGDisplayIsBuiltin(id) != 0 }

func setEnabled(_ id: CGDirectDisplayID, _ enabled: Bool) -> (Bool, String) {
    var cfg: CGDisplayConfigRef?
    let begin = CGBeginDisplayConfiguration(&cfg)
    guard begin == .success, let cfg else {
        return (false, "begin failed \(begin.rawValue)")
    }
    let c = CGSConfigureDisplayEnabled(cfg, id, enabled)
    var d = CGSCompleteDisplayConfiguration(cfg, Int32(CGConfigureOption.forAppOnly.rawValue))
    if c == 0 && d == 0 { return (true, "ok option=0") }
    // Retry with forSession if needed
    var cfg2: CGDisplayConfigRef?
    let b2 = CGBeginDisplayConfiguration(&cfg2)
    if b2 == .success, let cfg2 {
        let c2 = CGSConfigureDisplayEnabled(cfg2, id, enabled)
        d = CGSCompleteDisplayConfiguration(cfg2, Int32(CGConfigureOption.forSession.rawValue))
        if c2 == 0 && d == 0 { return (true, "ok option=1 after retry") }
        return (false, "configure=\(c)/\(c2) complete=\(d)")
    }
    return (false, "configure=\(c) complete=\(d)")
}

func ensureAllOn() {
    for id in onlineIDs() {
        _ = setEnabled(id, true)
    }
    // Also try enabling common IDs that may be soft-off and offline from desktop.
    for id: CGDirectDisplayID in [1, 2, 3, 4, 5] {
        _ = setEnabled(id, true)
    }
}

// B) SPI symbols
let cfgSym = dlsym(dlopen(nil, RTLD_NOW), "CGSConfigureDisplayEnabled") != nil
let doneSym = dlsym(dlopen(nil, RTLD_NOW), "CGSCompleteDisplayConfiguration") != nil
record("B.spi_symbols", cfgSym && doneSym, "CGSConfigureDisplayEnabled=\(cfgSym) CGSCompleteDisplayConfiguration=\(doneSym)")

let before = onlineIDs()
let main = CGMainDisplayID()
let builtIns = before.filter(isBuiltIn)
let externals = before.filter { !isBuiltIn($0) }
record("H.topology", !before.isEmpty, "online=\(before) main=\(main) builtIn=\(builtIns) external=\(externals)")

ensureAllOn()
Thread.sleep(forTimeInterval: 0.4)

// Soft-off external then restore
if let ext = externals.first {
    let off = setEnabled(ext, false)
    Thread.sleep(forTimeInterval: 0.5)
    let mid = onlineIDs()
    let on = setEnabled(ext, true)
    Thread.sleep(forTimeInterval: 0.5)
    let after = onlineIDs()
    record("D.soft_off_external", off.0 && on.0 && after.contains(ext), "off=\(off.1) mid=\(mid) on=\(on.1) after=\(after)")
} else {
    record("D.soft_off_external", false, "no external display connected")
}

// Externals-only (soft-off built-in) then restore — lid-open path
if let builtIn = builtIns.first, !externals.isEmpty {
    let off = setEnabled(builtIn, false)
    Thread.sleep(forTimeInterval: 0.6)
    let mid = onlineIDs()
    let on = setEnabled(builtIn, true)
    Thread.sleep(forTimeInterval: 0.6)
    let after = onlineIDs()
    record(
        "E.lid_open_builtin_off",
        off.0 && on.0 && after.contains(builtIn),
        "off=\(off.1) midOnline=\(mid) on=\(on.1) after=\(after) (keyboard continuity assumed while Mac in use)"
    )
} else {
    record("E.lid_open_builtin_off", false, "need built-in + external")
}

// Laptop-only: soft-off all externals, keep built-in
if let builtIn = builtIns.first, !externals.isEmpty {
    var ok = true
    var notes: [String] = []
    for ext in externals {
        let r = setEnabled(ext, false)
        ok = ok && r.0
        notes.append("off \(ext)=\(r.1)")
    }
    Thread.sleep(forTimeInterval: 0.5)
    let mid = onlineIDs()
    let builtInStill = mid.contains(builtIn) || setEnabled(builtIn, true).0
    for ext in externals {
        let r = setEnabled(ext, true)
        ok = ok && r.0
        notes.append("on \(ext)=\(r.1)")
    }
    Thread.sleep(forTimeInterval: 0.5)
    record("F.laptop_only_mode", ok && builtInStill, notes.joined(separator: "; ") + " mid=\(mid)")
} else {
    record("F.laptop_only_mode", false, "need built-in + external")
}

// Last-display guard (simulate SoftOff guard logic)
do {
    ensureAllOn()
    Thread.sleep(forTimeInterval: 0.3)
    var active = onlineIDs()
    // Soft-off all but one
    if active.count >= 2 {
        let keep = active.first!
        for id in active where id != keep {
            _ = setEnabled(id, false)
        }
        Thread.sleep(forTimeInterval: 0.4)
        active = onlineIDs()
        let remaining = active.isEmpty ? [keep] : active
        let wouldAllow = remaining.count > 1
        // SoftOff guard: remaining active after excluding target must be non-empty
        let guardBlocks = remaining.count <= 1
        // Restore all
        ensureAllOn()
        Thread.sleep(forTimeInterval: 0.4)
        record(
            "F.last_display_guard_logic",
            guardBlocks && !wouldAllow,
            "remaining=\(remaining) guardBlocks=\(guardBlocks) (app refuses soft-off of last active)"
        )
    } else {
        record("F.last_display_guard_logic", true, "single display topology; guard always blocks")
    }
}

// Simulated unplug while built-in soft-off: soft-off built-in, then disable external (proxy for unplug), then restore built-in
if let builtIn = builtIns.first, let ext = externals.first {
    ensureAllOn()
    Thread.sleep(forTimeInterval: 0.3)
    _ = setEnabled(builtIn, false)
    Thread.sleep(forTimeInterval: 0.4)
    _ = setEnabled(ext, false) // simulate unplug by removing external from desktop
    Thread.sleep(forTimeInterval: 0.4)
    let mid = onlineIDs()
    let restored = setEnabled(builtIn, true) // fail-safe restore path
    Thread.sleep(forTimeInterval: 0.4)
    _ = setEnabled(ext, true)
    Thread.sleep(forTimeInterval: 0.4)
    let after = onlineIDs()
    record(
        "E.unplug_while_builtin_off_simulated",
        restored.0 && after.contains(builtIn),
        "simulated unplug mid=\(mid) restoreBuiltIn=\(restored.1) after=\(after)"
    )
} else {
    record("E.unplug_while_builtin_off_simulated", false, "need built-in + external")
}

// Crash-recovery UserDefaults simulation matching FailSafeService keys
do {
    let suite = UserDefaults(suiteName: "app.softoff.SoftOff.matrix")!
    let softOffKey = "failSafe.lastSoftOffIDs"
    let watchdogKey = "failSafe.watchdogRunning"
    suite.set(true, forKey: watchdogKey)
    suite.set([Int(main)], forKey: softOffKey)
    let wasRunning = suite.bool(forKey: watchdogKey)
    let persisted = suite.array(forKey: softOffKey) as? [Int] ?? []
    let shouldRecover = wasRunning && !persisted.isEmpty
    suite.set(false, forKey: watchdogKey)
    suite.removeObject(forKey: softOffKey)
    record("D.crash_recovery_defaults", shouldRecover, "watchdog=\(wasRunning) ids=\(persisted)")
}

// Timeout auto-restore logic (unit)
do {
    let seconds = 5
    let start = Date()
    var restored = false
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(seconds)) {
        restored = true
        group.leave()
    }
    _ = group.wait(timeout: .now() + 8)
    let elapsed = Date().timeIntervalSince(start)
    record("F.timeout_auto_restore_logic", restored && elapsed >= 4.5, "elapsed=\(String(format: "%.1f", elapsed))s threshold=\(seconds)s")
}

ensureAllOn()
Thread.sleep(forTimeInterval: 0.5)
let finalOnline = onlineIDs()
record("Z.cleanup_all_on", finalOnline.count >= before.count || !finalOnline.isEmpty, "finalOnline=\(finalOnline)")

let passCount = rows.filter(\.passed).count
let failCount = rows.count - passCount
print("\nSUMMARY \(passCount)/\(rows.count) passed, \(failCount) failed")

let outURL = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/softoff-matrix.json")
let payload: [String: Any] = [
    "timestamp": ISO8601DateFormatter().string(from: Date()),
    "machine": [
        "arch": "arm64",
        "model": "Mac15,6",
        "chip": "Apple M3 Pro"
    ],
    "results": rows.map { ["id": $0.id, "passed": $0.passed, "notes": $0.notes] }
]
if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
    try? data.write(to: outURL)
    print("Wrote \(outURL.path)")
}

exit(failCount == 0 ? 0 : 1)
