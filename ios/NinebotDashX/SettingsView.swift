import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var controller: DashboardController
    @Environment(\.dismiss) private var dismiss
    @ViewState private var exportFile: ExportFile?

    var body: some View {
        NavigationStack {
            Form {
                Section("仪表盘") {
                    SpeedScaleControl(maximum: $controller.dialLimit)
                    Toggle("实时功率显示为 W%", isOn: $controller.powerPercentEnabled)
                    if controller.powerPercentEnabled {
                        NavigationLink {
                            PowerPercentReferenceEditor(reference: $controller.powerPercentReference)
                        } label: {
                            LabeledContent("W% 换算基准",
                                           value: "\(controller.powerPercentReference.driveWatts) / \(controller.powerPercentReference.regenWatts) W")
                        }
                    }
                    NavigationLink {
                        PowerReferenceEditor(reference: $controller.cockpitReferenceWatts)
                    } label: {
                        HStack {
                            Text("超跑座舱功率量程")
                            Spacer()
                            Text(controller.cockpitReferenceWatts.map { "\($0) W" } ?? "自动量程")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section("推流") {
                    HStack {
                        Text("仪表 IP")
                        TextField("192.168.1.1",text:$controller.dashboardIP).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing).disabled(controller.streaming)
                    }
                    Toggle("模拟骑行",isOn:Binding(get:{ controller.demoMode },set:{ _ in controller.toggleDemo() }))
                    Toggle("重新上电后自动重投", isOn: $controller.autoResumeAfterPower)
                    Text("首次投屏后，仪表重新上线时恢复当前主题。手动停止可取消本次自动重投。").font(.footnote).foregroundStyle(.secondary)
                    Picker("帧率", selection: $controller.fpsSelection) {
                        Text("12 FPS（极速省流）").tag(12)
                        Text("15 FPS（超低延迟推荐）").tag(15)
                        Text("20 FPS（流畅均衡）").tag(20)
                        Text("25 FPS（高帧率）").tag(25)
                        Text("30 FPS（极限）").tag(30)
                    }
                    .disabled(controller.streaming)
                    Text("帧率是投屏目标值，实际帧率取决于编码和 Wi-Fi 状态。")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("测速") {
                    Picker("测速模式", selection: $controller.hybridSpeedEnabled) {
                        Text("仅 GPS").tag(false)
                        Text("蓝牙＋GPS").tag(true)
                    }.pickerStyle(.segmented)
                    Toggle(isOn: $controller.speedSensitivityEnabled) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("车速灵敏度优化")
                            Text("融合手机惯导，让起步、刹车时车速更跟手")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if controller.speedSensitivityEnabled {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("加速跟手度")
                            Picker("加速跟手度", selection: $controller.speedSensitivityLevel) {
                                ForEach(SpeedSensitivityLevel.allCases, id: \.self) { level in
                                    Text(level.title).tag(level)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                        .padding(.vertical, 4)
                    }
                    LabeledContent("当前来源", value: controller.demoMode ? "模拟骑行" : controller.uiSpeedSource.rawValue)
                }

                AppUpdateSection()

                Section("操作") {
                    Button("清零 App 行程统计") { controller.resetTrip() }
                    Button("导出日志 (.txt)") { exportLogs() }
                }

                Section("诊断日志") {
                    DiagnosticLines(store: controller.logStore)
                }

                Section("安全提示") {
                    Text("车辆蓝牙用于读取遥测和切换仪表投屏显示。车辆配对密钥加密保存在本机钥匙串。")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("避免与官方「九号出行」App 后台并发连接车辆，以免触发断线或投屏延迟。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $exportFile) { file in
                ActivityShareSheet(items: [file.url])
            }
        }
    }

    private func exportLogs() {
        let text = controller.logStore.exportText()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("NinebotDash-logs.txt")
        try? text.write(to: url, atomically: true, encoding: .utf8)
        exportFile = ExportFile(url: url)
    }
}

struct ExportFile: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct PowerPercentReferenceEditor: View {
    @Binding var reference: PowerPercentDisplay
    @Environment(\.dismiss) private var dismiss
    @State private var driveDraft = ""
    @State private var regenDraft = ""

    var body: some View {
        Form {
            Section {
                wattsField("输出达到 100%", draft: $driveDraft)
                wattsField("回收达到 100%", draft: $regenDraft)
            } footer: {
                Text("默认以 4,200 W 输出和 1,000 W 回收为基准。回收读数使用负号。")
            }
            Button("应用") {
                guard let driveWatts = parse(driveDraft), let regenWatts = parse(regenDraft) else { return }
                reference = PowerPercentDisplay(driveWatts: driveWatts, regenWatts: regenWatts)
                dismiss()
            }.disabled(parse(driveDraft) == nil || parse(regenDraft) == nil)
            Button("恢复默认值") {
                reference = PowerPercentDisplay()
                dismiss()
            }
        }
        .navigationTitle("W% 换算基准")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            driveDraft = String(reference.driveWatts)
            regenDraft = String(reference.regenWatts)
        }
    }

    private func wattsField(_ title: String, draft: Binding<String>) -> some View {
        HStack {
            Text(title)
            TextField(title, text: draft)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numberPad)
            Text("W").foregroundStyle(.secondary)
        }
    }

    private func parse(_ draft: String) -> Int? {
        guard let watts = Int(draft.trimmingCharacters(in: .whitespacesAndNewlines)),
              TelemetrySnapshot.validPowerReference.contains(watts) else { return nil }
        return watts
    }
}

private struct PowerReferenceEditor: View {
    @Binding var reference: Int?
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft = ""

    private var input: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var watts: Int? {
        guard let value = Int(input), TelemetrySnapshot.validPowerReference.contains(value) else { return nil }
        return value
    }
    var body: some View {
        Form {
            Section {
                HStack {
                    Text("满刻度功率")
                    TextField("选填", text: $draft).multilineTextAlignment(.trailing).keyboardType(.numberPad)
                    Text("W").foregroundStyle(.secondary)
                }
            } footer: {
                Text("默认根据本次输出和回收峰值分别调整满刻度。也可以设置固定量程。")
            }
            Button("应用") {
                reference = watts
                dismiss()
            }.disabled(!input.isEmpty && watts == nil)
            if reference != nil {
                Button("恢复默认量程") { reference = nil; dismiss() }
            }
        }
        .navigationTitle("超跑座舱功率量程")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { draft = reference.map { String($0) } ?? "" }
    }
}

private struct AppUpdateSection: View {
    @EnvironmentObject private var homeNotice: HomeUpdateNotice
    @EnvironmentObject private var controller: DashboardController
    @ViewState private var checking = false
    @ViewState private var feedback = ""
    @ViewState private var available: ReleaseUpdates?
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""

    var body: some View {
        Section("应用更新") {
            LabeledContent("当前版本", value: "\(version) (\(build))")
            Button(checking ? "正在检查…" : "检查更新") {
                Task { await check() }
            }.disabled(checking)
            if !feedback.isEmpty { Text(feedback).font(.footnote) }
            if let available {
                Link("前往最新发布 · \(available.iosVersion) (\(available.iosBuild))", destination: available.releasePage)
            }
        }
    }
    @MainActor private func check() async {
        guard !checking else { return }
        checking = true
        feedback = ""
        available = nil
        defer { checking = false }
        async let release = ReleaseUpdates.check()
        async let resources = controller.refreshResources()
        var result: [String] = []
        do {
            let latest = try await release
            homeNotice.accept(latest)
            if latest.newer(than: version, build: Int(build) ?? 0) {
                available = latest
            } else {
                result.append("App 已是最新版本")
            }
        } catch {
            result.append("应用版本检查失败，请确认手机能访问 GitHub。")
        }
        do {
            result.append(try await resources ? "已应用新版表盘资源" : "表盘资源已是最新")
        } catch {
            result.append("表盘资源检查失败，继续使用当前表盘。")
        }
        feedback = result.joined(separator: " · ")
    }
}

private struct DiagnosticLines: View {
    @ObservedObject var store: DiagnosticLogStore
    var body: some View {
                    ScrollView {
                        Text(store.lines.joined(separator: "\n"))
                            .font(.system(.caption2, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(height: 240)
    }
}
