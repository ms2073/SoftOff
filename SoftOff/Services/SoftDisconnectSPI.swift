import CoreGraphics
import Darwin
import Foundation

/// Private display soft-disconnect SPI boundary.
///
/// This uses undocumented CoreGraphics symbols that are known to be used by
/// existing macOS display utilities. Keep all private API touchpoints here.
enum SoftDisconnectSPI {
    enum SPIError: Error, LocalizedError {
        case unavailable
        case beginFailed(CGError)
        case configureFailed(code: Int32)
        case completeFailed(code: Int32)
        case verifyFailed

        var errorDescription: String? {
            switch self {
            case .unavailable:
                return "Soft-disconnect SPI unavailable on this macOS build"
            case .beginFailed(let err):
                return "CGBeginDisplayConfiguration failed (\(err.rawValue))"
            case .configureFailed(let code):
                return "CGSConfigureDisplayEnabled failed (\(code))"
            case .completeFailed(let code):
                return "CGSCompleteDisplayConfiguration failed (\(code))"
            case .verifyFailed:
                return "Display state did not match requested soft-disconnect result"
            }
        }
    }

    typealias ConfigureEnabledFn = @convention(c) (CGDisplayConfigRef, CGDirectDisplayID, Bool) -> Int32
    typealias CompleteFn = @convention(c) (CGDisplayConfigRef, Int32) -> Int32

    private static let configureSymbol = "CGSConfigureDisplayEnabled"
    private static let completeSymbol = "CGSCompleteDisplayConfiguration"

    /// Observed on macOS 27 / M3 Pro: `CGSCompleteDisplayConfiguration` often
    /// rejects `.forSession` (1) with code 1001 on re-enable, while `.forAppOnly` (0) succeeds.
    private static let sessionCompleteOption = Int32(CGConfigureOption.forAppOnly.rawValue)
    private static let permanentCompleteOption = Int32(CGConfigureOption.permanently.rawValue)
    private static let sessionFallbackOption = Int32(CGConfigureOption.forSession.rawValue)

    static var isAvailable: Bool {
        resolve(ConfigureEnabledFn.self, named: configureSymbol) != nil
            && resolve(CompleteFn.self, named: completeSymbol) != nil
    }

    static func setDisplay(
        _ id: CGDirectDisplayID,
        enabled: Bool,
        permanent: Bool
    ) throws {
        guard
            let configureEnabled: ConfigureEnabledFn = resolve(ConfigureEnabledFn.self, named: configureSymbol),
            let complete: CompleteFn = resolve(CompleteFn.self, named: completeSymbol)
        else {
            throw SPIError.unavailable
        }

        // Already in desired state.
        if enabled && CGDisplayIsOnline(id) != 0 { return }
        if !enabled && CGDisplayIsOnline(id) == 0 { return }

        var lastError: SPIError = .verifyFailed
        for preferFallback in [false, true] {
            do {
                try apply(
                    id: id,
                    enabled: enabled,
                    permanent: permanent,
                    configureEnabled: configureEnabled,
                    complete: complete,
                    preferFallback: preferFallback
                )
                // Brief settle for display topology updates.
                usleep(150_000)
                let onlineNow = CGDisplayIsOnline(id) != 0
                if enabled == onlineNow {
                    return
                }
                lastError = .verifyFailed
            } catch let err as SPIError {
                lastError = err
            }
        }
        throw lastError
    }

    private static func apply(
        id: CGDirectDisplayID,
        enabled: Bool,
        permanent: Bool,
        configureEnabled: ConfigureEnabledFn,
        complete: CompleteFn,
        preferFallback: Bool
    ) throws {
        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success, let config else {
            throw SPIError.beginFailed(begin)
        }

        let configureCode = configureEnabled(config, id, enabled)
        guard configureCode == 0 else {
            _ = complete(config, sessionCompleteOption)
            throw SPIError.configureFailed(code: configureCode)
        }

        if permanent {
            let code = complete(config, permanentCompleteOption)
            guard code == 0 else { throw SPIError.completeFailed(code: code) }
            return
        }

        let primary = preferFallback ? sessionFallbackOption : sessionCompleteOption
        let code = complete(config, primary)
        guard code == 0 else { throw SPIError.completeFailed(code: code) }
    }

    private static func resolve<T>(_ type: T.Type, named symbol: String) -> T? {
        guard let handle = dlopen(nil, RTLD_NOW), let ptr = dlsym(handle, symbol) else {
            return nil
        }
        return unsafeBitCast(ptr, to: T.self)
    }
}
