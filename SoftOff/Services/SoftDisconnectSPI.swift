import CoreGraphics
import Foundation

/// Private display soft-disconnect SPI boundary.
///
/// Incumbents (Blackout, BetterDisplay, DisplayToggle/ScreenOff, SimpleDisplay)
/// call undocumented CoreGraphics / SkyLight configuration entry points to attach
/// or detach a display from the desktop without unplugging.
///
/// SoftOff keeps all of that behind this type. Do not call private symbols from
/// views. Wire real implementations only after the pre-build spike:
/// - soft-off built-in on Apple Silicon + one Intel path
/// - soft-off secondary external while built-in stays on
/// - restore after sleep / unplug / quit / crash
/// - session vs permanent (`kCGConfigurePermanently`) behavior
enum SoftDisconnectSPI {
    enum SPIError: Error {
        case unavailable
        case configureFailed(CGError)
        case lastDisplayGuard
    }

    /// Returns whether private configure symbols resolved for this OS build.
    static var isAvailable: Bool {
        // TODO(SPI): dlsym / weak-link check for configure symbols.
        false
    }

    static func setDisplay(
        _ id: CGDirectDisplayID,
        enabled: Bool,
        permanent: Bool
    ) throws {
        // TODO(SPI): Implement using private CGS configure APIs.
        // Suggested flow:
        // 1. Begin display configuration
        // 2. Enable or disable `id` in the desktop set
        // 3. Complete with session or permanent option
        // 4. Verify with CGGetActiveDisplayList / NSScreen
        _ = (id, enabled, permanent)
        throw SPIError.unavailable
    }
}
