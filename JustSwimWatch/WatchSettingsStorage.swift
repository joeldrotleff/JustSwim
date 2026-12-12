import Foundation
import SwimCore

struct WatchSettingsStorage {
    private let defaults: UserDefaults
    private let key = "com.joeldrotleff.JustSwim.watchSettings"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> SwimSettings {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(SwimSettings.self, from: data)
        else {
            return .default
        }
        return decoded
    }

    func save(_ settings: SwimSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
    }
}
