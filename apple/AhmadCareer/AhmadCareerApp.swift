import SwiftUI

@main
struct AhmadCareerApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(CareerNotificationAppDelegate.self) private var notificationDelegate
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var nativeStore = CareerAppEnvironment.makeCareerStore()

    init() { CareerSearchAlerts.registerBackgroundRefresh() }
    #endif
    var body: some Scene {
        WindowGroup("Career Finder") {
            #if os(iOS)
            NativeCareerRoot().environmentObject(nativeStore)
                #if DEBUG
                .environment(\.openURL, OpenURLAction { url in
                    if CareerAppEnvironment.isUIAcceptance && ProcessInfo.processInfo.environment["CAREER_UI_INTERCEPT_EXTERNAL_POSTING"] == "1" {
                        CareerAppEnvironment.recordAcceptedExternalURL(url)
                        return .handled
                    }
                    return .systemAction
                })
                #endif
                .task(id: scenePhase == .active) {
                    guard scenePhase == .active else { return }
                    await Task.yield()
                    await CareerSearchAlerts.shared.refreshPermission()
                    #if DEBUG
                    if CareerAppEnvironment.isUIAcceptance && ProcessInfo.processInfo.environment["CAREER_UI_SEARCH_ALERT_PARALLEL_CHECKS"] == "1" {
                        async let first = CareerSearchAlerts.shared.checkIfDue()
                        async let second = CareerSearchAlerts.shared.checkIfDue()
                        _ = await (first, second)
                        return
                    }
                    #endif
                    await CareerSearchAlerts.shared.checkIfDue()
                }
            #else
            CareerWorkspace()
            #endif
        }
        #if os(macOS)
        .defaultSize(width: 1240, height: 850)
        #endif
    }
}

private struct CareerWorkspace: View {
    @State private var reloadID = 0
    @State private var confirmReload = false

    var body: some View {
        NavigationStack {
            CareerWebView(reloadID: reloadID)
                .navigationTitle("Career Finder")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .automatic) {
                        Button {
                            confirmReload = true
                        } label: {
                            Label("Reload workspace", systemImage: "arrow.clockwise")
                        }
                        .help("Reload the bundled workspace after saving or exporting unsaved work.")
                    }
                }
        }
        .confirmationDialog("Reload the workspace?",isPresented:$confirmReload,titleVisibility:.visible) {
            Button("Discard unsaved work and reload",role:.destructive) {reloadID += 1}
            Button("Keep working",role:.cancel) {}
        } message: {
            Text("Unsaved drafts and changes that failed to save will be lost. Save or export your notes first. Saved records stay on this device.")
        }
        #if os(macOS)
        .frame(minWidth: 760, minHeight: 560)
        #endif
    }
}
