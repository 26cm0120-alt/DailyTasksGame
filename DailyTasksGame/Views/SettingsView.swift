import SwiftData
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage(NotificationSettingsStore.enabledKey)
    private var notificationsEnabled = NotificationSettingsStore.defaultEnabled
    @AppStorage(NotificationSettingsStore.leadTimeKey)
    private var leadTimeMinutes = NotificationSettingsStore.defaultLeadTimeMinutes
    @AppStorage(AppearanceSettingsStore.modeKey)
    private var appearanceMode = AppearanceSettingsStore.defaultMode
    @State private var authorization: NotificationAuthorization.State?
    @State private var isRequestingAuthorization = false

    private let leadTimeOptions = [0, 15, 30, 60, 120, 180]
    private let rowBackground = Color(uiColor: .secondarySystemGroupedBackground).opacity(0.78)

    var body: some View {
        NavigationStack {
            Form {
                Section("外観") {
                    Picker("外観モード", selection: $appearanceMode) {
                        ForEach(AppearanceMode.allCases, id: \.self) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(rowBackground)
                }

                Section {
                    Toggle("リセット前の通知", isOn: Binding(
                        get: { notificationsEnabled },
                        set: { setNotificationsEnabled($0) }
                    ))
                    .accessibilityIdentifier("notificationsEnabled")
                    .listRowBackground(rowBackground)

                    Picker("通知タイミング", selection: $leadTimeMinutes) {
                        ForEach(leadTimeOptions, id: \.self) { minutes in
                            Text("リセットの\(minutes)分前").tag(minutes)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("notificationLeadTime")
                    .listRowBackground(rowBackground)

                    if authorization == .denied {
                        Text("通知の許可が拒否されています。通知をオンにしても届きません。設定アプリで通知を許可できます。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .listRowBackground(rowBackground)
                        Button("設定アプリを開く", action: openSystemSettings)
                            .listRowBackground(rowBackground)
                    } else if authorization == .notDetermined {
                        Text("通知は未許可です。リセット前の通知をオンにすると許可をリクエストします。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .listRowBackground(rowBackground)
                    } else if authorization == .unavailable {
                        Text("現在の権限では通知が届きません。設定アプリで通知の許可状態を確認してください。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .listRowBackground(rowBackground)
                    }
                } header: {
                    Text("通知")
                }

                Section("アプリ情報") {
                    LabeledContent("バージョン", value: appVersion)
                        .accessibilityIdentifier("appVersion")
                        .listRowBackground(rowBackground)
                    Text("データはこの端末内にのみ保存されます。外部のサーバーへ送信されることはありません。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(rowBackground)
                }
            }
            .scrollContentBackground(.hidden)
            .background {
                TodayAurora()
                    .opacity(0.65)
                    .background(Color(uiColor: .systemGroupedBackground))
                    .ignoresSafeArea()
            }
            .navigationTitle("設定")
        }
        .task(id: scenePhase == .active && !isRequestingAuthorization) {
            guard scenePhase == .active, !isRequestingAuthorization else { return }
            let state = await NotificationAuthorization.status()
            guard !Task.isCancelled else { return }
            authorization = state
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    private func setNotificationsEnabled(_ isEnabled: Bool) {
        guard isEnabled != notificationsEnabled else { return }
        notificationsEnabled = isEnabled
        guard isEnabled, !isRequestingAuthorization else { return }

        isRequestingAuthorization = true
        Task {
            authorization = await NotificationAuthorization.request()
            isRequestingAuthorization = false
            // 設定変更時の再登録に加え、許可ダイアログの回答が反映された状態でもう一度登録する。
            NotificationRefreshCoordinator.shared.requestRefresh(context: modelContext)
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}
