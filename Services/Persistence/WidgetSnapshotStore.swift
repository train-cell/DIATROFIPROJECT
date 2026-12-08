import Foundation
#if canImport(OrchardDomain)
import OrchardDomain
#endif

/// Manages persistence of WidgetTodaySnapshot inside the shared App Group container.
public struct WidgetSnapshotStore: @unchecked Sendable {
    public static let appGroupIdentifier = "group.com.skyd3n.orchard"
    public static let snapshotKey = "orchard.widget.today_snapshot"
    public static let pendingMealIdsKey = "orchard.widget.pending_meal_ids"

    private let userDefaults: UserDefaults

    public init(userDefaults: UserDefaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard) {
        self.userDefaults = userDefaults
    }

    /// Saves the current snapshot to the shared App Group UserDefaults.
    public func save(snapshot: WidgetTodaySnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            userDefaults.set(data, forKey: Self.snapshotKey)
        }
    }

    /// Loads the latest snapshot from the shared App Group UserDefaults.
    public func load() -> WidgetTodaySnapshot? {
        guard let data = userDefaults.data(forKey: Self.snapshotKey),
              let snapshot = try? JSONDecoder().decode(WidgetTodaySnapshot.self, from: data) else {
            return nil
        }
        return snapshot
    }

    /// Records a meal ID tapped from the Widget so the main app can reconcile it into logs.
    public func recordPendingMealLog(mealId: String) {
        guard !mealId.isEmpty else { return }
        var ids = userDefaults.stringArray(forKey: Self.pendingMealIdsKey) ?? []
        if !ids.contains(mealId) {
            ids.append(mealId)
            userDefaults.set(ids, forKey: Self.pendingMealIdsKey)
        }
    }

    /// Consumes and clears any pending meal IDs logged via the Widget.
    public func consumePendingMealLogs() -> [String] {
        let ids = userDefaults.stringArray(forKey: Self.pendingMealIdsKey) ?? []
        if !ids.isEmpty {
            userDefaults.removeObject(forKey: Self.pendingMealIdsKey)
        }
        return ids
    }
}
