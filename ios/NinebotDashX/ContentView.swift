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
                    DashboardPreviewCard(preview: controller.preview, demo:controller.demoMode, live:controller.uiSpeedSource.rawValue, toggle:controller.toggleDemo)
                        .onAppear { controller.previewOnScreen = true; controller.renderPreviewNow() }
                        .onDisappear { controller.previewOnScreen = false }
                    streamControlCard
                    NavigationHomeCard(nav: controller.rideNavigation,
                                       nativeCar: controller.rideNavigation.car && controller.localCarPlayActive,
                                       sharedStatus: controller.localCarPlayActive ? controller.localCarPlayStatus : nil,
                                       setEnabled: controller.setNavigationEnabled) { showNavigation = true }
                    vehicleCard
                    themeCard
                    StockReadout(state: controller.stockUI) { batteryCard(stock: $0) }
                }
                .padding()
            }
            .background(Color(red:0.038,green:0.059,blue:0.094))
            .onChange(of: showSettings || showPairing || showBMS || showNavigation) { covered in
                controller.previewCovered = covered
                if !covered { controller.renderPreviewNow() }
            }
            .onReceive(controller.rideNavigation.$enabled) { enabled in
                if !enabled { showNavigation = false }
            }
            .task(id: scene) { if scene == .active { await updateNotice.check() } }
            .toolbar(.hidden,for:.navigationBar)
            .safeAreaInset(edge:.top,spacing:0) {
                ZStack(alignment:.trailing) {
                    Text("NinebotDashX").font(.system(size:19,weight:.semibold)).frame(maxWidth:.infinity)
                    Button { showSettings = true } label: {
                        Image(systemName:"slider.horizontal.3").font(.system(size:22,weight:.medium))
                            .frame(width:44,height:44).background(Circle().fill(Color.white.opacity(0.11)))
                            .overlay(Circle().stroke(Color.white.opacity(0.16)))
                    }.buttonStyle(.plain).accessibilityLabel("设置")
                }.padding(.horizontal,16).padding(.vertical,6)
                    .background(Color(red:0.038,green:0.059,blue:0.094))
            }
            .sheet(isPresented: $showNavigation) { RideNavigationView(nav: controller.rideNavigation).environmentObject(controller) }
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
        }.preferredColorScheme(.dark)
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
        }.groupBoxStyle(HomeGroupBox())
    }

    private var streamControlCard: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:10) {
                Circle().fill(controller.streaming ? (controller.uiConnected ? Color.green : .orange) : .gray).frame(width:10,height:10)
                VStack(alignment:.leading,spacing:2) {
                    Text(controller.streaming ? controller.streamStatus : "未推流 · 目标 " + controller.dashboardIP).font(.headline)
                    Text(controller.streaming ? "九号 5 寸仪表" : controller.vehicle.garage.selected == nil ? "开完仪表投屏后请上划关闭「九号出行」，再点下方开始投屏" : "已配对车辆，开始投屏时会通过蓝牙唤醒仪表。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Button {
                if controller.waitingForPower { controller.retryWaitingProjection() }
                else if controller.streaming { controller.stopStreaming() }
                else { controller.startStreaming() }
            } label: {
                Label(controller.waitingForPower ? "立即重试投屏" : controller.streaming ? "停止仪表投屏":"开始投屏到九号 5 寸仪表",systemImage:controller.streaming && !controller.waitingForPower ? "stop.fill":"play.fill")
                    .font(.headline).frame(maxWidth:.infinity,minHeight:46).foregroundStyle(.black)
                    .background(RoundedRectangle(cornerRadius:13).fill(controller.streaming && !controller.waitingForPower ? Color.red : homeCyan))
            }.buttonStyle(.plain)
            if controller.waitingForPower { Button("取消自动重投",role:.destructive) { controller.stopStreaming() } }
        }.homeTile()
    }

    private var vehicleCard: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:8) {
                Circle().fill(controller.vehicle.phase == .active ? Color.green : .gray).frame(width:10,height:10)
                VStack(alignment:.leading,spacing:2) {
                    Text("九号蓝牙连接").font(.headline)
                    Text(controller.vehicle.garage.selected?.name ?? "未连接").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("连接") { showPairing = true }.buttonStyle(CyanPill())
                Button { showPairing = true } label: { Image(systemName:"gearshape").padding(9).background(Capsule().fill(.blue.opacity(0.18))) }
                    .buttonStyle(.plain).foregroundStyle(.cyan).accessibilityLabel("管理车辆配对")
            }
            Text(controller.vehicle.phase == .active ? controller.vehicle.status : "连接后可读取原厂电量，也可在电池设置中开启小哈锂电扫描。")
                .font(.subheadline).foregroundStyle(.secondary)
        }.homeTile()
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
    let demo: Bool, live: String, toggle: () -> Void
    var body: some View {
        VStack(spacing:10) {
            HStack {
                Label("仪表实时预览",systemImage:"display").font(.headline)
                Spacer()
                Text("5 寸").badgePill(.gray)
                Button(action:toggle) {
                    Text(demo ? "模拟骑行" : live.contains("蓝牙") ? "车辆测速" : "手机定位").badgePill(demo ? .purple:.green)
                }.buttonStyle(.plain).accessibilityLabel("切换模拟骑行")
            }
            Group { if let frame = preview.frame {
                Image(uiImage: frame.image)
                    .resizable()
                    .aspectRatio(848.0 / 480.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.black)
                    .aspectRatio(848.0 / 480.0, contentMode: .fit)
                    .overlay(Text("正在渲染仪表画面…").foregroundStyle(.white).font(.footnote))
            }
            }.overlay(RoundedRectangle(cornerRadius:12).stroke(homeCyan.opacity(0.28),lineWidth:1))
            if preview.frame?.showsTireExample == true {
                Text("胎压示例")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }.homeTile()
    }
}

private struct StockReadout<Content: View>: View {
    @ObservedObject var state: DashboardStockState
    let content: (StockVehicleReadings) -> Content
    var body: some View { content(state.reading) }
}
private let homeCyan = Color(red:0.23,green:0.82,blue:0.97)
private extension View {
    func homeTile() -> some View {
        padding(14).frame(maxWidth:.infinity,alignment:.leading)
            .background(RoundedRectangle(cornerRadius:18).fill(Color(red:0.086,green:0.106,blue:0.145)))
    }
    func badgePill(_ color:Color) -> some View {
        font(.caption.bold()).foregroundStyle(color == .gray ? Color.white.opacity(0.85):color)
            .padding(.horizontal,8).padding(.vertical,3).background(Capsule().fill(color.opacity(0.24)))
    }
}
private struct CyanPill: ButtonStyle {
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.subheadline.bold()).foregroundStyle(.black)
            .padding(.horizontal,13).padding(.vertical,6)
            .background(Capsule().fill(homeCyan)).opacity(configuration.isPressed ? 0.7:1)
    }
}
private struct HomeGroupBox: GroupBoxStyle {
    func makeBody(configuration:Configuration) -> some View {
        VStack(alignment:.leading,spacing:5) { configuration.label.font(.headline); configuration.content }.homeTile()
    }
}
private struct NavigationHomeCard: View {
    @ObservedObject var nav: RideNavigation
    let nativeCar: Bool
    let sharedStatus: String?
    let setEnabled: (Bool) -> Void
    let open: () -> Void

    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            Toggle("启用导航", isOn: Binding(get: { nav.enabled }, set: setEnabled))
            if nav.enabled { details }
        }.homeTile()
    }

    private var details: some View {
        let active = nav.destination != nil
        return VStack(alignment:.leading,spacing:9) {
            HStack(spacing:9) {
                Circle().fill(active ? homeCyan : nav.car || nav.hasKey ? .green : .gray).frame(width:10,height:10)
                VStack(alignment:.leading,spacing:2) {
                    HStack(spacing:5) { Text(nativeCar ? "CarPlay 汽车导航" : nav.provider.name + (nav.car ? "汽车导航" : "骑行导航")).font(.headline); Text(nav.car ? "汽车" : nav.bike ? "自行车":"电动车").badgePill(.cyan) }
                    Text(nav.car ? sharedStatus ?? "自由巡航 · 苹果地图" : nav.destination.map { "目的地：" + $0.name } ?? (nav.hasKey ? "已就绪 · 点击搜索目的地开始骑行导航" : "未配置" + nav.provider.name + " " + nav.provider.credential + " · 点击配置"))
                        .font(.caption).foregroundStyle(active ? homeCyan : .secondary)
                }
                Spacer(minLength:2)
                Button(nav.car ? "地图设置" : active ? "换地点" : nav.hasKey ? "设目的地" : "去配置",action:open).buttonStyle(CyanPill())
            }
            if active {
                Text(nav.routeSummary).font(.footnote)
                Button(role:.destructive) { nav.stop() } label: {
                    Label("结束导航",systemImage:"xmark.circle").font(.subheadline.bold())
                        .frame(maxWidth:.infinity).padding(.vertical,6).foregroundStyle(.red)
                        .background(Capsule().fill(.red.opacity(0.18)))
                }.buttonStyle(.plain)
            }
        }
    }
}
