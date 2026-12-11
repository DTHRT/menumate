import SwiftUI

struct AuthSheet: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable {
        case signup = "Create account"
        case signin = "Log in"
    }

    @State private var mode: Mode = .signup
    @State private var email = ""
    @State private var password = ""
    @State private var isBusy = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 8) {
                        ManduView(mood: .happy, size: 80)
                        Text("MenuMate")
                            .font(.title.weight(.heavy))
                            .foregroundStyle(Theme.orange)
                        Text("Keep your taste profile & food diary synced.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 12)

                    Picker("Mode", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(spacing: 12) {
                        TextField("Email", text: $email)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(14)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                        SecureField("Password (6+ characters)", text: $password)
                            .textContentType(mode == .signup ? .newPassword : .password)
                            .padding(14)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            Spacer()
                            if isBusy {
                                ProgressView().tint(.white)
                            } else {
                                Text(mode.rawValue)
                                    .font(.headline)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 14)
                        .background(Theme.orange, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(.white)
                    }
                    .disabled(isBusy || email.isEmpty || password.count < 6)

                    Text("Secured by Supabase Auth · your taste profile is private (RLS)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func submit() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            switch mode {
            case .signup:
                try await appState.signUpOrUpgrade(email: email.trimmingCharacters(in: .whitespaces), password: password)
            case .signin:
                try await appState.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
