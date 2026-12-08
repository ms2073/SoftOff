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
            }
        }
    }

    typealias ConfigureEnabledFn = @convention(c) (CGDisplayConfigRef, CGDirectDisplayID, Bool) -> Int32
    typealias CompleteFn = @convention(c) (CGDisplayConfigRef, Int32) -> Int32

    private static let configureSymbol = "CGSConfigureDisplayEnabled"
    private static let completeSymbol = "CGSCompleteDisplayConfiguration"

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

        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success, let config else {
            throw SPIError.beginFailed(begin)
        }

        let configureCode = configureEnabled(config, id, enabled)
        guard configureCode == 0 else {
            _ = complete(config, Int32(CGConfigureOption.forSession.rawValue))
            throw SPIError.configureFailed(code: configureCode)
        }

        let option = Int32((permanent ? CGConfigureOption.permanently : .forSession).rawValue)
        let completeCode = complete(config, option)
        guard completeCode == 0 else {
            throw SPIError.completeFailed(code: completeCode)
        }
    }

    private static func resolve<T>(_ type: T.Type, named symbol: String) -> T? {
        guard let handle = dlopen(nil, RTLD_NOW), let ptr = dlsym(handle, symbol) else {
            return nil
        }
        return unsafeBitCast(ptr, to: T.self)
    }
}
