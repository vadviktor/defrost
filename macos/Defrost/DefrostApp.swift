import SwiftUI
import DefrostCore

@main
struct DefrostApp: App {
    @StateObject private var viewModel = MainViewModel()
    @StateObject private var updaterService = SparkleUpdaterService()

    init() {
        SentrySetup.startIfConfigured()
    }

    var body: some Scene {
        WindowGroup("Defrost") {
            MainContentView(viewModel: viewModel, updaterService: updaterService)
                .preferredColorScheme(viewModel.preferredColorScheme)
                .frame(minWidth: 1080, minHeight: 720)
                .task {
                    await viewModel.startLifecycle()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 860)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    updaterService.checkForUpdates()
                }
                .disabled(!updaterService.canCheckForUpdates)
            }

            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    viewModel.isSettingsSheetPresented = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandMenu("S3 Actions") {
                Button("Upload Selected Local File") {
                    if let file = viewModel.selectedLocalFile, !file.isDirectory {
                        viewModel.startUpload(localFile: file)
                    }
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(viewModel.selectedLocalFile == nil || viewModel.selectedLocalFile?.isDirectory == true || viewModel.selectedBucket == nil)

                Button("Download Selected S3 Object") {
                    if let obj = viewModel.selectedS3Object, !obj.isPrefix {
                        viewModel.startDownload(remoteObject: obj)
                    }
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(viewModel.selectedS3Object == nil || viewModel.selectedS3Object?.isPrefix == true)

                Button("Restore from Glacier…") {
                    if let obj = viewModel.selectedS3Object, obj.canStartRestore {
                        viewModel.restoreTargetObject = obj
                    }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(viewModel.selectedS3Object?.canStartRestore != true)

                Divider()

                Button("Search All Buckets") {
                    viewModel.activeSection = .search
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("Refresh Active Bucket") {
                    Task { await viewModel.refreshCurrentBucket() }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Transfers & Glacier Queue") {
                    viewModel.isTransfersSheetPresented = true
                }
                .keyboardShortcut("t", modifiers: [.command, .option])
            }
        }
    }
}
