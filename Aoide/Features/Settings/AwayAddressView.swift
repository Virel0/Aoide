import MeleteKit
import SwiftUI

/// Settings → Away Address: where Aoide reaches Melete when its usual address
/// doesn't answer, through the WireGuard app.
struct AwayAddressView: View {
    @State private var away = AwayAddress.shared
    @State private var draft = ""
    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                TextField("http://10.73.0.1", text: $draft)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(save)
                if let problem {
                    ErrorLabel(problem)
                        .font(.footnote)
                }
            } footer: {
                Text("""
                    When Melete's usual address doesn't answer, as away from home, Aoide tries this one. Import the \
                    config from Melete's Tunnel page into the WireGuard app and keep it connected while you're away. \
                    Aoide fills this in itself when Melete says it.
                    """)
            }

            Section {
                Button("Save", action: save)
                    .disabled(draft == shown)
                if away.address != nil {
                    LabeledContent("Reaching Melete", value: reaching)
                    Button("Clear Away Address", role: .destructive) {
                        draft = ""
                        save()
                    }
                }
            }
        }
        .navigationTitle("Away Address")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { draft = shown }
        .task {
            let before = shown
            await away.learn()
            if shown != before { draft = shown }
        }
    }

    private var shown: String { away.address?.absoluteString ?? "" }

    private var reaching: String {
        switch away.choice {
        case nil: "Checking…"
        case .usual: "At Its Usual Address"
        case .away: "At Its Away Address"
        }
    }

    private func save() {
        do {
            try away.set(draft)
            problem = nil
            draft = shown
        } catch {
            problem = "That isn't an address. Type it as Melete's Tunnel page shows it, such as http://10.73.0.1."
        }
    }
}
