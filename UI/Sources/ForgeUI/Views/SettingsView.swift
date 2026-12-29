import ForgeCore
import SharedUI
import SwiftUI
import UniformTypeIdentifiers

public struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var apiKey = ""
    @State private var importing = false
    @State private var report: ImportReport?
    @State private var importError: String?
    @State private var connectingHealth = false
    @State private var hubURL = ""
    @State private var hubToken = ""
    @State private var hubHost = ""
    @State private var syncSetupError: String?
    @State private var exporting = false
    @State private var exportDocument: ForgeExportDocument?

    public init() {}

    public var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                LookSection()
                Section("Units") {
                    PickerRow("Weight", selection: $model.unit, options: [WeightUnit.lb, .kg]) { $0 == .lb ? "Pounds (lb)" : "Kilograms (kg)" }
                }.listRowBackground(ThemeColor.card.view)
                Section("Training") {
                    StepperRow("Default rest", value: $model.defaultRestSeconds, in: 15...600, step: 15) { Units.clock(seconds: $0) }
                    ToggleRow("Suggested targets", subtitle: "Numbers to aim for, from your past sessions", isOn: $model.targetsOn)
                    NavigationLink("Bodyweight") { BodyweightView() }
                    NavigationLink("Changes and undo") { ChangesView() }
                }.listRowBackground(ThemeColor.card.view)
                if model.healthAvailable {
                    Section {
                        LabeledContent("Status", value: connectingHealth ? "Waiting for permission…" : (model.healthEnabled ? "Connected" : "Not connected"))
                        Button(model.healthEnabled ? "Disconnect Apple Health" : "Connect Apple Health") {
                            connectingHealth = true
                            Task {
                                await model.setHealthEnabled(!model.healthEnabled)
                                connectingHealth = false
                            }
                        }
                        .disabled(connectingHealth)
                    } header: { Text("Apple Health") } footer: {
                        Text("Finished workouts are saved to Health, and sleep, HRV and resting heart rate are read so your Mac and Claude can see recovery next to training.")
                    }.listRowBackground(ThemeColor.card.view)
                }
                Section {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("Status").textRole(.caption).foregroundStyle(ThemeColor.dim)
                        Text(model.syncStatus)
                    }
                    if let detail = model.syncErrorDetail {
                        DisclosureGroup("Details") {
                            Text(detail).textRole(.footnote).foregroundStyle(ThemeColor.dim).textSelection(.enabled)
                        }
                    }
                    if model.syncConfigured {
                        Button { Task { await model.syncNow() } } label: { if model.syncing { ProgressView() } else { Text("Sync now") } }
                            .disabled(model.syncing)
                        Button("Remove sync setup", role: .destructive) { model.clearSyncConfig() }
                    } else {
                        TextField("Hub address (https://…)", text: $hubURL)
                            #if os(iOS)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                            #endif
                        SecureField("Token", text: $hubToken)
                        TextField("Host header (only if you connect by IP)", text: $hubHost)
                            #if os(iOS)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            #endif
                        Button("Connect") {
                            do { try model.saveSyncConfig(url: hubURL, token: hubToken, hostHeader: hubHost); hubToken = ""; syncSetupError = nil; Task { await model.syncNow() } }
                            catch { syncSetupError = (error as? ForgeError)?.message ?? "\(error)" }
                        }
                        .disabled(hubURL.isEmpty || hubToken.isEmpty)
                        if let syncSetupError { Text(syncSetupError).textRole(.footnote).foregroundStyle(ThemeColor.danger) }
                    }
                } header: { Text("Sync") } footer: {
                    Text("Keeps your phone, Mac and Claude on the same workouts. The token comes from the hub's tokens file.")
                }.listRowBackground(ThemeColor.card.view)
                TendingSection()
                Section {
                    SecureField("Hevy API key", text: $apiKey)
                    Button { runImport() } label: {
                        if importing { ProgressView() } else { Text("Import from Hevy") }
                    }
                    .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty || importing)
                    if let report {
                        Text("Added \(report.exercises.added) exercises, \(report.routines.added) routines, \(report.workouts.added) workouts. Skipped \(report.workouts.skipped + report.routines.skipped + report.exercises.skipped) already here.")
                            .textRole(.footnote)
                        ForEach(report.warnings.prefix(3), id: \.self) { Text($0).textRole(.caption).foregroundStyle(ThemeColor.dim) }
                    }
                    if let importError { Text(importError).textRole(.footnote).foregroundStyle(ThemeColor.danger) }
                } header: { Text("Hevy") } footer: {
                    Text("Create a key at hevy.com → Settings → Developer. It's only used for this import and isn't stored. Running the import again only adds what's new.")
                }.listRowBackground(ThemeColor.card.view)
                GoalsSection()
                Section("Library") {
                    Button("Add starter exercises") { Task { await model.addStarterLibrary() } }
                    Button("Export all data…") {
                        do { exportDocument = ForgeExportDocument(data: try model.exportData()); exporting = true } catch { model.lastError = "Export failed: \(error)" }
                    }
                    LabeledContent("Exercises", value: "\(model.exercises.count)")
                    LabeledContent("Workouts", value: "\(model.routines.count)")
                    LabeledContent("Routines", value: "\(model.guides.count)")
                    LabeledContent("Logged workouts", value: "\(model.workouts.count)")
                }.listRowBackground(ThemeColor.card.view)
                if let error = model.lastError {
                    Section("Last error") { Text(error).textRole(.footnote); Button("Clear") { model.lastError = nil } }.listRowBackground(ThemeColor.card.view)
                }
            }
            .formStyle(.grouped)
            .rowsInList()
            .listSurface()
            .navigationTitle("Settings")
            .fileExporter(isPresented: $exporting, document: exportDocument, contentType: .json, defaultFilename: "forge-export") { _ in }
        }
    }

    private func runImport() {
        importing = true
        importError = nil
        report = nil
        let key = apiKey.trimmingCharacters(in: .whitespaces)
        Task {
            do { report = try await model.importHevy(apiKey: key); apiKey = "" } catch {
                importError = (error as? ForgeError)?.message ?? "\(error)"
            }
            importing = false
        }
    }
}

/// The optional playlist tending server: its status once set up, else the fields to set it up.
private struct TendingSection: View {
    @Environment(AppModel.self) private var model
    @State private var address = ""
    @State private var token = ""
    @State private var host = ""
    @State private var setupError: String?

    var body: some View {
        Section {
            if model.tendingConfigured {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Status").textRole(.caption).foregroundStyle(ThemeColor.dim)
                    if let status = model.tendNowStatus { TendStatusLine(status: status) } else { Text("Ready") }
                }
                Button("Tend now") { Task { await model.tendNow() } }
                    .disabled(working)
                Button("Remove tending setup", role: .destructive) { model.clearTendingConfig() }
            } else {
                TextField("Server address (https://…)", text: $address)
                    #if os(iOS)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    #endif
                SecureField("Token", text: $token)
                TextField("Host header (only if you connect by IP)", text: $host)
                    #if os(iOS)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    #endif
                Button("Save") {
                    do { try model.saveTendingConfig(url: address, token: token, hostHeader: host); token = ""; setupError = nil }
                    catch { setupError = (error as? ForgeError)?.message ?? "\(error)" }
                }
                .disabled(address.isEmpty || token.isEmpty)
                if let setupError { Text(setupError).textRole(.footnote).foregroundStyle(ThemeColor.danger) }
            }
        } header: { Text("Playlist tending") } footer: {
            Text("Optional. After a workout, asks your playlist server to tend the playlists marked for it.")
        }.listRowBackground(ThemeColor.card.view)
    }

    private var working: Bool {
        if case .working = model.tendNowStatus { true } else { false }
    }
}

/// The export as a file the system's save dialog can write.
struct ForgeExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration _: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
