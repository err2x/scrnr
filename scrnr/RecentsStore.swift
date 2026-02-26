import Foundation

class RecentsStore: ObservableObject {
    static let shared = RecentsStore()

    private let key = "recentResolutionKeys"
    private let maxRecents = 4

    @Published var recentResolutionKeys: [String] {
        didSet {
            UserDefaults.standard.set(recentResolutionKeys, forKey: key)
        }
    }

    private init() {
        recentResolutionKeys = UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    func addRecent(_ resolutionKey: String) {
        var keys = recentResolutionKeys
        keys.removeAll { $0 == resolutionKey }
        keys.insert(resolutionKey, at: 0)
        if keys.count > maxRecents {
            keys = Array(keys.prefix(maxRecents))
        }
        recentResolutionKeys = keys
    }

    // Returns one representative DisplayMode per recent resolution key,
    // in recents order (most recent first).
    func recentResolutions(from modes: [DisplayMode]) -> [DisplayMode] {
        var modesByKey: [String: DisplayMode] = [:]
        for mode in modes {
            if modesByKey[mode.resolutionKey] == nil {
                modesByKey[mode.resolutionKey] = mode
            }
        }
        return recentResolutionKeys.compactMap { modesByKey[$0] }
    }
}
