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
            ZStack {
                AmbientGreenBackdrop()

                ScrollView {
                    VStack(spacing: 24) {
                        VStack(spacing: 10) {
                            MascotView(
                                character: appState.selectedMascot,
                                mood: .celebrate,
                                size: 112,
                                animated: true,
                                shape: .plain
                            )
                            Text("MenuMate")
                                .font(.title.weight(.heavy))
                                .foregroundStyle(Theme.greenDark)
                            Text(L10n.t(
                                "Keep your taste profile & food diary synced with \(appState.selectedMascot.displayName).",
                                ru: "Синхронизируй профиль вкусов и дневник еды с \(appState.selectedMascot.displayName).",
                                ko: "\(appState.selectedMascot.displayName)와 함께 취향 프로필과 식단 기록을 동기화하세요."
                            ))
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 12)

                        Picker(L10n.t("Mode", ru: "Режим", ko: "모드"), selection: $mode) {
                            ForEach(Mode.allCases, id: \.self) { m in
                                Text(m == .signup
                                     ? L10n.t("Create account", ru: "Регистрация", ko: "회원가입")
                                     : L10n.t("Sign in", ru: "Вход", ko: "로그인"))
                                    .tag(m)
                            }
                        }
                        .pickerStyle(.segmented)

                        VStack(spacing: 12) {
                            TextField(L10n.t("Email", ru: "Почта", ko: "이메일"), text: $email)
                                .textContentType(.emailAddress)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(14)
                                .mmGlassCard(cornerRadius: 16)

                            SecureField(L10n.t("Password (6+ characters)", ru: "Пароль (от 6 символов)", ko: "비밀번호 (6자 이상)"), text: $password)
                                .textContentType(mode == .signup ? .newPassword : .password)
                                .padding(14)
                                .mmGlassCard(cornerRadius: 16)
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Button {
                            Haptics.medium()
                            Task { await submit() }
                        } label: {
                            HStack {
                                Spacer()
                                if isBusy {
                                    ProgressView().tint(.white)
                                } else {
                                    Text(mode == .signup
                                         ? L10n.t("Create account", ru: "Создать аккаунт", ko: "계정 만들기")
                                         : L10n.t("Sign in", ru: "Войти", ko: "로그인"))
                                        .font(.headline.weight(.bold))
                                }
                                Spacer()
                            }
                            .padding(.vertical, 8)
                        }
                        .mmProminentGlassButton()
                        .disabled(isBusy || email.isEmpty || password.count < 6)

                        Text(L10n.t(
                            "Secured by Supabase Auth · your taste profile is private (RLS)",
                            ru: "Защищено Supabase Auth · твой профиль вкусов приватен",
                            ko: "Supabase Auth 보호 · 취향 프로필은 안전하게 비공개 저장됩니다"
                        ))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(24)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Close", ru: "Закрыть", ko: "닫기")) { dismiss() }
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
            Haptics.success()
        } catch {
            Haptics.warning()
            errorMessage = error.localizedDescription
        }
    }
}
