import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct TrainingSetupView: View {
    @ObservedObject var model: TrainingModel
    @Environment(\.dismiss) private var dismiss
    @State private var showingFilePicker = false
    @State private var fileKind: TrainingSetupFile = .client
    @State private var editingLogin = false
    @State private var username = ""
    @State private var password = ""
    @State private var problem: String?
    @State private var copiedBuildCommand = false

    private let releases = URL(string: "https://github.com/LeelaChessZero/lczero-client/releases/tag/v34")!
    private let goInstaller = URL(string: "https://go.dev/dl/")!

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "checklist")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(mint)
                    .frame(width: 42, height: 42)
                    .background(mint.opacity(0.09), in: .rect(cornerRadius: 10))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Training Setup")
                        .font(.system(size: 24, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Connect this Mac to Leela Chess Zero.")
                        .font(.subheadline)
                        .foregroundStyle(muted)
                }
            }

            client
            login

            if let problem {
                Label(problem, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("training-setup-error")
            }

            HStack {
                if model.setup.isComplete {
                    Label("Ready to start training", systemImage: "checkmark.circle")
                        .font(.callout)
                        .foregroundStyle(mint)
                }
                Spacer()
                Button(model.setup.isComplete ? "Done" : "Close") { dismiss() }
                    .buttonStyle(DashboardButton(primary: model.setup.isComplete))
                    .accessibilityIdentifier("close-training-setup")
            }
        }
        .padding(22)
        .frame(width: 540)
        .foregroundStyle(ink)
        .background(canvas)
        .fileImporter(isPresented: $showingFilePicker, allowedContentTypes: fileKind == .client ? [.data] : [.json],
                      onCompletion: importFile)
        .onAppear { model.checkSetup() }
    }

    private var client: some View {
        card("Official Training Client", complete: model.setup.clientInstalled) {
            if !model.setup.clientInstalled {
                note("Download the macOS client from Leela Chess Zero, then choose the downloaded file.")
            } else if model.setup.architecture == .intel {
                note("This Intel client requires Rosetta.")
            } else if model.setup.architecture == .appleSilicon {
                note("Apple Silicon client installed.")
            }

            HStack(spacing: 8) {
                Button(model.setup.clientInstalled ? "Replace Client…" : "Choose Client…") {
                    chooseFile(.client)
                }
                .buttonStyle(DashboardButton(primary: !model.setup.clientInstalled))
                .accessibilityIdentifier("import-training-client")
                Link("Official Download", destination: releases)
                    .buttonStyle(DashboardButton())
            }

            if !model.setup.clientInstalled || model.setup.architecture == .intel {
                DisclosureGroup("Build for Apple Silicon") {
                    if let script = Bundle.main.url(forResource: "build-training-client", withExtension: "sh") {
                        VStack(alignment: .leading, spacing: 7) {
                            note("Install Go and the Xcode Command Line Tools. Paste the copied command into Terminal, then choose lc0-training-client-arm64 from Downloads.")
                            HStack(spacing: 8) {
                                Link("Get Go", destination: goInstaller)
                                Button(copiedBuildCommand ? "Copied" : "Copy Build Command") {
                                    let quotedPath = script.path.replacingOccurrences(of: "'", with: "'\\''")
                                    NSPasteboard.general.clearContents()
                                    copiedBuildCommand = NSPasteboard.general.setString(
                                        "/bin/bash '\(quotedPath)'", forType: .string)
                                }
                                .buttonStyle(DashboardButton())
                            }
                        }
                        .padding(.top, 7)
                    }
                }
                .font(.callout)
            }
        }
    }

    private var login: some View {
        card("Training Login", complete: model.setup.username != nil) {
            if let savedUsername = model.setup.username, !editingLogin {
                HStack(spacing: 8) {
                    Text(savedUsername)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(muted)
                    Spacer()
                    Button("Change Login") {
                        username = savedUsername
                        editingLogin = true
                        problem = nil
                    }
                    .buttonStyle(DashboardButton())
                    .accessibilityIdentifier("edit-training-login")
                }
            } else {
                note("Use your existing Lc0 login or choose a username and a password dedicated to Lc0.")
                HStack(spacing: 8) {
                    TextField("Username", text: $username)
                        .accessibilityIdentifier("training-username")
                    SecureField("Training password", text: $password)
                        .accessibilityIdentifier("training-password")
                }
                .textFieldStyle(.roundedBorder)

                HStack(spacing: 8) {
                    Button("Import Login…") { chooseFile(.login) }
                        .buttonStyle(DashboardButton())
                        .accessibilityIdentifier("import-training-login")
                    Spacer()
                    if editingLogin {
                        Button("Cancel") { finishLogin() }
                            .buttonStyle(DashboardButton())
                    }
                    Button("Save Login", action: saveLogin)
                        .buttonStyle(DashboardButton(primary: true))
                        .disabled(username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                        .accessibilityIdentifier("save-training-login")
                }
            }
        }
    }

    private func card<Content: View>(_ title: String, complete: Bool,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Label(complete ? "Ready" : "Required",
                      systemImage: complete ? "checkmark.circle.fill" : "circle")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(complete ? mint : muted)
            }
            content()
        }
        .padding(13)
        .background(surface, in: .rect(cornerRadius: 11))
        .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(panelStroke) }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
    }

    private func chooseFile(_ kind: TrainingSetupFile) {
        fileKind = kind
        problem = nil
        showingFilePicker = true
    }

    private func importFile(_ result: Result<URL, Error>) {
        do {
            let file = try result.get()
            let access = file.startAccessingSecurityScopedResource()
            defer { if access { file.stopAccessingSecurityScopedResource() } }
            try model.importSetupFile(file, as: fileKind)
            if fileKind == .login { finishLogin() }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func saveLogin() {
        do {
            try model.saveTrainingLogin(username: username, password: password)
            finishLogin()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func finishLogin() {
        username = ""
        password = ""
        problem = nil
        editingLogin = false
    }
}
