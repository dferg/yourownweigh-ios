import SwiftUI
import UniformTypeIdentifiers
import YOWKit

/// Address, password and (for private certificates) a certificate authority,
/// followed by choosing whose readings this phone shows.
struct ConnectionForm: View {
    @Environment(AppModel.self) private var model
    var onConnected: () -> Void = {}

    @State private var address = ""
    @State private var password = ""
    @State private var certificates: [TrustedCertificate] = []
    @State private var checking = false
    @State private var problem: String?
    @State private var people: [Person]?
    @State private var checkedServer: URL?
    @State private var importing = false
    @FocusState private var focus: Field?

    private enum Field { case address, password }

    var body: some View {
        Form {
            if let people, let checkedServer {
                Section {
                    ForEach(people) { person in
                        Button {
                            model.connect(server: checkedServer, password: password, certificates: certificates, person: person)
                            onConnected()
                        } label: {
                            HStack {
                                Label(person.name, systemImage: "person.crop.circle")
                                Spacer()
                                Text(person.shortName).foregroundStyle(.secondary).monospaced()
                            }
                            .contentShape(.rect)
                        }
                        .tint(.primary)
                    }
                } header: {
                    Text("Who uses this phone?")
                } footer: {
                    Text("Only this person's readings are shown and written to Apple Health.")
                }
                Section {
                    Button("Use a Different Server") { self.people = nil }
                }
            } else {
                Section {
                    TextField("Server address", text: $address, prompt: Text("scale.example.net"))
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .address)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .accessibilityIdentifier("address")
                    SecureField("Sync API password", text: $password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit { Task { await check() } }
                        .accessibilityIdentifier("password")
                } header: {
                    Text("YourOwnWeigh Server")
                } footer: {
                    Text("The password is the one under Settings › Sync API Password on the server. It is stored in this phone's keychain.")
                }

                Section {
                    ForEach(certificates) { certificate in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(certificate.summary)
                            Text(certificate.fingerprint)
                                .font(.caption2).monospaced().foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { certificates.remove(atOffsets: $0) }
                    Button("Add Certificate Authority…", systemImage: "checkmark.shield") { importing = true }
                } header: {
                    Text("Private Certificate")
                } footer: {
                    Text("Only needed when the server uses a certificate your phone does not already trust, such as one issued by Caddy's internal authority. Choose the authority's root certificate file.")
                }

                if let problem {
                    Section {
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("problem")
                    }
                }

                Section {
                    Button {
                        Task { await check() }
                    } label: {
                        HStack {
                            Text("Connect")
                            Spacer()
                            if checking { ProgressView() }
                        }
                        .contentShape(.rect)
                    }
                    .disabled(checking || address.isEmpty || password.isEmpty)
                    .accessibilityIdentifier("connect")
                } footer: {
                    if address.lowercased().hasPrefix("http://") {
                        Text("Over http the password travels unencrypted. Use it only on a network you trust.")
                    }
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.x509Certificate, .data, .plainText]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let found = (try? Data(contentsOf: url)).map(TrustedCertificate.parse) ?? []
            if found.isEmpty {
                problem = String(localized: "That file does not contain a certificate.")
            } else {
                problem = nil
                for certificate in found where !certificates.contains(certificate) {
                    certificates.append(certificate)
                }
            }
        }
        .onAppear {
            if address.isEmpty, let server = model.server {
                address = server.absoluteString
                certificates = model.certificates
            }
            #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            if let url = environment["YOW_TEST_URL"] { address = url }
            if let secret = environment["YOW_TEST_PASSWORD"] { password = secret }
            #endif
        }
    }

    private func check() async {
        let server: URL
        do {
            server = try ServerAddress.parse(address)
        } catch {
            problem = switch error {
            case .empty: String(localized: "Enter the server's address.")
            case .unsupportedScheme: String(localized: "The address must start with https:// or http://.")
            case .hasPath: String(localized: "Enter only the server's address, without a path.")
            case .hasCredentials: String(localized: "Leave the user name and password out of the address.")
            case .invalid: String(localized: "That does not look like a server address.")
            }
            return
        }
        checking = true
        problem = nil
        defer { checking = false }
        do {
            let found = try await model.people(at: server, password: password, certificates: certificates)
            if found.isEmpty {
                problem = String(localized: "The server has no people yet. Add one in its dashboard first.")
            } else {
                checkedServer = server
                people = found
            }
        } catch {
            problem = error.message
        }
    }
}

struct SetupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ConnectionForm()
                .navigationTitle("YourOwnWeigh")
        }
    }
}
