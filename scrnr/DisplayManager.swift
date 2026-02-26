import CoreGraphics
import Foundation
import IOKit
import Darwin

// MARK: - PixelFormat

struct PixelFormat: Hashable, Codable {
    enum Sampling: Int, Hashable, Codable {
        case rgb        // RGB 4:4:4 (implicit for RGB)
        case ycbcr444
        case ycbcr422
        case ycbcr420
        case unknown
    }

    let sampling: Sampling
    let bitsPerComponent: Int   // e.g. 8, 10, 12

    static let `default` = PixelFormat(sampling: .rgb, bitsPerComponent: 8)

    var label: String {
        let bpc = "\(bitsPerComponent)-bit"
        switch sampling {
        case .rgb:      return "\(bpc) RGB"
        case .ycbcr444: return "\(bpc) YCbCr 4:4:4"
        case .ycbcr422: return "\(bpc) YCbCr 4:2:2"
        case .ycbcr420: return "\(bpc) YCbCr 4:2:0"
        case .unknown:  return bpc
        }
    }

    // Compact identifier for use in DisplayMode.id
    var id: String {
        switch sampling {
        case .rgb:      return "rgb\(bitsPerComponent)"
        case .ycbcr444: return "y444_\(bitsPerComponent)"
        case .ycbcr422: return "y422_\(bitsPerComponent)"
        case .ycbcr420: return "y420_\(bitsPerComponent)"
        case .unknown:  return "unk\(bitsPerComponent)"
        }
    }

    // Sort key: RGB first, then 4:4:4 > 4:2:2 > 4:2:0; higher bpc first within each group
    var sortKey: Int {
        let samplingScore: Int
        switch sampling {
        case .rgb:      samplingScore = 0
        case .ycbcr444: samplingScore = 1
        case .ycbcr422: samplingScore = 2
        case .ycbcr420: samplingScore = 3
        case .unknown:  samplingScore = 4
        }
        return samplingScore * 100 - bitsPerComponent
    }
}

// MARK: - DisplayMode

struct DisplayMode: Identifiable, Hashable, Codable {
    let width: Int
    let height: Int
    let pixelWidth: Int
    let pixelHeight: Int
    let refreshRate: Double     // Hz; 0 = variable/unknown
    let pixelFormat: PixelFormat
    let ioModeID: Int32
    let id: String

    init(width: Int, height: Int, pixelWidth: Int, pixelHeight: Int,
         refreshRate: Double, pixelFormat: PixelFormat, ioModeID: Int32) {
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.refreshRate = refreshRate
        self.pixelFormat = pixelFormat
        self.ioModeID = ioModeID
        self.id = "\(width)x\(height)@\(pixelWidth)x\(pixelHeight)_\(Int(refreshRate))hz_\(pixelFormat.id)_\(ioModeID)"
    }

    var isHiDPI: Bool { pixelWidth > width }

    // Well-known resolutions considered "popular" for filter purposes
    static let popularResolutions: Set<String> = [
        "640x480", "800x600", "1024x768",
        "1280x720", "1280x800", "1280x1024",
        "1366x768", "1440x900", "1600x900",
        "1680x1050", "1920x1080", "1920x1200",
        "2048x1152", "2560x1080",
        "2560x1440", "2560x1600", "2560x1664",
        "2880x1800",
        "3024x1964", "3456x2234",
        "3840x2160", "5120x2880",
    ]

    var normalizedAspectRatio: String {
        let decimal = Double(width) / Double(height)
        let knownRatios: [(String, Double)] = [
            ("16:9",  16.0 / 9),
            ("16:10", 1.6),
            ("4:3",   4.0 / 3),
            ("3:2",   1.5),
            ("5:4",   1.25),
            ("5:3",   5.0 / 3),
            ("21:9",  21.0 / 9),
            ("1:1",   1.0),
            ("32:9",  32.0 / 9),
        ]
        for (name, value) in knownRatios {
            if abs(decimal - value) / value < 0.035 { return name }
        }
        return String(format: "%.2g:1", decimal)
    }

    static let commonTagMap: [String: [String]] = [
        "640x480":   ["VGA"],
        "800x600":   ["SVGA"],
        "1024x768":  ["XGA"],
        "1280x720":  ["720p"],
        "1280x1024": ["SXGA"],
        "1920x1080": ["1080p"],
        "1920x1200": ["WUXGA"],
        "2048x1080": ["2K"],
        "2304x1440": ["MacBook 12\""],
        "2560x1080": ["UW-FHD"],
        "2560x1440": ["1440p"],
        "2560x1600": ["MacBook Pro 13\""],
        "2560x1664": ["MacBook Air M2"],
        "2880x1800": ["MacBook Pro 15\""],
        "3024x1964": ["MacBook Pro 14\""],
        "3440x1440": ["UW-QHD"],
        "3456x2234": ["MacBook Pro 16\""],
        "3840x2160": ["4K"],
        "4480x2520": ["iMac 4.5K"],
        "5120x2880": ["5K"],
        "6016x3384": ["Pro Display XDR"],
        "7680x4320": ["8K"],
    ]

    var commonTags: [String] {
        DisplayMode.commonTagMap["\(width)x\(height)"]
            ?? DisplayMode.commonTagMap["\(pixelWidth)x\(pixelHeight)"]
            ?? []
    }

    var resolutionKey: String {
        "\(width)x\(height)@\(pixelWidth)x\(pixelHeight)"
    }

    var resolutionTitle: String {
        var parts = ["\(width) × \(height)"]
        if isHiDPI { parts.append("(HiDPI)") }
        return parts.joined(separator: "  ")
    }

    var refreshRateLabel: String {
        guard refreshRate > 0 else { return "" }
        if refreshRate.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(refreshRate)) Hz"
        }
        return String(format: "%.3g Hz", refreshRate)
    }

    var displayTitle: String {
        var parts: [String] = ["\(width) × \(height)"]
        if isHiDPI { parts.append("(HiDPI)") }
        if !refreshRateLabel.isEmpty { parts.append(refreshRateLabel) }
        parts.append(pixelFormat.label)
        return parts.joined(separator: "  ")
    }

    var detailLabel: String {
        var parts: [String] = [normalizedAspectRatio]
        if !refreshRateLabel.isEmpty { parts.append(refreshRateLabel) }
        parts.append(pixelFormat.label)
        return parts.joined(separator: "  ·  ")
    }
}

// MARK: - Errors

enum DisplayManagerError: LocalizedError {
    case noDisplayMode
    case configurationFailed(CGError)
    case rotationUnavailable
    case rotationFailed(Int32)

    var errorDescription: String? {
        switch self {
        case .noDisplayMode: return "Could not find matching display mode"
        case .configurationFailed(let err): return "Display configuration failed (code \(err.rawValue))"
        case .rotationUnavailable: return "Display rotation is not available on this system"
        case .rotationFailed(let code): return "Display rotation failed (code \(code))"
        }
    }
}

// MARK: - Private SkyLight rotation API

private let skylight: UnsafeMutableRawPointer? = dlopen(
    "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY
)

private typealias SLSSetDisplayRotationFn = @convention(c) (CGDirectDisplayID, Int32) -> Int32

private let slsSetDisplayRotation: SLSSetDisplayRotationFn? = {
    guard let handle = skylight,
          let sym = dlsym(handle, "SLSSetDisplayRotation") else { return nil }
    return unsafeBitCast(sym, to: SLSSetDisplayRotationFn.self)
}()

// MARK: - Private IOKit display-mode info API
//
// IOFBGetDisplayModeInformation is not declared in any public SDK header but is
// present in IOKit.framework. It fills an IOFBDisplayModeDescription (a public struct
// from IOGraphicsTypes.h) for a given framebuffer connection + mode ID.
// Signature confirmed from IOKit open-source releases.

private typealias IOFBGetDisplayModeInfoFn = @convention(c) (
    io_connect_t,
    IODisplayModeID,
    UnsafeMutablePointer<IOFBDisplayModeDescription>
) -> kern_return_t

private let iokitHandle: UnsafeMutableRawPointer? = dlopen(
    "/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY
)

private let ioFBGetDisplayModeInfo: IOFBGetDisplayModeInfoFn? = {
    guard let handle = iokitHandle,
          let sym = dlsym(handle, "IOFBGetDisplayModeInformation") else { return nil }
    return unsafeBitCast(sym, to: IOFBGetDisplayModeInfoFn.self)
}()

// MARK: - IOKit helpers (nonisolated, safe to call off-main)

// Open a shared (read-only) framebuffer connection for the given display.
// Finds the IOFramebuffer service by matching its child IODisplayConnect against
// the display's vendor/product/serial numbers — avoids the deprecated
// CGDisplayIOServicePort.
private func openFramebufferConnection(for displayID: CGDirectDisplayID) -> io_connect_t? {
    let vendor = CGDisplayVendorNumber(displayID)
    let model  = CGDisplayModelNumber(displayID)
    let serial = CGDisplaySerialNumber(displayID)

    var iter: io_iterator_t = IO_OBJECT_NULL
    guard IOServiceGetMatchingServices(
        kIOMainPortDefault,
        IOServiceMatching("IODisplayConnect"),
        &iter
    ) == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(iter) }

    var matchedFB: io_service_t = IO_OBJECT_NULL

    var svc = IOIteratorNext(iter)
    while svc != IO_OBJECT_NULL {
        let svcVendor = IORegistryEntryCreateCFProperty(
            svc, "DisplayVendorID" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? UInt32 ?? 0
        let svcModel = IORegistryEntryCreateCFProperty(
            svc, "DisplayProductID" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? UInt32 ?? 0
        let svcSerial = IORegistryEntryCreateCFProperty(
            svc, "DisplaySerialNumber" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? UInt32 ?? 0

        let serialMatch = (serial == 0 && svcSerial == 0) || serial == svcSerial

        if svcVendor == vendor && svcModel == model && serialMatch {
            var parent: io_registry_entry_t = IO_OBJECT_NULL
            if IORegistryEntryGetParentEntry(svc, "IOService", &parent) == KERN_SUCCESS,
               parent != IO_OBJECT_NULL {
                matchedFB = parent
                IOObjectRelease(svc)
                break
            }
        }
        IOObjectRelease(svc)
        svc = IOIteratorNext(iter)
    }

    guard matchedFB != IO_OBJECT_NULL else { return nil }
    defer { IOObjectRelease(matchedFB) }

    var connect: io_connect_t = IO_OBJECT_NULL
    guard IOFramebufferOpen(matchedFB, mach_task_self_, UInt32(kIOFBSharedConnectType), &connect) == KERN_SUCCESS else {
        return nil
    }
    return connect
}

// Disabled once a non-KERN_SUCCESS result is seen — stops retrying after a systemic failure.
// Guarded by NSLock because fetchPixelFormat runs off-main.
private let ioFBDisabledLock = NSLock()
private var ioFBDisabled = false

// Query IOFBGetDisplayModeInformation for a specific mode ID and parse the result
// into a PixelFormat. Returns .default if the symbol or connection is unavailable
// or the mode info is not valid.
private func fetchPixelFormat(connect: io_connect_t, modeID: Int32) -> PixelFormat {
    ioFBDisabledLock.lock()
    let disabled = ioFBDisabled
    ioFBDisabledLock.unlock()

    guard let fn = ioFBGetDisplayModeInfo, !disabled else { return .default }

    var desc = IOFBDisplayModeDescription()
    let kr = fn(connect, IODisplayModeID(modeID), &desc)
    guard kr == KERN_SUCCESS else {
        ioFBDisabledLock.lock()
        ioFBDisabled = true
        ioFBDisabledLock.unlock()
        return .default
    }

    // kIODetailedTimingValid = 0x80000000 — skip modes with no valid timing
    guard (desc.timingInfo.flags & 0x80000000) != 0 else { return .default }

    let enc    = desc.timingInfo.detailedInfo.v2.pixelEncoding
    let bpcRaw = desc.timingInfo.detailedInfo.v2.bitsPerColorComponent

    guard enc != 0 else { return .default }

    // Sampling: take the first (highest-quality) bit that is set.
    // In practice each mode ID corresponds to exactly one pixel encoding.
    let sampling: PixelFormat.Sampling
    if enc & UInt16(kIOPixelEncodingRGB444)   != 0 { sampling = .rgb       }
    else if enc & UInt16(kIOPixelEncodingYCbCr444) != 0 { sampling = .ycbcr444 }
    else if enc & UInt16(kIOPixelEncodingYCbCr422) != 0 { sampling = .ycbcr422 }
    else if enc & UInt16(kIOPixelEncodingYCbCr420) != 0 { sampling = .ycbcr420 }
    else { return .default }

    // Bits per component: take the highest bit set.
    let bpc: Int
    if      bpcRaw & UInt16(kIOBitsPerColorComponent16) != 0 { bpc = 16 }
    else if bpcRaw & UInt16(kIOBitsPerColorComponent12) != 0 { bpc = 12 }
    else if bpcRaw & UInt16(kIOBitsPerColorComponent10) != 0 { bpc = 10 }
    else if bpcRaw & UInt16(kIOBitsPerColorComponent8)  != 0 { bpc =  8 }
    else if bpcRaw & UInt16(kIOBitsPerColorComponent6)  != 0 { bpc =  6 }
    else { bpc = 8 }

    return PixelFormat(sampling: sampling, bitsPerComponent: bpc)
}

// Parse a CGDisplayMode.pixelEncoding bitmask string (e.g. "--------RRRRRRRRGGGGGGGGBBBBBBBB")
// into a PixelFormat. Used on Apple Silicon where IOFramebuffer is unavailable.
// YCbCr detection is not yet confirmed for AS — falls back to .default.
private func parsePixelEncoding(_ str: String) -> PixelFormat {
    var rBits = 0
    var gBits = 0
    var bBits = 0
    for ch in str {
        switch ch {
        case "R": rBits += 1
        case "G": gBits += 1
        case "B": bBits += 1
        default: break
        }
    }
    // RGB: all three channels present and equal-width
    if rBits > 0, rBits == gBits, gBits == bBits {
        return PixelFormat(sampling: .rgb, bitsPerComponent: rBits)
    }
    return .default
}

// MARK: - Snapshot helpers

private struct RawModeSnapshot: Sendable {
    let width, height, pixelWidth, pixelHeight: Int
    let refreshRate: Double
    let ioModeID: Int32
    let pixelEncodingStr: String?   // AS-only; nil on Intel
}

private func snapshotMode(_ cgMode: CGDisplayMode) -> RawModeSnapshot? {
    guard cgMode.isUsableForDesktopGUI() else { return nil }
    guard cgMode.width > 0, cgMode.height > 0 else { return nil }
    let rate = cgMode.refreshRate.isFinite ? cgMode.refreshRate : 0.0
    // Capture pixelEncoding on Apple Silicon as fallback for IOFramebuffer detection.
    // The API is deprecated since 10.11 but is the only per-mode color-depth source on AS.
    #if arch(arm64)
    let encoding = cgMode.pixelEncoding as String?
    #else
    let encoding: String? = nil
    #endif
    return RawModeSnapshot(
        width: cgMode.width, height: cgMode.height,
        pixelWidth: cgMode.pixelWidth, pixelHeight: cgMode.pixelHeight,
        refreshRate: rate,
        ioModeID: cgMode.ioDisplayModeID,
        pixelEncodingStr: encoding
    )
}

private struct ModeDedupeKey: Hashable {
    let width, height, pixelWidth, pixelHeight: Int
    let refreshRateMilliHz: Int
    let pixelFormat: PixelFormat
}

// MARK: - DisplayManager

@MainActor
class DisplayManager: ObservableObject {
    static let shared = DisplayManager()

    private let displayID = CGMainDisplayID()
    @Published private(set) var modes: [DisplayMode] = []
    @Published private(set) var canRotate: Bool
    private var refreshGeneration = 0

    private init() {
        canRotate = slsSetDisplayRotation != nil
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanFalse] as CFDictionary
        if let cfModes = CGDisplayCopyAllDisplayModes(CGMainDisplayID(), options) {
            let snapshots = (cfModes as! [CGDisplayMode]).compactMap(snapshotMode)
            let connect   = openFramebufferConnection(for: CGMainDisplayID())
            modes = Self.parseModes(snapshots, connect: connect)
            if let connect { IOServiceClose(connect) }
        }
    }

    func allModes() -> [DisplayMode] { modes }

    func refreshModes() {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanFalse] as CFDictionary
        guard let cfModes = CGDisplayCopyAllDisplayModes(displayID, options) else {
            modes = []
            return
        }
        let snapshots = (cfModes as! [CGDisplayMode]).compactMap(snapshotMode)
        let displayID = self.displayID
        refreshGeneration += 1
        let generation = refreshGeneration
        Task.detached(priority: .userInitiated) { [weak self] in
            let connect = openFramebufferConnection(for: displayID)
            let sorted  = Self.parseModes(snapshots, connect: connect)
            if let connect { IOServiceClose(connect) }
            await MainActor.run { [weak self] in
                guard let self, self.refreshGeneration == generation else { return }
                self.modes = sorted
            }
        }
    }

    private nonisolated static func parseModes(
        _ snapshots: [RawModeSnapshot],
        connect: io_connect_t?
    ) -> [DisplayMode] {
        var seen = Set<ModeDedupeKey>()
        var result: [DisplayMode] = []
        for snap in snapshots {
            let fmt: PixelFormat
            if let connect {
                fmt = fetchPixelFormat(connect: connect, modeID: snap.ioModeID)
            } else if let enc = snap.pixelEncodingStr {
                fmt = parsePixelEncoding(enc)
            } else {
                fmt = .default
            }
            let mode = DisplayMode(
                width: snap.width, height: snap.height,
                pixelWidth: snap.pixelWidth, pixelHeight: snap.pixelHeight,
                refreshRate: snap.refreshRate,
                pixelFormat: fmt,
                ioModeID: snap.ioModeID
            )
            let key = ModeDedupeKey(
                width: snap.width, height: snap.height,
                pixelWidth: snap.pixelWidth, pixelHeight: snap.pixelHeight,
                refreshRateMilliHz: Int(snap.refreshRate * 1000),
                pixelFormat: fmt
            )
            if seen.insert(key).inserted {
                result.append(mode)
            }
        }
        return result.sorted {
            if $0.width  != $1.width  { return $0.width  > $1.width  }
            if $0.height != $1.height { return $0.height > $1.height }
            if $0.refreshRate != $1.refreshRate { return $0.refreshRate > $1.refreshRate }
            return $0.pixelFormat.sortKey < $1.pixelFormat.sortKey
        }
    }

    // Looks up the current mode in the cached list by ioDisplayModeID.
    func currentMode() -> DisplayMode? {
        guard let cgMode = CGDisplayCopyDisplayMode(displayID) else { return nil }
        return modes.first { $0.ioModeID == cgMode.ioDisplayModeID }
    }

    func apply(_ mode: DisplayMode, permanently: Bool = true) throws {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanFalse] as CFDictionary
        guard let cfModes = CGDisplayCopyAllDisplayModes(displayID, options) else {
            throw DisplayManagerError.noDisplayMode
        }
        let cgModes = cfModes as! [CGDisplayMode]
        guard let cgMode = cgModes.first(where: { $0.ioDisplayModeID == mode.ioModeID }) else {
            throw DisplayManagerError.noDisplayMode
        }

        var config: CGDisplayConfigRef?
        var err = CGBeginDisplayConfiguration(&config)
        guard err == .success, let config else {
            throw DisplayManagerError.configurationFailed(err)
        }
        err = CGConfigureDisplayWithDisplayMode(config, displayID, cgMode, nil)
        guard err == .success else {
            CGCancelDisplayConfiguration(config)
            throw DisplayManagerError.configurationFailed(err)
        }
        err = CGCompleteDisplayConfiguration(config, permanently ? .permanently : .forSession)
        guard err == .success else {
            throw DisplayManagerError.configurationFailed(err)
        }
    }

    func currentRotation() -> Int {
        Int(CGDisplayRotation(displayID))
    }

    func toggleRotation() throws {
        guard let fn = slsSetDisplayRotation else {
            throw DisplayManagerError.rotationUnavailable
        }
        let current = currentRotation()
        let target: Int32 = current == 0 ? 90 : 0
        let result = fn(displayID, target)
        if result != 0 {
            canRotate = false
            throw DisplayManagerError.rotationFailed(result)
        }
    }

    @discardableResult
    func applyResolution(_ resolutionKey: String, permanently: Bool = true) throws -> DisplayMode {
        guard let current = currentMode() else { throw DisplayManagerError.noDisplayMode }
        let candidates = modes.filter { $0.resolutionKey == resolutionKey }
        let target = candidates.first {
            abs($0.refreshRate - current.refreshRate) < 0.01 && $0.pixelFormat == current.pixelFormat
        } ?? candidates.first {
            $0.pixelFormat == current.pixelFormat
        } ?? candidates.first
        guard let target else { throw DisplayManagerError.noDisplayMode }
        try apply(target, permanently: permanently)
        return target
    }

    @discardableResult
    func apply(refreshRate: Double, permanently: Bool = true) throws -> DisplayMode {
        guard let current = currentMode() else { throw DisplayManagerError.noDisplayMode }
        let candidates = modes.filter {
            $0.resolutionKey == current.resolutionKey &&
            $0.pixelFormat   == current.pixelFormat   &&
            abs($0.refreshRate - refreshRate) < 0.01
        }
        guard let target = candidates.first else { throw DisplayManagerError.noDisplayMode }
        try apply(target, permanently: permanently)
        return target
    }

    @discardableResult
    func apply(pixelFormat: PixelFormat, permanently: Bool = true) throws -> DisplayMode {
        guard let current = currentMode() else { throw DisplayManagerError.noDisplayMode }
        let candidates = modes.filter {
            $0.resolutionKey == current.resolutionKey && $0.pixelFormat == pixelFormat
        }
        let target = candidates.first { abs($0.refreshRate - current.refreshRate) < 0.01 }
                     ?? candidates.first
        guard let target else { throw DisplayManagerError.noDisplayMode }
        try apply(target, permanently: permanently)
        return target
    }
}
