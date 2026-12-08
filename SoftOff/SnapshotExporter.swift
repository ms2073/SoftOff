import AppKit
import SwiftUI

/// Renders the menu panel via ImageRenderer (no Screen Recording permission).
/// Launch: SoftOff.app --args -snapshot /absolute/out/dir -previewFixtures
enum SnapshotExporter {
    @MainActor
    static func exportIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-snapshot"), args.indices.contains(index + 1) else {
            return
        }
        let outDir = URL(fileURLWithPath: args[index + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let model = AppModel(displayService: DisplayService(usePreviewFixtures: true))
        let panel = MenuBarPanel()
            .environmentObject(model)
            .padding(12)
            .frame(width: 340)
            .background(Color(nsColor: .windowBackgroundColor))

        let renderer = ImageRenderer(content: panel)
        renderer.scale = 2.0

        guard let image = renderer.nsImage else {
            fputs("SnapshotExporter: ImageRenderer returned nil\n", stderr)
            NSApp.terminate(nil)
            return
        }

        for name in ["panel-main.png", "panel-shell.png"] {
            let url = outDir.appendingPathComponent(name)
            guard let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else {
                fputs("SnapshotExporter: failed encoding \(name)\n", stderr)
                continue
            }
            do {
                try png.write(to: url)
                fputs("SnapshotExporter: wrote \(url.path)\n", stderr)
            } catch {
                fputs("SnapshotExporter: \(error)\n", stderr)
            }
        }

        // Also export Mode HUD
        let hud = ModeHUD(selected: .externalsOnly) { _ in }
            .padding(24)
            .background(Color(nsColor: .windowBackgroundColor))
        let hudRenderer = ImageRenderer(content: hud)
        hudRenderer.scale = 2.0
        if let hudImage = hudRenderer.nsImage,
           let tiff = hudImage.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            let url = outDir.appendingPathComponent("mode-hud.png")
            try? png.write(to: url)
            fputs("SnapshotExporter: wrote \(url.path)\n", stderr)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            NSApp.terminate(nil)
        }
    }
}
