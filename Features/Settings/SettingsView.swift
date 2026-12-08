import SwiftUI

#if canImport(OrchardDomain)
import OrchardDomain
#endif
#if canImport(OrchardServices)
import OrchardServices
#endif
#if canImport(HealthKit)
import HealthKit
#endif

/// Comprehensive Application Settings screen featuring 7-day signing guard status,
/// real Apple HealthKit connection, privacy-first local telemetry, and AI Assistant settings.
public struct SettingsView: View {
    @EnvironmentObject private var container: AppContainer

    // Signing Guard
    private let signingGuard = SigningGuard()
    @State private var showSigningHelpSheet: Bool = false

    // HealthKit Status
    @State private var healthStatusMessage: String = "Έτοιμο για σύνδεση"
    @State private var isRequestingHealth: Bool = false

    // Telemetry
    @AppStorage("orchard_telemetry_enabled") private var telemetryEnabled: Bool = true
    @State private var telemetryEventCount: Int = 0
    @State private var showLogsSheet: Bool = false
    @State private var recentLogs: [TelemetryEvent] = []
    @State private var exportedLogURL: URL? = nil
    @State private var showShareSheet: Bool = false
    @State private var showClearConfirmAlert: Bool = false

    // AI Assistant
    @AppStorage("orchard_ai_enabled") private var aiEnabled: Bool = true
    @AppStorage("orchard_ai_provider") private var selectedAIProvider: String = "gemini"
    @State private var apiKey: String = ""
    @AppStorage("orchard_gemini_preferred_model") private var preferredGeminiModel: String = "auto"
    @State private var showApiKeySavedToast: Bool = false
    @State private var isTestingGeminiConnection: Bool = false
    @State private var geminiTestResult: ConnectionTestResult? = nil

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                // 0. Personal Plan & Features Section
                personalPlanAndFeaturesSection

                // 1. 7-Day Signing Expiry Banner Section
                signingGuardSection

                // 2. Real Apple Health Section
                appleHealthSection

                // 3. Local Privacy-First Telemetry Section
                telemetrySection

                // 4. AI Assistant Section
                aiAssistantSection

                // 5. About & Architecture Section
                aboutSection
            }
            .navigationTitle(String(localized: "tab_settings"))
            .sheet(isPresented: $showSigningHelpSheet) {
                signingHelpSheet
            }
            .sheet(isPresented: $showLogsSheet) {
                telemetryLogsSheet
            }
            .sheet(isPresented: $showShareSheet) {
                if let url = exportedLogURL {
                    ShareSheet(activityItems: [url])
                }
            }
            .alert("Εκκαθάριση Τοπικών Logs;", isPresented: $showClearConfirmAlert) {
                Button("Ακύρωση", role: .cancel) {}
                Button("Εκκαθάριση", role: .destructive) {
                    clearTelemetryLogs()
                }
            } message: {
                Text("Όλα τα τοπικά διαγνωστικά συμβάντα θα διαγραφούν οριστικά από τη συσκευή.")
            }
            .task {
                await loadTelemetryStats()
                loadApiKeyForSelectedProvider()
                UserDefaults.standard.removeObject(forKey: "orchard_ai_api_key")
            }
            .onChange(of: selectedAIProvider) { _, _ in
                loadApiKeyForSelectedProvider()
                geminiTestResult = nil
            }
        }
    }

    // MARK: - 0. Personal Plan & Features Section
    private var personalPlanAndFeaturesSection: some View {
        Section(header: Text("ΠΡΟΣΩΠΙΚΟ ΠΡΟΓΡΑΜΜΑ & ΛΕΙΤΟΥΡΓΙΕΣ")) {
            // Summary of active plan
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(container.plan.settings.planLabel ?? "Πρόγραμμα #1")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(OrchardColors.text)
                    Spacer()
                    if let sport = container.plan.settings.sport {
                        Text(sport)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.blue.opacity(0.12))
                            .foregroundStyle(Color.blue)
                            .clipShape(Capsule())
                    }
                }

                HStack(spacing: 12) {
                    Label("Αφύπνιση: \(container.plan.settings.wake)", systemImage: "sun.max.fill")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(.secondary)

                    Text("•").foregroundStyle(.secondary)

                    Label(String(format: "Στόχος Νερού: %.1fL", container.targetWaterMl / 1000.0), systemImage: "drop.fill")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(Color.cyan)
                }
            }
            .padding(.vertical, 4)

            // Toggle Fasting
            Toggle("Διαλειμματική Νηστεία (Fasting)", isOn: $container.isFastingEnabled)
                .tint(Color.purple)

            if container.isFastingEnabled {
                Picker("Πρωτόκολλο", selection: $container.fastingProtocol) {
                    ForEach(FastingProtocol.allCases, id: \.self) { proto in
                        Text(proto.titleGreek).tag(proto)
                    }
                }
            }

            // Toggle Goal Tracking & Coaching
            Toggle("Στόχος Βάρους & Coaching", isOn: $container.isGoalTrackingEnabled)
                .tint(OrchardColors.appleRed)

            if container.isGoalTrackingEnabled {
                Picker("Στόχος Coaching", selection: $container.coachingGoal) {
                    ForEach(CoachingGoal.allCases, id: \.self) { goal in
                        Text(goal.titleGreek).tag(goal)
                    }
                }

                Stepper(value: $container.targetGoalWeightKg, in: 40.0...150.0, step: 0.5) {
                    HStack {
                        Text("Στόχος Βάρους:")
                        Spacer()
                        Text(String(format: "%.1f kg", container.targetGoalWeightKg))
                            .fontWeight(.bold)
                    }
                }
            }
        }
    }

    // MARK: - 1. 7-Day Signing Expiry Banner
    private var signingGuardSection: some View {
        Section(header: Text("ΠΙΣΤΟΠΟΙΗΤΙΚΟ ΕΓΚΑΤΑΣΤΑΣΗΣ (7-DAY SIDELOAD)")) {
            let hours = signingGuard.hoursRemaining
            let days = signingGuard.daysRemaining

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(signingBannerColor(hours: hours).opacity(0.18))
                            .frame(width: 40, height: 40)

                        Image(systemName: signingBannerIcon(hours: hours))
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(signingBannerColor(hours: hours))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(signingBannerTitle(hours: hours, days: days))
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(OrchardColors.text)

                        Text(signingBannerSubtitle(hours: hours))
                            .font(.system(size: 12, design: .rounded))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }

                Divider()

                Button {
                    Haptics.selection()
                    showSigningHelpSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "questionmark.circle")
                        Text("Πώς να ανανεώσετε μέσω Xcode")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(OrchardColors.appleRed)
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 4)
        }
    }

    private func signingBannerColor(hours: Int) -> Color {
        if hours > 48 {
            return OrchardColors.leafGreen
        } else if hours > 2 {
            return Color.orange
        } else {
            return OrchardColors.appleRed
        }
    }

    private func signingBannerIcon(hours: Int) -> String {
        if hours > 48 {
            return "checkmark.shield.fill"
        } else if hours > 2 {
            return "exclamationmark.shield.fill"
        } else {
            return "xmark.shield.fill"
        }
    }

    private var currentKeychainAccount: AIKeychainAccount {
        selectedAIProvider == "cloud" ? .cloud : .gemini
    }

    private func loadApiKeyForSelectedProvider() {
        apiKey = KeychainStore.shared.getAPIKey(for: currentKeychainAccount) ?? ""
    }

    private func signingBannerTitle(hours: Int, days: Int) -> String {
        if !signingGuard.hasEmbeddedProvisioningProfile {
            return "Προφίλ Ανάπτυξης / Simulator"
        }
        if hours > 48 {
            return "Ενεργό Προφίλ: \(days) ημέρες απομένουν"
        } else if hours > 2 {
            return "Προσοχή: Λήγει σε \(hours) ώρες"
        } else {
            return "Κρίσιμο: Λήγει άμεσα (< 2 ώρες)!"
        }
    }

    private func signingBannerSubtitle(hours: Int) -> String {
        if !signingGuard.hasEmbeddedProvisioningProfile {
            return "Δεν βρέθηκε embedded.mobileprovision (ενεργό μόνο σε sideloaded iPhone)."
        }
        if hours > 48 {
            return "Το προφίλ σας λειτουργεί κανονικά."
        } else if hours > 2 {
            return "Συνδέστε τη συσκευή στο Mac για ανανέωση."
        } else {
            return "Απαιτείται άμεση επανασύνδεση στο Xcode."
        }
    }

    private var signingHelpSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: "laptopcomputer.and.iphone")
                        .font(.system(size: 32))
                        .foregroundStyle(OrchardColors.appleRed)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Ανανέωση 7 Ημερών (Apple ID)")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(OrchardColors.text)
                        Text("Προσωπικό Πιστοποιητικό Sideloading")
                            .font(.system(size: 13, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 10)

                Divider()

                VStack(alignment: .leading, spacing: 14) {
                    helpStepRow(number: "1", title: "Σύνδεση", text: "Συνδέστε το iPhone στο Mac σας με καλώδιο USB-C ή μέσω τοπικού Wi-Fi.")
                    helpStepRow(number: "2", title: "Xcode", text: "Ανοίξτε το Orchard.xcodeproj στο Xcode.")
                    helpStepRow(number: "3", title: "Εκτέλεση (Run)", text: "Επιλέξτε το iPhone σας ως προορισμό και πατήστε το πλήκτρο Run (Cmd + R).")
                    helpStepRow(number: "4", title: "Ολοκλήρωση", text: "Το πιστοποιητικό ανανεώνεται αυτόματα για άλλες 7 ημέρες χωρίς καμία απώλεια στα δεδομένα σας.")
                }

                Spacer()

                Button("Το κατάλαβα") {
                    showSigningHelpSheet = false
                }
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(OrchardColors.appleRed)
                .foregroundStyle(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(20)
            .navigationTitle("Οδηγίες Xcode")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func helpStepRow(number: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .frame(width: 26, height: 26)
                .background(OrchardColors.appleRed.opacity(0.12))
                .foregroundStyle(OrchardColors.appleRed)
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(OrchardColors.text)
                Text(text)
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 2. Real Apple Health Section
    private var appleHealthSection: some View {
        Section(header: Text("APPLE HEALTH (HEALTHKIT)")) {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(OrchardColors.appleRed)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Συγχρονισμός Υγείας")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(OrchardColors.text)

                    Text(healthStatusMessage)
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    requestHealthKitAuth()
                } label: {
                    if isRequestingHealth {
                        ProgressView()
                    } else {
                        Text("Σύνδεση")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(OrchardColors.appleRed.opacity(0.12))
                            .foregroundStyle(OrchardColors.appleRed)
                            .clipShape(Capsule())
                    }
                }
                .buttonStyle(.plain)
            }

            Text("Συγχρονίζει αυτόματα προπονήσεις, ενεργές θερμίδες και καταγραφές διατροφής με το Apple Health.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func requestHealthKitAuth() {
        Haptics.selection()
        isRequestingHealth = true
        Task {
            do {
                let success = try await container.healthStore.requestAuthorization()
                await MainActor.run {
                    isRequestingHealth = false
                    if success {
                        healthStatusMessage = "Συνδεδεμένο & Ενεργό ✅"
                        Haptics.success()
                    } else {
                        healthStatusMessage = "Μη εξουσιοδοτημένο"
                        Haptics.warning()
                    }
                }
            } catch {
                await MainActor.run {
                    isRequestingHealth = false
                    healthStatusMessage = "Σφάλμα σύνδεσης"
                    Haptics.error()
                }
            }
        }
    }

    // MARK: - 3. Local Privacy-First Telemetry Section
    private var telemetrySection: some View {
        Section(header: Text("ΤΟΠΙΚΟ ΑΡΧΕΙΟ ΤΗΛΕΜΕΤΡΙΑΣ (PRIVACY-FIRST)")) {
            Toggle("Ενεργοποίηση Τοπικών Logs", isOn: $telemetryEnabled)
                .font(.system(size: 15, weight: .medium, design: .rounded))

            VStack(alignment: .leading, spacing: 4) {
                Text("\(telemetryEventCount) τοπικά συμβάντα καταγεγραμμένα")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(OrchardColors.text)

                Text("100% ιδιωτικότητα. Κανένα δεδομένο δεν αποστέλλεται σε εξωτερικούς διακομιστές. Αποθηκεύονται μόνο τοπικά στη συσκευή.")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)

            HStack(spacing: 12) {
                Button {
                    Haptics.selection()
                    Task {
                        recentLogs = await TelemetryService.shared.getRecentEvents(limit: 50)
                        showLogsSheet = true
                    }
                } label: {
                    Text("Προβολή Logs")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                }

                Spacer()

                Button {
                    Haptics.selection()
                    Task {
                        if let url = await TelemetryService.shared.exportLogs() {
                            exportedLogURL = url
                            showShareSheet = true
                        }
                    }
                } label: {
                    Text("Εξαγωγή JSONL")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                }

                Spacer()

                Button(role: .destructive) {
                    Haptics.selection()
                    showClearConfirmAlert = true
                } label: {
                    Text("Καθαρισμός")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private func loadTelemetryStats() async {
        let events = await TelemetryService.shared.getRecentEvents(limit: 1000)
        await MainActor.run {
            self.telemetryEventCount = events.count
        }
    }

    private func clearTelemetryLogs() {
        Task {
            await TelemetryService.shared.clearLogs()
            await loadTelemetryStats()
            Haptics.success()
        }
    }

    private var telemetryLogsSheet: some View {
        NavigationStack {
            List {
                if recentLogs.isEmpty {
                    Text("Δεν υπάρχουν καταγεγραμμένα συμβάντα.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(recentLogs.indices, id: \.self) { idx in
                        let event = recentLogs[idx]
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(event.type)
                                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundStyle(OrchardColors.text)
                                Spacer()
                                Text(event.timestamp, style: .time)
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                            if let params = event.parameters, !params.isEmpty {
                                Text(params.description)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .navigationTitle("Τοπικά Logs JSONL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Κλείσιμο") {
                        showLogsSheet = false
                    }
                }
            }
        }
    }

    // MARK: - 4. AI Assistant Section
    private var aiAssistantSection: some View {
        Section(header: Text("AI ΒΟΗΘΟΣ ΔΙΑΤΡΟΦΗΣ")) {
            Toggle("Ενεργοποίηση AI Βοηθού", isOn: $aiEnabled)
                .font(.system(size: 15, weight: .medium, design: .rounded))

            if aiEnabled {
                Picker("Πάροχος AI", selection: $selectedAIProvider) {
                    Text("Google Gemini (Bring Your Own Key)").tag("gemini")
                    Text("On-Device (Apple Intelligence)").tag("on_device")
                    Text("Cloud (OpenAI / Anthropic)").tag("cloud")
                }

                if selectedAIProvider == "gemini" || selectedAIProvider == "cloud" {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(selectedAIProvider == "gemini" ? "Gemini API Key (AIzaSy...):" : "Cloud API Key (sk-...):")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)

                        SecureField(selectedAIProvider == "gemini" ? "AIzaSy..." : "sk-...", text: $apiKey)
                            .font(.system(size: 14, design: .monospaced))
                            .textFieldStyle(.roundedBorder)

                        HStack(spacing: 12) {
                            Button {
                                KeychainStore.shared.saveAPIKey(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: currentKeychainAccount)
                                Haptics.success()
                                showApiKeySavedToast = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                    showApiKeySavedToast = false
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "lock.shield.fill")
                                    Text(showApiKeySavedToast ? "Αποθηκεύτηκε! ✅" : "Αποθήκευση 🔒")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                }
                                .foregroundStyle(showApiKeySavedToast ? OrchardColors.leafGreen : OrchardColors.appleRed)
                            }

                            if selectedAIProvider == "gemini" {
                                Spacer()

                                Button {
                                    Haptics.selection()
                                    isTestingGeminiConnection = true
                                    geminiTestResult = nil
                                    Task {
                                        let provider = GeminiLLMProvider(
                                            apiKey: apiKey.isEmpty ? nil : apiKey,
                                            preferredModel: preferredGeminiModel
                                        )
                                        let result = try? await provider.testConnection()
                                        await MainActor.run {
                                            isTestingGeminiConnection = false
                                            geminiTestResult = result
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        if isTestingGeminiConnection {
                                            ProgressView()
                                                .scaleEffect(0.8)
                                        } else {
                                            Image(systemName: "bolt.fill")
                                        }
                                        Text("Δοκιμή Fallback")
                                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    }
                                    .foregroundStyle(OrchardColors.appleRed)
                                }
                                .disabled(isTestingGeminiConnection)
                            }
                        }

                        // Preferred Starting Model Selector
                        if selectedAIProvider == "gemini" {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("ΠΡΟΤΙΜΩΜΕΝΟ ΜΟΝΤΕΛΟ ΕΚΚΙΝΗΣΗΣ:")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .tracking(0.6)

                                Picker("Μοντέλο Εκκίνησης", selection: $preferredGeminiModel) {
                                    Text("⚡ Αυτόματη Ιεραρχία (3.x ➔ 2.5 ➔ 2.0 ➔ 1.5)").tag("auto")
                                    ForEach(GeminiLLMProvider.availableModelMetadata) { model in
                                        Text("\(model.displayName) (\(model.category))").tag(model.id)
                                    }
                                }
                                .pickerStyle(.menu)
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                            }
                            .padding(.top, 4)
                        }

                        // Connection Test Result Banner
                        if let test = geminiTestResult {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Image(systemName: test.isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                        .foregroundStyle(test.isSuccess ? OrchardColors.leafGreen : Color.orange)
                                    Text(test.isSuccess ? "Σύνδεση Επιτυχής!" : "Σφάλμα Σύνδεσης")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundStyle(test.isSuccess ? OrchardColors.leafGreen : Color.orange)
                                    Spacer()
                                    if test.isSuccess {
                                        Text("\(Int(test.latencyMs))ms")
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Text(test.message)
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(8)
                            .background(test.isSuccess ? OrchardColors.leafGreen.opacity(0.1) : Color.orange.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .padding(.top, 4)
                        }
                    }
                    .padding(.vertical, 4)

                    // Gemini Fallback Chain Visualization
                    if selectedAIProvider == "gemini" {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("ΑΛΥΣΙΔΑ FALLBACK (FREE TIER)")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .tracking(0.6)
                                Spacer()
                                Text("12 Μοντέλα (3.x, 2.5, 2.0, 1.5)")
                                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(OrchardColors.appleRed.opacity(0.12))
                                    .foregroundStyle(OrchardColors.appleRed)
                                    .clipShape(Capsule())
                            }

                            ForEach(Array(GeminiLLMProvider.availableModelMetadata.enumerated()), id: \.element.id) { index, model in
                                HStack(alignment: .center, spacing: 6) {
                                    Text("\(index + 1).")
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack(spacing: 4) {
                                            Text(model.displayName)
                                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                            Text("(\(model.category))")
                                                .font(.system(size: 9, weight: .regular, design: .rounded))
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            Text("\(model.rpmFree) RPM")
                                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                        }
                                        Text(model.descriptionGreek)
                                            .font(.system(size: 9, design: .rounded))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)

                                if index < GeminiLLMProvider.availableModelMetadata.count - 1 {
                                    HStack {
                                        Spacer()
                                        Image(systemName: "arrow.down")
                                            .font(.system(size: 7, weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                        Spacer()
                                    }
                                }
                            }

                            Text("Σε περίπτωση rate limit (429) ή υπερφόρτωσης (503), η εφαρμογή μεταβαίνει αυτόματα στο επόμενο διαθέσιμο μοντέλο χωρίς καμία διακοπή.")
                                .font(.system(size: 10, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.top, 2)
                        }
                        .padding(10)
                        .background(Color(uiColor: .secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }

            Text("Ο ντετερμινιστικός πυρήνας της εφαρμογής λειτουργεί 100% offline χωρίς καμία απαίτηση AI.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 5. About Section
    private var aboutSection: some View {
        Section(header: Text("ΣΧΕΤΙΚΑ ΜΕ ΤΟ THE DIAΤΡΟΦΗ PROJECT")) {
            HStack {
                Text("Έκδοση")
                Spacer()
                Text("2.0.0 (Modular Protocol & BYOK AI)")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("Αρχιτεκτονική")
                Spacer()
                Text("Pure Swift Domain Core")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("Ασφάλεια & Ιδιωτικότητα")
                Spacer()
                Text("100% On-Device")
                    .foregroundStyle(OrchardColors.leafGreen)
            }
        }
    }
}

/// Helper UIKit Activity Share Sheet for SwiftUI
struct ShareSheet: UIViewControllerRepresentable {
    var activityItems: [Any]
    var applicationActivities: [UIActivity]? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: applicationActivities)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

#Preview {
    SettingsView()
        .environmentObject(AppContainer.shared)
}
