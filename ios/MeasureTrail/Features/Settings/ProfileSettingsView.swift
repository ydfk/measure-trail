import SwiftUI

struct ProfileSettingsView: View {
    @Environment(AppModel.self) private var appModel
    @FocusState private var focusedField: Field?
    private enum Field { case height, targetWeight, timezone }
    @State private var height = ""
    @State private var targetWeight = ""
    @State private var preferredUnit = "kg"
    @State private var timezone = TimeZone.current.identifier
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var hasLoaded = false
    @State private var message: String?

    var body: some View {
        Form {
            Section("显示单位") {
                Picker("体重单位", selection: Binding(get: { preferredUnit }, set: changeUnit)) {
                    Text("公斤（kg）").tag("kg")
                    Text("斤").tag("jin")
                }
                .pickerStyle(.segmented)
            }
            Section("个人目标") {
                LabeledContent("身高（cm）") {
                    TextField("身高（cm，可选）", text: $height).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($focusedField, equals: .height).accessibilityIdentifier("profile-height")
                }
                LabeledContent("目标体重（\(preferredUnit == "jin" ? "斤" : "kg")）") {
                    TextField("目标体重（\(preferredUnit == "jin" ? "斤" : "kg")，可选）", text: $targetWeight).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($focusedField, equals: .targetWeight).accessibilityIdentifier("profile-target-weight")
                }
                LabeledContent("时区") {
                    TextField("时区", text: $timezone).textInputAutocapitalization(.never).autocorrectionDisabled().multilineTextAlignment(.trailing).focused($focusedField, equals: .timezone)
                }
            }
            Section {
                Text("身高用于计算 BMI 和腰高比；目标体重用于展示目标差值。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let message {
                Section { Label(message, systemImage: "exclamationmark.circle").foregroundStyle(.secondary) }
            }
            if !hasLoaded && !isLoading {
                Section { Button("重新读取资料") { Task { await load() } } }
            }
        }
        .disabled(isLoading || isSaving)
        .measureTrailNavigationTitle("资料与目标")
        .overlay { if isLoading { ProgressView("正在读取资料") } }
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(isSaving ? "保存中" : "保存") { Task { await save() } }.disabled(isLoading || isSaving || !hasLoaded) } }
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        message = nil
        guard let session = TokenStore().session() else { appModel.expireSession(); isLoading = false; return }
        do {
            apply(try await APIClient().profile(accessToken: session.accessToken))
            hasLoaded = true
        } catch {
            message = error.localizedDescription
        }
        isLoading = false
    }

    private func save() async {
        guard !isSaving, hasLoaded else { return }
        focusedField = nil
        guard let session = TokenStore().session() else { appModel.expireSession(); return }
        guard let heightMM = ProfileInput.heightInMillimeters(height), let targetWeightG = ProfileInput.weightInGrams(targetWeight, unit: preferredUnit), TimeZone(identifier: timezone.trimmingCharacters(in: .whitespacesAndNewlines)) != nil else {
            message = "请检查身高、目标体重和时区。"
            return
        }
        isSaving = true
        do {
            apply(try await APIClient().updateProfile(heightMM: heightMM, targetWeightG: targetWeightG, preferredUnit: preferredUnit, timezone: timezone.trimmingCharacters(in: .whitespacesAndNewlines), accessToken: session.accessToken))
            message = "资料已保存。"
        } catch {
            message = error.localizedDescription
        }
        isSaving = false
    }

    private func apply(_ profile: APIClient.ProfileResponse) {
        ProfileStore.shared.apply(profile)
        preferredUnit = profile.preferredUnit
        height = profile.heightMM.map { ProfileInput.displayHeight($0) } ?? ""
        targetWeight = profile.targetWeightG.map { ProfileInput.displayWeight($0, unit: profile.preferredUnit) } ?? ""
        timezone = profile.timezone
    }

    private func changeUnit(_ unit: String) {
        if let optionalGrams = ProfileInput.weightInGrams(targetWeight, unit: preferredUnit), let grams = optionalGrams {
            targetWeight = ProfileInput.displayWeight(grams, unit: unit)
        }
        preferredUnit = unit
    }

}
