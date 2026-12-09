import SwiftUI

struct PasswordRecoveryView: View {
    @EnvironmentObject private var social: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State var email: String
    @State private var code = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var step = 0
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(step == 3 ? "Password updated" : "Reset your password").font(BiteStyle.heading)
                    if step == 0 {
                        Text("Enter your account email. If an account exists, we’ll send a recovery code.").foregroundStyle(.secondary)
                        TextField("Email", text: $email).textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().biteField()
                    } else if step == 1 {
                        Text("If an account exists for \(email), a code is on its way. Check your inbox and spam folder, then enter the code here.").foregroundStyle(.secondary)
                        TextField("Recovery code", text: $code).textContentType(.oneTimeCode).keyboardType(.numberPad).biteField()
                        Button("Use another email or request a new code") { code = ""; step = 0; error = nil }.disabled(working)
                    } else if step == 2 {
                        Text("Choose a new password with at least 8 characters.").foregroundStyle(.secondary)
                        SecureField("New password", text: $password).textContentType(.newPassword).biteField()
                        SecureField("Confirm password", text: $confirmation).textContentType(.newPassword).biteField()
                        if !confirmation.isEmpty && password != confirmation { Text("Passwords must match.").font(.footnote).foregroundStyle(.secondary) }
                    } else {
                        Text("Return to sign in using your email and new password.").foregroundStyle(.secondary)
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(.red).accessibilityLabel("Error: \(error)") }
                    Button {
                        if step == 3 { dismiss(); return }
                        working = true
                        error = nil
                        Task { @MainActor in
                            defer { working = false }
                            do {
                                switch step {
                                case 0:
                                    email = email.trimmingCharacters(in: .whitespacesAndNewlines)
                                    try await social.sendRecoveryCode(email: email)
                                case 1: try await social.verifyRecoveryCode(email: email, code: code); code = ""
                                default: try await social.resetPassword(password); password = ""; confirmation = ""
                                }
                                step += 1
                            } catch { self.error = error.localizedDescription }
                        }
                    } label: {
                        HStack { Spacer(); if working { ProgressView().tint(.white) }; Text(["Send recovery code", "Verify code", "Update password", "Back to sign in"][step]); Spacer() }
                    }.buttonStyle(BitePill()).disabled(working || invalid)
                }.padding(24).disabled(working)
            }.background(BiteStyle.cream.ignoresSafeArea())
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.disabled(working) } }
        }
        .interactiveDismissDisabled(working)
        .onDisappear { social.cancelRecovery(); code = ""; password = ""; confirmation = "" }
    }
    private var invalid: Bool {
        switch step {
        case 0: return !email.contains("@") || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case 1: return code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case 2: return password.count < 8 || password != confirmation
        default: return false
        }
    }
}
