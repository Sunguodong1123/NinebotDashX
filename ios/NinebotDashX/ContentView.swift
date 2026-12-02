import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scene
    @StateObject private var updateNotice = HomeUpdateNotice()
    @EnvironmentObject var controller: DashboardController
    @ViewState private var showSettings = false
    @ViewState private var showPairing = false
    @ViewState private var showBMS = false
    @ViewState private var showNavigation = false
    @ViewState private var showThemes = false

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
                    themeRow
                    streamControlCard
                    NavigationHomeCard(nav: controller.rideNavigation,
                                       nativeCar: controller.rideNavigation.car && controller.localCarPlayActive,
                                       sharedStatus: controller.localCarPlayActive ? controller.localCarPlayStatus : nil,
                                       setEnabled: controller.setNavigationEnabled) { showNavigation = true }
                    vehicleCard
                    BatteryHomeRow(state: controller.stockUI,
                                   waitingForData: controller.vehicle.phase == .active ||
                                       controller.antBMSEnabled || controller.xiaohaEnabled) { showBMS = true }
                }
                .padding()
            }
            .background(Color(red:0.038,green:0.059,blue:0.094))
            .onChange(of: showSettings || showPairing || showBMS || showNavigation || showThemes) { covered in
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
            .sheet(isPresented: $showBMS) { BMSSettingsView().environmentObject(controller) }
            .sheet(isPresented: $showThemes) {
                NavigationStack {
                    DashboardThemeGallery(
                        selected: controller.downloadedThemeID == nil ? controller.theme : nil,
                        select: { theme in
                            controller.selectBuiltInTheme(theme)
                            showThemes = false
                        },
                        store: controller.themeStore, selectedDownload: controller.downloadedThemeID,
                        selectDownload: { id in
                            controller.selectDownloadedTheme(id)
                            showThemes = false
                        },
                        didInstall: controller.downloadedThemeDidUpdate,
                        didDelete: controller.downloadedThemeDidDelete
                    )
                    .toolbar(.hidden, for: .navigationBar)
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }.preferredColorScheme(.dark)
    }

    private var themeRow: some View {
        HStack(spacing: 12) {
            Button {
                showThemes = true
            } label: {
                HStack(spacing: 7) {
                    Text(controller.selectedThemeTitle).font(.headline)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(homeCyan)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("仪表主题")
            .accessibilityValue(controller.selectedThemeTitle)
            WallpaperControl()
        }
        .homeTile(verticalPadding: 4)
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

}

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
                Image(uiImage: frame)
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
        }.homeTile()
    }
}

private struct BatteryHomeRow: View {
    @ObservedObject var state: DashboardStockState
    let waitingForData: Bool
    let open: () -> Void

    var body: some View {
        let summary = state.batterySummary ?? (waitingForData ? "等待电池数据" : "未接入")
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "battery.100.bolt")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.mint)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text("电池遥测").font(.headline)
                    Text(summary).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .homeTile()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("电池遥测")
        .accessibilityValue(summary)
    }
}
private let homeCyan = Color(red:0.23,green:0.82,blue:0.97)
private extension View {
    func homeTile(verticalPadding: CGFloat = 14) -> some View {
        padding(.horizontal, 14).padding(.vertical, verticalPadding)
            .frame(maxWidth:.infinity,alignment:.leading)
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

private struct DashboardThemeGallery: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("dashboard.favoriteThemes") private var favoriteIDs = ""
    @ViewState private var query = ""
    let selected: DashboardTheme?
    let select: (DashboardTheme) -> Void
    let store: DownloadedThemeStore
    let selectedDownload: String?
    let selectDownload: (String) -> Void
    let didInstall: (String) -> Void
    let didDelete: (String) -> Void

    private var favorites: Set<String> {
        Set(favoriteIDs.split(separator: ",").map(String.init))
    }

    private var visibleThemes: [DashboardTheme] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = DashboardTheme.allCases.filter {
            search.isEmpty || $0.title.localizedStandardContains(search) || $0.subtitle.localizedStandardContains(search)
        }
        let favoriteSet = favorites
        return matches.filter { favoriteSet.contains($0.id) } + matches.filter { !favoriteSet.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("仪表主题").font(.headline)
                Spacer()
                NavigationLink {
                    DownloadedThemeStoreView(store: store, selectedID: selectedDownload,
                                             select: selectDownload, didInstall: didInstall, didDelete: didDelete)
                        .toolbar(.visible, for: .navigationBar)
                } label: {
                    Label("主题商店", systemImage: "square.and.arrow.down")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(homeCyan)
                Button("完成") { dismiss() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(homeCyan)
            }
            .padding(.horizontal, 16)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索主题", text: $query)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("themeGallery.search")
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除搜索")
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(minHeight: 38)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 16)

            ScrollViewReader { proxy in
                ScrollView {
                    let themes = visibleThemes
                    if themes.isEmpty {
                        Text("没有匹配的主题")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                        ForEach(themes) { theme in
                            DashboardThemeTile(theme: theme, selected: theme == selected,
                                               favorite: favorites.contains(theme.id),
                                               select: { select(theme) },
                                               toggleFavorite: { toggleFavorite(theme) })
                                .id(theme.id)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear { if let selected { proxy.scrollTo(selected.id, anchor: .center) } }
                .onChange(of: query) { _ in
                    if let first = visibleThemes.first { proxy.scrollTo(first.id, anchor: .top) }
                }
            }
        }
        .padding(.top, 24)
        .background(Color(red: 0.055, green: 0.077, blue: 0.116))
    }

    private func toggleFavorite(_ theme: DashboardTheme) {
        var updated = favorites
        if updated.remove(theme.id) == nil { updated.insert(theme.id) }
        favoriteIDs = updated.sorted().joined(separator: ",")
    }
}

private struct DashboardThemeTile: View {
    @ViewState private var thumbnail: UIImage?
    let theme: DashboardTheme
    let selected: Bool
    let favorite: Bool
    let select: () -> Void
    let toggleFavorite: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 0) {
                Color.black
                    .aspectRatio(848.0 / 480.0, contentMode: .fit)
                    .overlay {
                        if let thumbnail {
                            Image(uiImage: thumbnail).resizable().scaledToFit()
                        } else {
                            Image(systemName: "speedometer")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
                HStack(spacing: 4) {
                    Text(theme.title).lineLimit(1)
                    if selected {
                        Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? homeCyan : Color.primary)
                .padding(.trailing, 36)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            }
            .padding([.horizontal, .top], 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .background(selected ? homeCyan.opacity(0.12) : Color.white.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(selected ? homeCyan : Color.white.opacity(0.12))
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottomTrailing) {
            Button(action: toggleFavorite) {
                Image(systemName: favorite ? "star.fill" : "star")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(favorite ? Color.yellow : Color.secondary)
                    .frame(width: 44, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(favorite ? "取消收藏\(theme.title)" : "收藏\(theme.title)")
        }
        .task(id: theme) {
            thumbnail = await DashboardThemeThumbnails.image(for: theme)
        }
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
