import XCTest
@testable import OrchardServices

struct TestFoodResponse: Codable, Equatable, Sendable {
    let title: String
    let kcal: Double
    let protein: Double
    let carbs: Double
    let fat: Double
}

final class LLMRouterTests: XCTestCase {

    func testMockProviderGeneratesStructuredResponse() async throws {
        let mock = MockLLMProvider()
        let isAvailable = await mock.isAvailable()
        XCTAssertTrue(isAvailable)

        let response = try await mock.generate(
            prompt: "Chicken and rice",
            systemPrompt: "Estimate calories and macros",
            schema: TestFoodResponse.self
        )

        XCTAssertFalse(response.title.isEmpty)
        XCTAssertGreaterThan(response.kcal, 0)
    }

    func testRouterPriorityFallback() async throws {
        // Given: on-device unavailable, cloud unavailable (no key), mock available
        let onDevice = AppleOnDeviceProvider(forceAvailable: false)
        let cloud = CloudLLMProvider(apiKey: nil)
        let mock = MockLLMProvider()

        let router = LLMRouter(
            appleOnDevice: onDevice,
            cloud: cloud,
            mock: mock,
            isEnabled: true
        )

        let active = await router.activeProvider()
        XCTAssertEqual(active?.id, "mock")

        let response = try await router.generate(
            prompt: "Salad",
            systemPrompt: "Nutrition",
            schema: TestFoodResponse.self
        )
        XCTAssertGreaterThan(response.kcal, 0)
    }

    func testRouterRespectsDisabledKillswitch() async {
        let mock = MockLLMProvider()
        let router = LLMRouter(
            mock: mock,
            isEnabled: false
        )

        do {
            _ = try await router.generate(
                prompt: "Steak",
                systemPrompt: "Nutrition",
                schema: TestFoodResponse.self
            )
            XCTFail("Should throw when AI is disabled")
        } catch {
            // Expected
        }
    }

    func testKeychainStoreSaveAndRetrieve() {
        let store = KeychainStore(inMemory: true)
        let testKey = "sk-test-12345678"

        store.saveAPIKey(testKey)
        XCTAssertEqual(store.getAPIKey(), testKey)

        store.deleteAPIKey()
        XCTAssertNil(store.getAPIKey())
    }

    func testKeychainStoreIsolatesGeminiAndCloudAccounts() {
        let store = KeychainStore(inMemory: true)
        store.saveAPIKey("AIzaSy_TEST_GEMINI_KEY", for: .gemini)
        store.saveAPIKey("sk-openai-test-key", for: .cloud)

        XCTAssertEqual(store.getAPIKey(for: .gemini), "AIzaSy_TEST_GEMINI_KEY")
        XCTAssertEqual(store.getAPIKey(for: .cloud), "sk-openai-test-key")

        // Saving a Gemini key into the cloud slot must never be handed back to CloudLLMProvider
        store.saveAPIKey("AIzaSy_ACCIDENTAL_KEY", for: .cloud)
        XCTAssertNil(store.getAPIKey(for: .cloud), "Gemini AIza keys must be blocked from third-party cloud provider")
    }

    func testAppleOnDeviceProviderNeverReturnsFabricatedData() async {
        let provider = AppleOnDeviceProvider()
        let available = await provider.isAvailable()
        XCTAssertFalse(available, "Unimplemented on-device provider must report unavailable")

        do {
            _ = try await provider.generate(
                prompt: "Chicken",
                systemPrompt: "Estimate",
                schema: TestFoodResponse.self
            )
            XCTFail("AppleOnDeviceProvider must throw unavailable rather than returning fake macros")
        } catch LLMError.unavailable {
            // Expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testKillSwitchSingleSourceOfTruthDefaultsToTrue() throws {
        let suiteName = "test.orchard.killswitch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertTrue(LLMRouter.isAIEnabledInUserDefaults(defaults), "Unset kill-switch must default to true")

        defaults.set(false, forKey: "orchard_ai_enabled")
        XCTAssertFalse(LLMRouter.isAIEnabledInUserDefaults(defaults), "Explicit false must disable AI")

        defaults.set(true, forKey: "orchard_ai_enabled")
        XCTAssertTrue(LLMRouter.isAIEnabledInUserDefaults(defaults))
    }

    func testFakeHealthStoreWaterIdempotencyAndUndo() async throws {
        let store = FakeHealthStore()
        try await store.writeWaterLog(ml: 500, date: Date(), syncIdentifier: "orchard.water.2026-12-07")
        try await store.writeWaterLog(ml: 1000, date: Date(), syncIdentifier: "orchard.water.2026-12-07")

        let savedAfterUpdate = await store.savedWaterSamples["orchard.water.2026-12-07"]
        XCTAssertEqual(savedAfterUpdate, 1000.0, "Idempotent sync identifier must replace total water")

        try await store.deleteWaterLog(syncIdentifier: "orchard.water.2026-12-07")
        let savedAfterDelete = await store.savedWaterSamples["orchard.water.2026-12-07"]
        XCTAssertNil(savedAfterDelete, "Undo/reset must remove water sample from HealthStore")
    }
}
