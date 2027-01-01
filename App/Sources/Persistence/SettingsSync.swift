import Foundation

/// Connects the app settings with the sync. It watches UserDefaults instead of every single setting, so
/// `SettingsStore` and `@AppStorage` need no extra code; what is synced is listed in `SettingsStore.synced`.
@MainActor
final class SettingsSync {
    /// A setting was changed on this device.
    var onChange: (() -> Void)?
    /// Values of another device were taken over.
    var onApplied: (() -> Void)?

    private let settings: SettingsStore
    private let defaults: UserDefaults
    private var entries: SettingsMerge.Entries = [:]
    private var token: NSObjectProtocol?

    private static let key = "sync.settings"

    init(settings: SettingsStore, defaults: UserDefaults = .standard) {
        self.settings = settings
        self.defaults = defaults
        let known = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(SettingsMerge.Entries.self, from: $0) }
        entries = SettingsMerge.track(current: current(), known: known, now: Date())
        if entries != known { save() }
    }

    func start() {
        guard token == nil else { return }
        token = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: defaults,
                                                       queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.detectChanges() }
        }
    }

    /// What this device writes to its sync file.
    func export() -> SettingsMerge.Entries {
        detectChanges()
        return entries.filter { $0.value.updatedAt != SettingEntry.undated }
    }

    /// For a file the user saves: also what was never dated.
    func exportAll(now: Date = Date()) -> SettingsMerge.Entries {
        detectChanges()
        return entries.mapValues { $0.updatedAt == SettingEntry.undated ? SettingEntry(value: $0.value, updatedAt: now) : $0 }
    }

    func merge(_ remote: [SettingsMerge.Entries], complete: Bool = true, now: Date = Date()) {
        detectChanges()
        apply(SettingsMerge.merge(local: entries, remote: remote, settings: SettingsStore.synced, now: now,
                                  complete: complete))
    }

    func adopt(_ remote: [SettingsMerge.Entries]) {
        detectChanges()
        apply(SettingsMerge.adopt(local: entries, remote: remote, settings: SettingsStore.synced))
    }

    func assertLocal(over remote: [SettingsMerge.Entries], now: Date = Date()) {
        detectChanges()
        apply(SettingsMerge.assertLocal(entries, over: remote, now: now))
    }

    private func detectChanges() {
        let updated = SettingsMerge.track(current: current(), known: entries, now: Date())
        guard updated != entries else { return }
        entries = updated
        save()
        onChange?()
    }

    private func apply(_ merged: SettingsMerge.Entries) {
        guard merged != entries else { return }
        let changed = merged.filter { entries[$0.key]?.value != $0.value.value }
        // Noted first: the writes below then don't count as changes made here.
        entries = merged
        save()
        guard !changed.isEmpty else { return }
        for (key, entry) in changed {
            switch entry.value {
            case .bool(let v): defaults.set(v, forKey: key)
            case .int(let v): defaults.set(v, forKey: key)
            case .text(let v): defaults.set(v, forKey: key)
            case .list(let v): defaults.set(v, forKey: key)
            }
        }
        settings.load()
        onApplied?()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: Self.key) }
    }

    /// Stored values only: untouched settings have none and take over what other devices chose.
    private func current() -> [String: SettingValue] {
        var out: [String: SettingValue] = [:]
        for setting in SettingsStore.synced {
            guard let stored = defaults.object(forKey: setting.key) else { continue }
            let value: SettingValue?
            switch setting.kind {
            case .bool: value = (stored as? Bool).map { .bool($0) }
            case .int: value = (stored as? Int).map { .int($0) }
            case .text: value = (stored as? String).map { .text($0) }
            case .list: value = (stored as? [String]).map { .list($0) }
            }
            if let value, setting.accepts(value) { out[setting.key] = value }
        }
        return out
    }
}
