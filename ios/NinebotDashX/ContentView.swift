import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scene
    @StateObject private var updateNotice = HomeUpdateNotice()
    @EnvironmentObject var controller: DashboardController
    @ViewState private var showSettings = false
    @ViewState private var showPairing = false
    @ViewState private var showBMS = false
    @ViewState private var showNavigation = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    if let release = updateNotice.available {
                        HomeUpdateBanner(release:release,current:updateNotice.version,build:updateNotice.build,dismiss:updateNotice.dismiss)
                    }
                    DashboardPreviewCard(preview: controller.preview)
                        .onAppear { controller.previewOnScreen = true; controller.renderPreviewNow() }
                        .onDisappear { controller.previewOnScreen = false }
                    streamControlCard
                    Button { showNavigation = true } label: {
                        Label("高德骑行导航", systemImage: "arrow.triangle.turn.up.right.diamond")
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    }.buttonStyle(.bordered)
                    vehicleCard
                    themeCard
                    StockReadout(state: controller.stockUI) { batteryCard(stock: $0) }
                }
                .padding()
            }
            .onChange(of: showSettings || showPairing || showBMS || showNavigation) { covered in
                controller.previewCovered = covered
                if !covered { controller.renderPreviewNow() }
            }
            .task(id: scene) { if scene == .active { await updateNotice.check() } }
            .navigationTitle("NinebotDashX")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showNavigation) { RideNavigationView(nav: controller.rideNavigation) }
            .sheet(isPresented: $showSettings) { SettingsView().environmentObject(controller).environmentObject(updateNotice) }
            .sheet(isPresented: $showPairing) {
                NavigationStack {
                    NinebotVehiclePairingView(connection: controller.vehicle, locked: controller.streaming)
                        .navigationTitle("车辆配对")
                        .toolbar { ToolbarItem(placement: .navigationBarTrailing) {
                            Button("完成") { showPairing = false }
                        } }
                }
            }
            .sheet(isPresented: $showBMS) { BMSSettingsView().environmentObject(controller).environmentObject(updateNotice) }
        }
    }

    private var themeCard: some View {
        GroupBox {
            VStack(spacing: 14) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(DashboardTheme.allCases) { theme in
                        let selected = controller.theme == theme
                        Button {
                            controller.theme = theme
                        } label: {
                            VStack(spacing: 4) {
                                Text(theme.title).font(.headline)
                                Text(theme.subtitle).font(.caption)
                            }
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .foregroundStyle(selected ? Color.cyan : Color.primary)
                            .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Color.cyan.opacity(0.16) : Color.secondary.opacity(0.09)))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Color.cyan : Color.secondary.opacity(0.25)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                WallpaperControl()
                SpeedScaleControl(maximum: $controller.dialLimit)
            }.padding(.top, 6)
        } label: {
            Text("仪表 UI 主题")
        }
    }

    private var streamControlCard: some View {
        GroupBox {
            VStack(spacing: 10) {
                HStack {
                    Circle()
                        .fill(controller.streaming ? (controller.uiConnected && !controller.waitingForPower ? Color.green : Color.orange) : Color.gray)
                        .frame(width: 10, height: 10)
                    Text(controller.streamStatus).font(.subheadline)
                    Spacer()
                }
                Button(action: {
                    if controller.waitingForPower { controller.retryWaitingProjection() }
                    else if controller.streaming {
                        controller.logStore.log("用户点按停止仪表投屏")
                        controller.stopStreaming()
                    } else { controller.startStreaming() }
                }) {
                    Text(controller.waitingForPower ? "立即重试投屏" : (controller.streaming ? "停止仪表投屏" : "启动仪表投屏"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(controller.streaming && !controller.waitingForPower ? .red : .blue)
                if controller.waitingForPower {
                    Button("取消自动重投", role: .destructive) {
                        controller.logStore.log("用户点按取消自动重投")
                        controller.stopStreaming()
                    }
                }

                HStack {
                    Text("仪表 IP").font(.footnote).foregroundStyle(.secondary)
                    TextField("192.168.1.1", text: $controller.dashboardIP)
                        .keyboardType(.decimalPad)
                        .font(.footnote.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .disabled(controller.streaming)
                }
                Toggle("模拟骑行模式（调试演示用）", isOn: Binding(
                    get: { controller.demoMode },
                    set: { _ in controller.toggleDemo() }
                )).font(.footnote)
            }
        } label: {
            Label("九号 5 寸仪表投屏", systemImage: "display")
        }
    }

    private var vehicleCard: some View {
        GroupBox {
            VStack(spacing: 8) {
                HStack {
                    Text(controller.vehicle.status).font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                }
                HStack {
                    if let selected = controller.vehicle.garage.selected {
                        Label(selected.name, systemImage: "checkmark.circle.fill")
                            .font(.subheadline).foregroundStyle(.green)
                    } else {
                        Text("未选择车辆（需先在九号出行开投屏）")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(controller.vehicle.garage.selected == nil ? "配对车辆" : "管理") { showPairing = true }
                        .buttonStyle(.bordered)
                }
                if controller.vehicle.garage.selected != nil {
                    Text("配对后启动投屏将自动通过蓝牙唤醒仪表导航，无需打开九号出行。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        } label: {
            Label("车辆蓝牙连接（免九号出行）", systemImage: "antenna.radiowaves.left.and.right")
        }
    }

    private func batteryCard(stock: StockVehicleReadings) -> some View {
        return GroupBox {
            VStack(spacing: 8) {
                HStack {
                    Label("原厂电池 · V2", systemImage: "battery.100")
                    Spacer()
                    Text(controller.vehicle.phase == .active ? "已连接" : "投屏连接后读取")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if controller.vehicle.phase == .active {
                    HStack(spacing: 24) {
                        bmsStat("原厂电量", stock.batteryPercent.map { "\($0)%" } ?? "—")
                        bmsStat(controller.vehicle.rangeMode.rawValue + "续航", StockVehicleReadings.rangeText(stock.rangeMode == controller.vehicle.rangeMode ? stock.rangeKm : nil))
                        bmsStat("车辆功率", stock.watts.map { String(format: "%.0f W", $0) } ?? "—")
                    }
                }
                if controller.vehicle.garage.selected?.protocolVersion == 2 {
                    VehicleRangePicker(connection: controller.vehicle)
                }
                Divider()
                HStack {
                    Text(controller.bmsClient.status).font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                }
                HStack {
                    Label("蚂蚁 ANT BMS", systemImage: "bolt.batteryblock")
                        .font(.subheadline)
                    Spacer()
                    Toggle("", isOn: $controller.antBMSEnabled).labelsHidden()
                }
                if let reading = controller.bmsClient.freshReading {
                    HStack(spacing: 14) {
                        bmsStat("电量", "\(reading.stateOfCharge)%")
                        bmsStat("总压", String(format: "%.1fV", reading.voltage))
                        bmsStat("电流", String(format: "%+.1fA", reading.current))
                        bmsStat("功率", "\(reading.power)W")
                        if let t = reading.maximumTemperature { bmsStat("温度", String(format: "%.0f°C", t)) }
                    }
                }
                HStack {
                    Label("小哈锂电广播", systemImage: "dot.radiowaves.left.and.right")
                        .font(.subheadline)
                    Spacer()
                    Toggle("", isOn: $controller.xiaohaEnabled).labelsHidden()
                }
                Button("BMS 卡片与设备设置") { showBMS = true }.font(.footnote)
            }
        } label: {
            Label("电池遥测", systemImage: "battery.100.bolt")
        }
    }

    private func bmsStat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.footnote.monospacedDigit().bold())
        }
    }
}

/// The home screen and settings both edit the same persisted dashboard scale.
struct SpeedScaleControl: View {
    @Binding var maximum: Int
    @ViewState private var editing = false
    @ViewState private var draft = ""

    var body: some View {
        HStack {
            Text("速度表最高刻度").font(.subheadline.weight(.semibold))
            Spacer()
            Menu {
                Picker("最高刻度", selection: $maximum) {
                    ForEach(SpeedometerScale.presets, id: \.self) { preset in
                        Text("\(preset) km/h").tag(preset)
                    }
                    if !SpeedometerScale.presets.contains(maximum) {
                        Text("自定义 · \(maximum) km/h").tag(maximum)
                    }
                }
                Divider()
                Button("自定义…") {
                    draft = String(maximum)
                    editing = true
                }
            } label: {
                HStack(spacing: 5) {
                    Text("\(maximum) km/h").monospacedDigit()
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
                .frame(minHeight: 44)
            }
            .accessibilityLabel("速度表最高刻度")
            .accessibilityValue("\(maximum) 公里每小时")
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                Form {
                    Section {
                        HStack {
                            Text("最高刻度")
                            TextField("1–300", text: $draft)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel("自定义最高刻度")
                            Text("km/h").foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text("可输入 1 至 300 的整数。所有表盘共用这个刻度，本次极速按实际骑行数据记录。")
                    }
                }
                .navigationTitle("自定义最高刻度")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { editing = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("应用") {
                            guard let value = SpeedometerScale.parse(draft) else { return }
                            maximum = value
                            editing = false
                        }
                        .disabled(SpeedometerScale.parse(draft) == nil)
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

private struct VehicleRangePicker: View {
    @ObservedObject var connection: NinebotVehicleConnection

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("蓝牙续航来源").font(.subheadline)
            Picker("蓝牙续航来源", selection: $connection.rangeMode) {
                ForEach(VehicleRangeMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue + "续航").tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
    }
}

private struct DashboardPreviewCard: View {
    @ObservedObject var preview: DashboardPreviewState
    var body: some View {
        VStack(spacing: 8) {
            if let image = preview.image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(848.0 / 480.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.black)
                    .aspectRatio(848.0 / 480.0, contentMode: .fit)
                    .overlay(Text("正在渲染仪表画面…").foregroundStyle(.white).font(.footnote))
            }

        }
    }

}

private struct StockReadout<Content: View>: View {
    @ObservedObject var state: DashboardStockState
    let content: (StockVehicleReadings) -> Content
    var body: some View { content(state.reading) }
}
