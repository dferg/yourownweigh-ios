import BackgroundTasks
import SwiftData
import SwiftUI

@main
struct YourOwnWeighApp: App {
    @UIApplicationDelegateAdaptor(PushDelegate.self) private var pushDelegate
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .modelContainer(model.container)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: Task { await model.sync() }
            case .background: model.scheduleBackgroundRefresh()
            default: break
            }
        }
        .backgroundTask(.appRefresh(AppModel.refreshTaskIdentifier)) {
            await model.backgroundRefresh()
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isConfigured {
            TabView {
                Tab("Summary", systemImage: "figure.stand") { SummaryView() }
                Tab("History", systemImage: "list.bullet") { HistoryView() }
                Tab("Settings", systemImage: "gearshape") { SettingsView() }
            }
        } else {
            SetupView()
        }
    }
}
