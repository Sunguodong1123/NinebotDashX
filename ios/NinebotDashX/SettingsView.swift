import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var controller: DashboardController
    @Environment(\.dismiss) private var dismiss
    @ViewState private var exportFile: ExportFile?

    var body: some View {
        NavigationStack {
            Form {
                Section("仪表盘") {
                    Toggle("显示当前时间", isOn: $controller.showClock)
                    SpeedScaleControl(maximum: $controller.dialLimit)
                    Toggle("极速动态", isOn: $controller.speedEffectsEnabled)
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
                    LabeledContent("车速来源", value: "手机 GPS＋惯导")
                }

                Section("操作") {
                    Button("里程清零") { controller.resetTrip() }
                    Button("导出日志 (.txt)") { exportLogs() }
                }

                Section("诊断日志") {
                    ScrollView {
                        Text(controller.logStore.lines.joined(separator: "\n"))
                            .font(.system(.caption2, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(height: 240)
                }

                Section("安全提示") {
                    Text("蓝牙连接严格只读，绝不发送任何修改车辆设置或控车指令；车辆配对密钥仅加密保存在本机钥匙串。")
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
                Text("默认根据本次输出和回收峰值分别调整满刻度。也可以设置固定量程。表内数字显示实时瓦数。")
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
