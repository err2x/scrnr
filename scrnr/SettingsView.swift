import SwiftUI

struct SettingsView: View {
    @ObservedObject private var display = DisplayManager.shared

    @State private var filterRetina = false
    @State private var filterPopular = false
    @State private var selectedAspectRatios: Set<String> = []

    // Cached derived state — populated at init and updated only when display.modes changes
    @State private var resolutionModes: [DisplayMode]
    @State private var availableAspectRatios: [String]

    init() {
        let derived = Self.buildDerived(from: DisplayManager.shared.modes)
        _resolutionModes = State(initialValue: derived.resolutions)
        _availableAspectRatios = State(initialValue: derived.aspectRatios)
    }

    private static func buildDerived(from modes: [DisplayMode]) -> (resolutions: [DisplayMode], aspectRatios: [String]) {
        var seenRes = Set<String>()
        let resModes = modes.filter { seenRes.insert($0.resolutionKey).inserted }
        var seenAR = Set<String>()
        let ratioOrder = ["16:9", "16:10", "4:3", "3:2", "5:4", "5:3", "21:9", "1:1", "32:9", "1.9:1"]
        let ratios = resModes.map { $0.normalizedAspectRatio }.filter { seenAR.insert($0).inserted }.sorted {
            let li = ratioOrder.firstIndex(of: $0) ?? Int.max
            let ri = ratioOrder.firstIndex(of: $1) ?? Int.max
            return li == ri ? $0 < $1 : li < ri
        }
        return (resModes, ratios)
    }

    private func rebuildDerivedState(from modes: [DisplayMode]) {
        let derived = Self.buildDerived(from: modes)
        resolutionModes = derived.resolutions
        availableAspectRatios = derived.aspectRatios
    }

    private var filteredModes: [DisplayMode] {
        resolutionModes.filter { mode in
            if filterRetina && !mode.isHiDPI { return false }
            if filterPopular && !DisplayMode.popularResolutions.contains("\(mode.width)x\(mode.height)") { return false }
            if !selectedAspectRatios.isEmpty && !selectedAspectRatios.contains(mode.normalizedAspectRatio) { return false }
            return true
        }
    }

    private var aspectRatioLabel: String {
        switch selectedAspectRatios.count {
        case 0: return "Aspect Ratio"
        case 1: return selectedAspectRatios.first!
        case 2: return selectedAspectRatios.sorted().joined(separator: ", ")
        default: return "\(selectedAspectRatios.count) ratios"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Toggle("Retina", isOn: $filterRetina)
                    .toggleStyle(.checkbox)
                Toggle("Popular", isOn: $filterPopular)
                    .toggleStyle(.checkbox)
                Menu(aspectRatioLabel) {
                    ForEach(availableAspectRatios, id: \.self) { ratio in
                        Toggle(ratio, isOn: Binding(
                            get: { selectedAspectRatios.contains(ratio) },
                            set: { on in
                                if on { selectedAspectRatios.insert(ratio) }
                                else { selectedAspectRatios.remove(ratio) }
                            }
                        ))
                    }
                }
                .fixedSize()
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            List(filteredModes) { mode in
                ModeRow(mode: mode, display: display)
            }
            .listStyle(.inset)
        }
        .frame(width: 420, height: 480)
        .navigationTitle("All Resolutions")
        .onAppear { rebuildDerivedState(from: display.modes) }
        .onChange(of: display.modes) { rebuildDerivedState(from: $0) }
    }
}

private struct ModeRow: View {
    let mode: DisplayMode
    @ObservedObject var display: DisplayManager
    private let recents = RecentsStore.shared

    var body: some View {
        Button(action: {
            NSApp.keyWindow?.close()
            if let delegate = NSApp.delegate as? AppDelegate {
                delegate.applyResolutionWithConfirmation(mode.resolutionKey, newTitle: mode.resolutionTitle)
            } else {
                _ = try? display.applyResolution(mode.resolutionKey)
                recents.addRecent(mode.resolutionKey)
            }
        }) {
            HStack(spacing: 10) {
                AspectRatioRect(ratio: mode.normalizedAspectRatio)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("\(mode.width) × \(mode.height)")
                                .font(.body)
                            if mode.isHiDPI {
                                badge("HiDPI", accent: true)
                            }
                            ForEach(mode.commonTags, id: \.self) { tag in
                                badge(tag, accent: false)
                            }
                        }
                    }
                    Spacer()
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func badge(_ label: String, accent: Bool) -> some View {
        Text(label)
            .font(.caption2)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(accent ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.12))
            .foregroundColor(accent ? .accentColor : .secondary)
            .clipShape(Capsule())
    }
}

private struct AspectRatioRect: View {
    let ratio: String  // e.g., "16:9"

    private var ratioValue: CGFloat {
        let parts = ratio.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 2, parts[1] > 0 else { return 16.0 / 9.0 }
        return CGFloat(parts[0] / parts[1])
    }

    var body: some View {
        let r = ratioValue
        let maxW: CGFloat = 40
        let maxH: CGFloat = 26
        let computedW: CGFloat = r >= maxW / maxH ? maxW : maxH * r
        let computedH: CGFloat = r >= maxW / maxH ? maxW / r : maxH

        ZStack {
            RoundedRectangle(cornerRadius: 2.5)
                .stroke(Color.secondary.opacity(0.4), lineWidth: 1)
                .frame(width: computedW, height: computedH)
            Text(ratio)
                .font(.system(size: 9))
                .foregroundColor(Color.secondary.opacity(0.7))
        }
        .frame(width: 44, height: 30)
    }
}
