import CryptoKit
import Foundation
import LocalAuthentication
import SwiftUI

final class AppLockManager: ObservableObject {
    @Published var enabled: Bool = SharedStore.appLockEnabled
    @Published var biometricEnabled: Bool = SharedStore.appLockBiometricEnabled
    @Published var isLocked: Bool = SharedStore.appLockEnabled
    @Published var errorText: String = ""
    @Published var biometricAvailable: Bool = false
    @Published var biometricTypeName: String = "Face ID / Touch ID"

    init() {
        refreshBiometricAvailability()
    }

    private static func hashPin(_ pin: String) -> String {
        let salted = "proxyan_v56_app_lock|\(pin)"
        let digest = SHA256.hash(data: Data(salted.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func refreshBiometricAvailability() {
        let ctx = LAContext()
        var err: NSError?
        let ok = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
        biometricAvailable = ok
        switch ctx.biometryType {
        case .faceID: biometricTypeName = "Face ID"
        case .touchID: biometricTypeName = "Touch ID"
        default: biometricTypeName = "Sinh trắc học"
        }
    }

    func setPin(_ pin: String, enableBiometric: Bool = false) -> Bool {
        let trimmed = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 4,
              trimmed.allSatisfy({ $0.isNumber }) else {
            errorText = "Mã PIN phải gồm đúng 4 chữ số."
            return false
        }
        SharedStore.appLockPinHash = Self.hashPin(trimmed)
        SharedStore.appLockEnabled = true
        SharedStore.appLockBiometricEnabled = enableBiometric
        enabled = true
        biometricEnabled = enableBiometric
        isLocked = false
        errorText = ""
        refreshBiometricAvailability()
        return true
    }

    func disableLock() {
        SharedStore.appLockEnabled = false
        SharedStore.appLockBiometricEnabled = false
        SharedStore.appLockPinHash = ""
        enabled = false
        biometricEnabled = false
        isLocked = false
        errorText = ""
    }

    func setBiometricEnabled(_ on: Bool) {
        guard enabled, !SharedStore.appLockPinHash.isEmpty else { return }
        biometricEnabled = on
        SharedStore.appLockBiometricEnabled = on
    }

    @discardableResult
    func verifyPin(_ pin: String) -> Bool {
        let stored = SharedStore.appLockPinHash
        guard !stored.isEmpty else {
            isLocked = false
            return true
        }
        if Self.hashPin(pin) == stored {
            isLocked = false
            errorText = ""
            return true
        }
        errorText = "Mã PIN không đúng. Vui lòng thử lại."
        return false
    }

    func unlockWithBiometrics() {
        guard enabled && biometricEnabled && biometricAvailable else { return }
        let ctx = LAContext()
        ctx.localizedFallbackTitle = "Nhập mã PIN"
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err) else {
            errorText = "Thiết bị chưa cấu hình \(biometricTypeName)."
            return
        }
        ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Mở khóa Proxyan để bảo vệ cấu hình VPN") { [weak self] success, evalErr in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if success {
                    self.isLocked = false
                    self.errorText = ""
                } else {
                    self.errorText = evalErr?.localizedDescription ?? "Xác thực sinh trắc học thất bại"
                }
            }
        }
    }

    func lockIfNeeded() {
        if enabled && !SharedStore.appLockPinHash.isEmpty {
            isLocked = true
            errorText = ""
        }
    }
}

struct AppLockOverlayView: View {
    @ObservedObject var lock: AppLockManager
    @State private var inputPin: String = ""

    private let keys: [[String]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"],
        ["Bio", "0", "⌫"]
    ]

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 46))
                    .foregroundColor(AppTheme.cyanAccent)

                Text("Proxyan đã khóa")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)

                Text("Nhập mã PIN 4 số để mở khóa")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.textSub)

                HStack(spacing: 12) {
                    ForEach(0..<4, id: \.self) { idx in
                        Circle()
                            .stroke(AppTheme.borderDark, lineWidth: 2)
                            .background(
                                Circle().fill(idx < inputPin.count ? AppTheme.emerald : Color.clear)
                            )
                            .frame(width: 14, height: 14)
                    }
                }
                .padding(.top, 4)

                if !lock.errorText.isEmpty {
                    Text(lock.errorText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                VStack(spacing: 12) {
                    ForEach(keys, id: \.self) { row in
                        HStack(spacing: 16) {
                            ForEach(row, id: \.self) { key in
                                keypadButton(key)
                            }
                        }
                    }
                }
                .padding(.top, 6)

                if lock.biometricEnabled && lock.biometricAvailable {
                    Button(action: { lock.unlockWithBiometrics() }) {
                        HStack(spacing: 6) {
                            Image(systemName: "faceid")
                            Text("Mở khóa bằng \(lock.biometricTypeName)")
                        }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(AppTheme.cyanAccent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(AppTheme.pillDark)
                        .cornerRadius(10)
                    }
                }
                Spacer()
            }
            .padding(24)
        }
        .onAppear {
            lock.refreshBiometricAvailability()
            if lock.biometricEnabled && lock.biometricAvailable {
                lock.unlockWithBiometrics()
            }
        }
    }

    @ViewBuilder
    private func keypadButton(_ key: String) -> some View {
        Button(action: { tapped(key) }) {
            if key == "Bio" {
                Image(systemName: "faceid")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(lock.biometricEnabled && lock.biometricAvailable ? AppTheme.cyanAccent : AppTheme.borderDark)
                    .frame(width: 72, height: 56)
                    .background(AppTheme.cardDark)
                    .cornerRadius(14)
            } else {
                Text(key)
                    .font(.system(size: key == "⌫" ? 20 : 22, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .frame(width: 72, height: 56)
                    .background(AppTheme.cardDark)
                    .cornerRadius(14)
            }
        }
        .disabled(key == "Bio" && !(lock.biometricEnabled && lock.biometricAvailable))
    }

    private func tapped(_ key: String) {
        lock.errorText = ""
        if key == "Bio" {
            lock.unlockWithBiometrics()
        } else if key == "⌫" {
            if !inputPin.isEmpty { inputPin.removeLast() }
        } else if key.count == 1, key.first?.isNumber == true {
            if inputPin.count < 4 {
                inputPin.append(key)
                if inputPin.count == 4 {
                    if lock.verifyPin(inputPin) {
                        inputPin = ""
                    } else {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            if lock.isLocked { inputPin = "" }
                        }
                    }
                }
            }
        }
    }
}
