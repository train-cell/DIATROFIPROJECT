import Foundation
#if canImport(HealthKit)
import HealthKit
#endif
#if canImport(OrchardDomain)
import OrchardDomain
#endif

// MARK: - HealthStore Errors

public enum HealthStoreError: Error, LocalizedError, Equatable {
    case healthDataUnavailable
    case notAuthorized
    case sampleNotFound
    case queryFailed(String)
    case underlying(String)

    public var errorDescription: String? {
        switch self {
        case .healthDataUnavailable:
            return "Apple Health data is unavailable on this device."
        case .notAuthorized:
            return "HealthKit permissions were not granted."
        case .sampleNotFound:
            return "The requested HealthKit sample was not found."
        case .queryFailed(let msg):
            return "HealthKit query failed: \(msg)"
        case .underlying(let msg):
            return msg
        }
    }
}

// MARK: - HealthStore Protocol

public protocol HealthStoreProtocol: Sendable {
    /// Requests user authorization for reading workouts & energy, and writing dietary entries.
    func requestAuthorization() async throws -> Bool

    /// Reads recorded workouts in the specified date range.
    func readWorkouts(from startDate: Date, to endDate: Date) async throws -> [TrainingSession]

    /// Reads basal and active energy burned in the specified date range.
    func readEnergyBurned(from startDate: Date, to endDate: Date) async throws -> EnergyBurned

    /// Reads basal and active energy burned for a single calendar day.
    func readEnergyBurned(for date: Date, calendar: Calendar) async throws -> EnergyBurned

    /// Reads sleep stages & duration for the specified date (from preceding evening to wake time).
    func readSleepAnalysis(for date: Date, calendar: Calendar) async throws -> SleepEntry?

    /// Writes a dietary LogEntry (calories and macros) to Apple Health.
    /// Uses idempotent metadata sync identifier: `HKMetadataKeySyncIdentifier = "orchard.<logEntryId>"`.
    /// Note: Orchard NEVER writes active energy burned to avoid double-counting Apple Watch data.
    @discardableResult
    func writeDietaryLog(_ entry: LogEntry, item: PlanItem?) async throws -> String

    /// Deletes the dietary log matching the sync identifier from HealthKit (Undo functionality).
    func deleteDietaryLog(syncIdentifier: String) async throws

    /// Deletes the dietary log corresponding to the specified LogEntry UUID (Undo functionality).
    func deleteDietaryLog(for entryId: UUID) async throws

    /// Writes a water hydration entry (in milliliters) to Apple Health with an idempotent sync identifier.
    @discardableResult
    func writeWaterLog(ml: Double, date: Date, syncIdentifier: String) async throws -> String

    /// Deletes a water hydration entry matching the sync identifier from Apple Health (Undo functionality).
    func deleteWaterLog(syncIdentifier: String) async throws
}

extension HealthStoreProtocol {
    public func readEnergyBurned(for date: Date, calendar: Calendar = .current) async throws -> EnergyBurned {
        let startOfDay = calendar.startOfDay(for: date)
        guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else {
            return EnergyBurned()
        }
        return try await readEnergyBurned(from: startOfDay, to: endOfDay)
    }

    public func readSleepAnalysis(for date: Date) async throws -> SleepEntry? {
        try await readSleepAnalysis(for: date, calendar: .current)
    }

    public func deleteDietaryLog(for entryId: UUID) async throws {
        try await deleteDietaryLog(syncIdentifier: "orchard.\(entryId.uuidString)")
    }

    @discardableResult
    public func writeWaterLog(ml: Double, date: Date = Date(), syncIdentifier: String = "orchard.water.\(UUID().uuidString)") async throws -> String {
        return syncIdentifier
    }

    public func deleteWaterLog(syncIdentifier: String) async throws {}
}

// MARK: - Fake Health Store (In-Memory for Previews & Unit Tests)

/// An in-memory dietary sample stored by `FakeHealthStore`.
public struct FakeDietarySample: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var syncIdentifier: String
    public var date: Date
    public var kcal: Double
    public var protein: Double
    public var carbs: Double
    public var fat: Double
    public var logEntryId: UUID

    public init(
        id: UUID = UUID(),
        syncIdentifier: String,
        date: Date,
        kcal: Double,
        protein: Double = 0.0,
        carbs: Double = 0.0,
        fat: Double = 0.0,
        logEntryId: UUID
    ) {
        self.id = id
        self.syncIdentifier = syncIdentifier
        self.date = date
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.logEntryId = logEntryId
    }
}

/// Thread-safe in-memory mock HealthStore actor for previews, simulator, and unit tests.
public actor FakeHealthStore: HealthStoreProtocol {
    public var isAvailable: Bool
    public var isAuthorized: Bool
    public var shouldFailAuthorization: Bool

    public private(set) var savedSamples: [FakeDietarySample]
    public private(set) var savedWaterSamples: [String: Double] = [:]
    public var mockWorkouts: [TrainingSession]
    public var mockEnergyBurned: EnergyBurned
    public var mockEnergyBurnedByDate: [Date: EnergyBurned]
    public var mockSleepEntry: SleepEntry? = nil

    // Call tracking
    public private(set) var requestAuthorizationCalls: Int
    public private(set) var writeDietaryLogCalls: Int
    public private(set) var deleteDietaryLogCalls: Int

    public init(
        isAvailable: Bool = true,
        isAuthorized: Bool = true,
        shouldFailAuthorization: Bool = false,
        mockWorkouts: [TrainingSession] = [],
        mockEnergyBurned: EnergyBurned = EnergyBurned(),
        mockEnergyBurnedByDate: [Date: EnergyBurned] = [:]
    ) {
        self.isAvailable = isAvailable
        self.isAuthorized = isAuthorized
        self.shouldFailAuthorization = shouldFailAuthorization
        self.mockWorkouts = mockWorkouts
        self.mockEnergyBurned = mockEnergyBurned
        self.mockEnergyBurnedByDate = mockEnergyBurnedByDate
        self.savedSamples = []
        self.requestAuthorizationCalls = 0
        self.writeDietaryLogCalls = 0
        self.deleteDietaryLogCalls = 0
    }

    public func setShouldFailAuthorization(_ value: Bool) {
        self.shouldFailAuthorization = value
    }

    public func setIsAuthorized(_ value: Bool) {
        self.isAuthorized = value
    }

    public func setMockWorkouts(_ workouts: [TrainingSession]) {
        self.mockWorkouts = workouts
    }

    public func setMockEnergyBurned(_ energy: EnergyBurned) {
        self.mockEnergyBurned = energy
    }

    public func setMockSleepEntry(_ entry: SleepEntry?) {
        self.mockSleepEntry = entry
    }

    public func setSavedSamples(_ samples: [FakeDietarySample]) {
        self.savedSamples = samples
    }

    public func requestAuthorization() async throws -> Bool {
        requestAuthorizationCalls += 1
        if shouldFailAuthorization {
            throw HealthStoreError.notAuthorized
        }
        return isAuthorized
    }

    public func readWorkouts(from startDate: Date, to endDate: Date) async throws -> [TrainingSession] {
        guard isAuthorized else { throw HealthStoreError.notAuthorized }
        return mockWorkouts.filter { session in
            guard let start = session.startDate else { return false }
            return start >= startDate && start <= endDate
        }
    }

    public func readEnergyBurned(from startDate: Date, to endDate: Date) async throws -> EnergyBurned {
        guard isAuthorized else { throw HealthStoreError.notAuthorized }
        if let match = mockEnergyBurnedByDate.first(where: { $0.key >= startDate && $0.key <= endDate }) {
            return match.value
        }
        return mockEnergyBurned
    }

    public func readEnergyBurned(for date: Date, calendar: Calendar = .current) async throws -> EnergyBurned {
        let startOfDay = calendar.startOfDay(for: date)
        guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else {
            return EnergyBurned()
        }
        return try await readEnergyBurned(from: startOfDay, to: endOfDay)
    }

    public func readSleepAnalysis(for date: Date, calendar: Calendar = .current) async throws -> SleepEntry? {
        guard isAuthorized else { throw HealthStoreError.notAuthorized }
        return mockSleepEntry
    }

    @discardableResult
    public func writeDietaryLog(_ entry: LogEntry, item: PlanItem? = nil) async throws -> String {
        writeDietaryLogCalls += 1
        guard isAuthorized else { throw HealthStoreError.notAuthorized }

        let syncId = "orchard.\(entry.id.uuidString)"

        // Idempotency: Always replace any existing sample with this sync identifier
        savedSamples.removeAll { $0.syncIdentifier == syncId }

        // Skipped meals do not add dietary samples
        if entry.status == .skipped {
            return syncId
        }

        let macros = CalorieEngine.consumedMacros(for: entry, baseItem: item)
        if macros.kcal == 0 && macros.protein == 0 && macros.carbs == 0 && macros.fat == 0 {
            return syncId
        }

        let sample = FakeDietarySample(
            syncIdentifier: syncId,
            date: entry.timestamp,
            kcal: macros.kcal,
            protein: macros.protein,
            carbs: macros.carbs,
            fat: macros.fat,
            logEntryId: entry.id
        )
        savedSamples.append(sample)
        return syncId
    }

    public func deleteDietaryLog(syncIdentifier: String) async throws {
        deleteDietaryLogCalls += 1
        savedSamples.removeAll { $0.syncIdentifier == syncIdentifier }
    }

    public func deleteDietaryLog(for entryId: UUID) async throws {
        try await deleteDietaryLog(syncIdentifier: "orchard.\(entryId.uuidString)")
    }

    @discardableResult
    public func writeWaterLog(ml: Double, date: Date = Date(), syncIdentifier: String) async throws -> String {
        guard isAuthorized else { throw HealthStoreError.notAuthorized }
        guard ml > 0 else { return syncIdentifier }
        savedWaterSamples[syncIdentifier] = ml
        return syncIdentifier
    }

    public func deleteWaterLog(syncIdentifier: String) async throws {
        savedWaterSamples.removeValue(forKey: syncIdentifier)
    }
}

// MARK: - Production HealthKit Store

#if canImport(HealthKit)
/// Production HealthKit adapter for iOS and watchOS.
public final class HealthKitStore: HealthStoreProtocol, @unchecked Sendable {
    private let healthStore: HKHealthStore

    public init(healthStore: HKHealthStore = HKHealthStore()) {
        self.healthStore = healthStore
    }

    public static var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    public func requestAuthorization() async throws -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthStoreError.healthDataUnavailable
        }

        guard let dietaryEnergyType = HKQuantityType.quantityType(forIdentifier: .dietaryEnergyConsumed),
              let proteinType = HKQuantityType.quantityType(forIdentifier: .dietaryProtein),
              let carbsType = HKQuantityType.quantityType(forIdentifier: .dietaryCarbohydrates),
              let fatType = HKQuantityType.quantityType(forIdentifier: .dietaryFatTotal),
              let activeEnergyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
              let basalEnergyType = HKQuantityType.quantityType(forIdentifier: .basalEnergyBurned),
              let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else {
            throw HealthStoreError.underlying("Unable to create HealthKit types.")
        }

        let workoutType = HKObjectType.workoutType()
        let hrvType = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN)
        let restingHeartRateType = HKQuantityType.quantityType(forIdentifier: .restingHeartRate)

        // Write types: Dietary nutrition & hydration only.
        // NOTE: Orchard NEVER writes activeEnergyBurned. This prevents double-counting Apple Watch activity.
        var typesToShare: Set<HKSampleType> = [
            dietaryEnergyType,
            proteinType,
            carbsType,
            fatType
        ]
        if let waterType = HKQuantityType.quantityType(forIdentifier: .dietaryWater) {
            typesToShare.insert(waterType)
        }

        // Read types: Workouts, burned energy, sleep analysis, HRV, and resting heart rate.
        var typesToRead: Set<HKObjectType> = [
            workoutType,
            activeEnergyType,
            basalEnergyType,
            sleepType
        ]
        if let hrvType = hrvType { typesToRead.insert(hrvType) }
        if let restingHeartRateType = restingHeartRateType { typesToRead.insert(restingHeartRateType) }

        return try await withCheckedThrowingContinuation { continuation in
            healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead) { success, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: success)
                }
            }
        }
    }

    public func readWorkouts(from startDate: Date, to endDate: Date) async throws -> [TrainingSession] {
        guard HKHealthStore.isHealthDataAvailable() else {
            return []
        }

        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: .workoutType(),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let workouts = samples as? [HKWorkout] else {
                    continuation.resume(returning: [])
                    return
                }

                let sessions = workouts.map { workout -> TrainingSession in
                    let kcal = workout.totalEnergyBurned?.doubleValue(for: .kilocalorie())
                    let durationMin = Int(workout.duration / 60.0)
                    let title = Self.formatWorkoutTitle(type: workout.workoutActivityType)

                    return TrainingSession(
                        id: workout.uuid.uuidString,
                        startDate: workout.startDate,
                        endDate: workout.endDate,
                        durationMinutes: durationMin,
                        estKcal: kcal,
                        actualKcal: kcal,
                        isActual: true,
                        title: title
                    )
                }
                continuation.resume(returning: sessions)
            }
            healthStore.execute(query)
        }
    }

    public func readEnergyBurned(from startDate: Date, to endDate: Date) async throws -> EnergyBurned {
        guard HKHealthStore.isHealthDataAvailable() else {
            return EnergyBurned()
        }

        async let active = querySum(for: .activeEnergyBurned, unit: .kilocalorie(), start: startDate, end: endDate)
        async let basal = querySum(for: .basalEnergyBurned, unit: .kilocalorie(), start: startDate, end: endDate)

        let (activeKcal, basalKcal) = try await (active, basal)
        return EnergyBurned(basalKcal: basalKcal, activeKcal: activeKcal)
    }

    public func readSleepAnalysis(for date: Date, calendar: Calendar = .current) async throws -> SleepEntry? {
        guard HKHealthStore.isHealthDataAvailable() else {
            return nil
        }
        guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else {
            return nil
        }

        // Night window: from 18:00 (6 PM) yesterday to 14:00 (2 PM) on the target date
        let startOfDay = calendar.startOfDay(for: date)
        guard let windowStart = calendar.date(byAdding: .hour, value: -6, to: startOfDay),
              let windowEnd = calendar.date(byAdding: .hour, value: 14, to: startOfDay) else {
            return nil
        }

        async let samplesTask = querySleepSamples(sleepType: sleepType, start: windowStart, end: windowEnd)
        async let hrvTask = queryLatestSampleValue(
            for: .heartRateVariabilitySDNN,
            unit: HKUnit.secondUnit(with: .milli),
            start: windowStart,
            end: windowEnd
        )
        async let rhrTask = queryLatestSampleValue(
            for: .restingHeartRate,
            unit: HKUnit.count().unitDivided(by: .minute()),
            start: windowStart,
            end: windowEnd
        )

        let (categorySamples, hrvVal, rhrVal) = try await (samplesTask, hrvTask, rhrTask)
        guard !categorySamples.isEmpty else {
            return nil
        }

        var deepSeconds: TimeInterval = 0
        var remSeconds: TimeInterval = 0
        var coreSeconds: TimeInterval = 0
        var awakeSeconds: TimeInterval = 0
        var inBedSeconds: TimeInterval = 0
        var totalAsleepSeconds: TimeInterval = 0

        for sample in categorySamples {
            let duration = sample.endDate.timeIntervalSince(sample.startDate)
            guard duration > 0 else { continue }

            switch sample.value {
            case HKCategoryValueSleepAnalysis.asleepDeep.rawValue:
                deepSeconds += duration
                totalAsleepSeconds += duration
            case HKCategoryValueSleepAnalysis.asleepREM.rawValue:
                remSeconds += duration
                totalAsleepSeconds += duration
            case HKCategoryValueSleepAnalysis.asleepCore.rawValue:
                coreSeconds += duration
                totalAsleepSeconds += duration
            case HKCategoryValueSleepAnalysis.awake.rawValue:
                awakeSeconds += duration
            case HKCategoryValueSleepAnalysis.inBed.rawValue:
                inBedSeconds += duration
            default:
                if sample.value == HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue {
                    totalAsleepSeconds += duration
                    coreSeconds += duration
                }
            }
        }

        if inBedSeconds == 0 {
            inBedSeconds = totalAsleepSeconds + awakeSeconds
        }

        let deepMin = Int(deepSeconds / 60.0)
        let remMin = Int(remSeconds / 60.0)
        let coreMin = Int(coreSeconds / 60.0)
        let awakeMin = Int(awakeSeconds / 60.0)
        let inBedMin = Int(inBedSeconds / 60.0)
        let asleepMin = Int(totalAsleepSeconds / 60.0)

        let entry = SleepEntry(
            date: date,
            rating: 4,
            tags: [],
            asleepMinutes: asleepMin,
            deepSleepMinutes: deepMin,
            remSleepMinutes: remMin,
            coreSleepMinutes: coreMin,
            awakeMinutes: awakeMin,
            inBedMinutes: inBedMin,
            hrvMs: hrvVal,
            restingHeartRateBpm: rhrVal
        )

        return entry
    }

    private func querySleepSamples(
        sleepType: HKCategoryType,
        start: Date,
        end: Date
    ) async throws -> [HKCategorySample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: sleepType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: (samples as? [HKCategorySample]) ?? [])
            }
            healthStore.execute(query)
        }
    }

    private func queryLatestSampleValue(
        for identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        end: Date
    ) async -> Double? {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: identifier) else {
            return nil
        }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: quantityType,
                predicate: predicate,
                limit: 1,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, _ in
                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: sample.quantity.doubleValue(for: unit))
            }
            healthStore.execute(query)
        }
    }

    private func querySum(
        for identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        end: Date
    ) async throws -> Double {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: identifier) else {
            return 0.0
        }

        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: quantityType,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                let sum = statistics?.sumQuantity()?.doubleValue(for: unit) ?? 0.0
                continuation.resume(returning: sum)
            }
            healthStore.execute(query)
        }
    }

    @discardableResult
    public func writeDietaryLog(_ entry: LogEntry, item: PlanItem? = nil) async throws -> String {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthStoreError.healthDataUnavailable
        }

        let syncId = "orchard.\(entry.id.uuidString)"

        // Idempotency: Remove any existing samples for this sync identifier first
        try await deleteDietaryLog(syncIdentifier: syncId)

        if entry.status == .skipped {
            return syncId
        }

        let macros = CalorieEngine.consumedMacros(for: entry, baseItem: item)
        if macros.kcal == 0 && macros.protein == 0 && macros.carbs == 0 && macros.fat == 0 {
            return syncId
        }

        let metadata: [String: Any] = [
            HKMetadataKeySyncIdentifier: syncId,
            HKMetadataKeySyncVersion: 1
        ]

        var samplesToSave: [HKSample] = []

        if macros.kcal > 0, let energyType = HKQuantityType.quantityType(forIdentifier: .dietaryEnergyConsumed) {
            let energyQuantity = HKQuantity(unit: .kilocalorie(), doubleValue: macros.kcal)
            let sample = HKQuantitySample(type: energyType, quantity: energyQuantity, start: entry.timestamp, end: entry.timestamp, metadata: metadata)
            samplesToSave.append(sample)
        }

        if macros.protein > 0, let proteinType = HKQuantityType.quantityType(forIdentifier: .dietaryProtein) {
            let quantity = HKQuantity(unit: .gram(), doubleValue: macros.protein)
            let sample = HKQuantitySample(type: proteinType, quantity: quantity, start: entry.timestamp, end: entry.timestamp, metadata: metadata)
            samplesToSave.append(sample)
        }

        if macros.carbs > 0, let carbsType = HKQuantityType.quantityType(forIdentifier: .dietaryCarbohydrates) {
            let quantity = HKQuantity(unit: .gram(), doubleValue: macros.carbs)
            let sample = HKQuantitySample(type: carbsType, quantity: quantity, start: entry.timestamp, end: entry.timestamp, metadata: metadata)
            samplesToSave.append(sample)
        }

        if macros.fat > 0, let fatType = HKQuantityType.quantityType(forIdentifier: .dietaryFatTotal) {
            let quantity = HKQuantity(unit: .gram(), doubleValue: macros.fat)
            let sample = HKQuantitySample(type: fatType, quantity: quantity, start: entry.timestamp, end: entry.timestamp, metadata: metadata)
            samplesToSave.append(sample)
        }

        guard !samplesToSave.isEmpty else {
            return syncId
        }

        return try await withCheckedThrowingContinuation { continuation in
            healthStore.save(samplesToSave) { success, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: syncId)
                }
            }
        }
    }

    public func deleteDietaryLog(syncIdentifier: String) async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            return
        }

        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, operatorType: .equalTo, value: syncIdentifier)
        let sampleTypes: [HKSampleType] = [
            HKQuantityType.quantityType(forIdentifier: .dietaryEnergyConsumed),
            HKQuantityType.quantityType(forIdentifier: .dietaryProtein),
            HKQuantityType.quantityType(forIdentifier: .dietaryCarbohydrates),
            HKQuantityType.quantityType(forIdentifier: .dietaryFatTotal)
        ].compactMap { $0 }

        for sampleType in sampleTypes {
            let samples = try await querySamples(for: sampleType, predicate: predicate)
            if !samples.isEmpty {
                try await deleteSamples(samples)
            }
        }
    }

    @discardableResult
    public func writeWaterLog(ml: Double, date: Date = Date(), syncIdentifier: String) async throws -> String {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthStoreError.healthDataUnavailable
        }
        guard ml > 0, let waterType = HKQuantityType.quantityType(forIdentifier: .dietaryWater) else {
            return syncIdentifier
        }

        // Idempotency: replace any existing water sample with the same sync identifier
        try await deleteWaterLog(syncIdentifier: syncIdentifier)

        let quantity = HKQuantity(unit: .literUnit(with: .milli), doubleValue: ml)
        let metadata: [String: Any] = [
            HKMetadataKeySyncIdentifier: syncIdentifier,
            HKMetadataKeySyncVersion: 1
        ]
        let sample = HKQuantitySample(type: waterType, quantity: quantity, start: date, end: date, metadata: metadata)

        return try await withCheckedThrowingContinuation { continuation in
            healthStore.save(sample) { _, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: syncIdentifier)
                }
            }
        }
    }

    public func deleteWaterLog(syncIdentifier: String) async throws {
        guard HKHealthStore.isHealthDataAvailable(),
              let waterType = HKQuantityType.quantityType(forIdentifier: .dietaryWater) else {
            return
        }

        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, operatorType: .equalTo, value: syncIdentifier)
        let samples = try await querySamples(for: waterType, predicate: predicate)
        if !samples.isEmpty {
            try await deleteSamples(samples)
        }
    }

    private func querySamples(for sampleType: HKSampleType, predicate: NSPredicate) async throws -> [HKSample] {
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: sampleType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: samples ?? [])
                }
            }
            healthStore.execute(query)
        }
    }

    private func deleteSamples(_ samples: [HKSample]) async throws {
        return try await withCheckedThrowingContinuation { continuation in
            healthStore.delete(samples) { success, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    private static func formatWorkoutTitle(type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: return "Running"
        case .cycling: return "Cycling"
        case .swimming: return "Swimming"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Strength Training"
        case .walking: return "Walking"
        case .highIntensityIntervalTraining: return "HIIT"
        case .yoga: return "Yoga"
        case .crossTraining: return "Cross Training"
        case .pilates: return "Pilates"
        case .boxing: return "Boxing"
        case .martialArts: return "Martial Arts"
        default: return "Workout"
        }
    }
}
#endif
