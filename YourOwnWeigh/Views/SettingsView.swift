import SwiftUI
import YOWKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var changingConnection = false
    @State private var confirmingDisconnect = false
    @State private var confirmingHealthRemoval = false
    @State private var healthRemovalResult: String?

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Server") {
                    LabeledContent("Address", value: model.server?.absoluteString ?? "")
                    LabeledContent("Person", value: model.person?.name ?? "")
                    Button("Change Server or Person…") { changingConnection = true }
                }

                Section {
                    Toggle("Write to Apple Health", isOn: Binding(
                        get: { model.healthEnabled },
                        set: { enabled in
                            if enabled { Task { await model.enableHealth() } } else { model.healthEnabled = false }
                        }
                    ))
                    .disabled(!HealthExporter.isAvailable)
                    .accessibilityIdentifier("healthToggle")
                    if model.healthEnabled {
                        ForEach(HealthQuantity.allCases) { quantity in
                            Toggle(quantity.title, isOn: Binding(
                                get: { model.healthQuantities.contains(quantity) },
                                set: { enabled in
                                    if enabled {
                                        model.healthQuantities.insert(quantity)
                                        Task { await model.enableHealth() }
                                    } else {
                                        model.healthQuantities.remove(quantity)
                                    }
                                }
                            ))
                        }
                    }
                } header: {
                    Text("Apple Health")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Each reading is written once. Turning a type off stops new writes and leaves what is already in Health. Health has no place for muscle, water or bone mass.")
                        if let note = model.healthNote { Text(note).foregroundStyle(.orange) }
                    }
                }

                Section {
                    Picker("Weight Unit", selection: $model.unit) {
                        ForEach(WeightUnit.allCases) { Text($0.title).tag($0) }
                    }
                }

                Section {
                    Button("Sync Now") { Task { await model.sync() } }
                    Button("Reload All Readings") { Task { await model.sync(full: true) } }
                    LabeledContent("Sync on New Weigh-In", value: model.pushState.title)
                } header: {
                    Text("Sync")
                } footer: {
                    SyncStatusView().frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(model.syncState == .syncing)

                Section {
                    Button("Remove This App's Data from Health…", role: .destructive) {
                        confirmingHealthRemoval = true
                    }
                    .disabled(!HealthExporter.isAvailable)
                    Button("Disconnect…", role: .destructive) { confirmingDisconnect = true }
                } footer: {
                    if let healthRemovalResult { Text(healthRemovalResult) }
                }
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $changingConnection) {
                NavigationStack {
                    ConnectionForm { changingConnection = false }
                        .navigationTitle("Server")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { changingConnection = false }
                            }
                        }
                }
            }
            .confirmationDialog(
                "Remove every reading this app wrote to Apple Health?",
                isPresented: $confirmingHealthRemoval, titleVisibility: .visible
            ) {
                Button("Remove from Health", role: .destructive) {
                    Task {
                        switch await model.removeEverythingFromHealth() {
                        case .success(let count):
                            healthRemovalResult = String(localized: "Removed \(count) samples from Health and turned writing off.")
                        case .failure(let error):
                            healthRemovalResult = error.localizedDescription
                        }
                    }
                }
            } message: {
                Text("Data from other apps is not touched. Writing to Health is turned off afterwards.")
            }
            .confirmationDialog(
                "Disconnect from this server?", isPresented: $confirmingDisconnect, titleVisibility: .visible
            ) {
                Button("Disconnect", role: .destructive) { model.disconnect() }
            } message: {
                Text("Readings stored on this phone are removed. Data already in Apple Health stays.")
            }
        }
    }
}
