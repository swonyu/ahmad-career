import SwiftUI
#if DEBUG && CAREER_FILES_STANDALONE_CONTROL
import CryptoKit
import Foundation
import UniformTypeIdentifiers
#endif

@main
struct AhmadCareerApp: App {
    #if os(iOS) && !(DEBUG && CAREER_FILES_STANDALONE_CONTROL)
    @StateObject private var nativeStore = CareerAppEnvironment.makeCareerStore()
    #endif
    var body: some Scene {
        WindowGroup("Career Finder") {
            #if os(iOS)
            #if DEBUG && CAREER_FILES_STANDALONE_CONTROL
            FilesStandaloneControl()
            #else
            NativeCareerRoot().environmentObject(nativeStore)
            #endif
            #else
            CareerWorkspace()
            #endif
        }
        #if os(macOS)
        .defaultSize(width: 1240, height: 850)
        #endif
    }
}

#if DEBUG && CAREER_FILES_STANDALONE_CONTROL
private struct FilesStandaloneControl: View {
    @State private var selecting = false
    @State private var receipt = "No PDF selected"

    var body: some View {
        VStack {
            Button("Choose PDF") { selecting = true }
                .accessibilityIdentifier("files.control.choose")
            Text(receipt).accessibilityIdentifier("files.control.receipt")
        }
        .fileImporter(isPresented: $selecting, allowedContentTypes: [.pdf]) { result in
            switch result {
            case .success(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    let bytes = try Data(contentsOf: url)
                    let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
                    receipt = "\(url.lastPathComponent)|\(hash)"
                } catch { receipt = "read-error" }
            case .failure: receipt = "selection-error"
            }
        }
    }
}
#endif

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
