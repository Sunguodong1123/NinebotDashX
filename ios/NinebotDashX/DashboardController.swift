import Combine
import CoreVideo
import Foundation
import UIKit

final class DashboardPreviewState: ObservableObject {
    @Published var frame: UIImage?
}

final class DashboardStockState: ObservableObject {
    @Published var reading = StockVehicleReadings()
    @Published var batterySummary: String?
}

/// Central orchestrator: sensors -> telemetry snapshot -> render -> stream/encode,
/// plus BLE connections (Ninebot vehicle, ANT BMS, Xiaoha broadcast).
@MainActor
final class DashboardController: ObservableObject {
    // MARK: published UI state
    private(set) var snapshot = TelemetrySnapshot()
    let preview = DashboardPreviewState()
    var previewOnScreen = false {
        didSet { updateWarpPreviewTimer() }
    }
    var previewCovered = false {
        didSet { updateWarpPreviewTimer() }
    }
    private var styles: [String: ThemeStyle] = [:]
    private let drawing = DispatchQueue(label: "dash.dashboard.draw", qos: .userInitiated)
    private let frameSlot = DispatchSemaphore(value: 1)
    private let animationClockOrigin = Date(timeIntervalSinceNow: -ProcessInfo.processInfo.systemUptime)
    private var previewEpoch = 0
    let rideNavigation = RideNavigation()
    @Published private(set) var localCarPlayStatus = ""
    private var localCarPlayID: UUID?
    @Published private(set) var localCarPlayActive = false
    private var localCarPlayReceiver: NativeReceiver?
    private var localCarPlayStartupTask: Task<Void, Never>?
    private let localCarPlayTransport = SameDeviceProbe()
    private let localCarPlayKeepAlive = BackgroundKeepAlive()
    private var nativeMapFrames: CarWithinMapVideo? {
        didSet { rideNavigation.usesCarPlayVideo = nativeMapFrames != nil }
    }
    let stockUI = DashboardStockState()
    @Published private(set) var uiSpeedSource = DashboardSpeedSource.waiting
    @Published private(set) var uiConnected = false
    private var lastStockUI: TimeInterval = 0
    @Published private(set) var theme: DashboardTheme = .sport {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "dashboard.theme") }
    }
    let themeStore = DownloadedThemeStore()
    @Published private(set) var downloadedThemeID: String? {
        didSet { UserDefaults.standard.set(downloadedThemeID, forKey: "dashboard.downloadedTheme") }
    }
    private var selectedDownloadedTheme: DownloadedThemeStore.Installed? {
        downloadedThemeID.flatMap { themeStore.installed[$0] }
    }
    var selectedThemeTitle: String { selectedDownloadedTheme?.bundle.title ?? theme.title }
    private var selectedWallpaperTheme: ThemeWallpaperTarget.Theme {
        selectedDownloadedTheme.map { .downloaded($0.id) } ?? .builtIn(theme)
    }
    private var displaysCruiseMap: Bool { selectedDownloadedTheme?.hasNavigation ?? (theme == .navHUD) }

    func selectBuiltInTheme(_ theme: DashboardTheme) {
        downloadedThemeID = nil
        self.theme = theme
        didSelectTheme()
    }

    func selectDownloadedTheme(_ id: String) {
        guard themeStore.installed[id] != nil else { return }
        downloadedThemeID = id
        didSelectTheme()
    }

    func downloadedThemeDidUpdate(_ id: String) {
        if downloadedThemeID == id {
            objectWillChange.send()
            didSelectTheme()
        }
    }

    func downloadedThemeDidDelete(_ id: String) {
        guard downloadedThemeID == id else { return }
        downloadedThemeID = nil
        didSelectTheme()
    }

    private func didSelectTheme() {
        rideNavigation.ridingCruiseMapVisible = rideNavigation.enabled && displaysCruiseMap && !demoMode
        updateWarpPreviewTimer()
        renderPreviewNow()
    }

    func wallpaperTarget(for slot: ThemeWallpaperSlot) -> ThemeWallpaperTarget {
        ThemeWallpaperTarget(theme: selectedWallpaperTheme, slot: slot)
    }

    private func wallpaperThemeTitle(_ target: ThemeWallpaperTarget) -> String {
        switch target.theme {
        case .builtIn(let theme): return theme.title
        case .downloaded(let id): return themeStore.installed[id]?.bundle.title ?? id
        }
    }
    @Published var dialLimit = SpeedometerScale.defaultMaximum {
        didSet { UserDefaults.standard.set(dialLimit, forKey: "dashboard.dialLimit") }
    }
    @Published var hybridSpeedEnabled = true {
        didSet {
            UserDefaults.standard.set(hybridSpeedEnabled, forKey: "dashboard.hybridSpeed")
            speedSelector = DashboardSpeedSelector()
        }
    }
    @Published var speedSensitivityEnabled = true {
        didSet {
            UserDefaults.standard.set(speedSensitivityEnabled, forKey: "dashboard.speedSensitivity")
            fusion.usesInertialSpeed = speedSensitivityEnabled
        }
    }
    @Published var speedSensitivityLevel = SpeedSensitivityLevel.standard {
        didSet {
            UserDefaults.standard.set(speedSensitivityLevel.rawValue, forKey: "dashboard.speedSensitivityLevel")
            fusion.gpsInternalLagSeconds = speedSensitivityLevel.rawValue
        }
    }
    private var speedSelector = DashboardSpeedSelector()
    private var speedHistory: [Double] = []
    private var powerHold = MotorPowerPeakHold()
    private var historyAt = Date.distantPast
    @Published var powerPercentEnabled = false {
        didSet {
            UserDefaults.standard.set(powerPercentEnabled, forKey: "dashboard.powerPercentEnabled")
            renderPreviewNow()
        }
    }
    @Published var powerPercentReference = PowerPercentDisplay() {
        didSet {
            UserDefaults.standard.set(powerPercentReference.driveWatts, forKey: "dashboard.powerPercentDriveWatts")
            UserDefaults.standard.set(powerPercentReference.regenWatts, forKey: "dashboard.powerPercentRegenWatts")
            renderPreviewNow()
        }
    }
    @Published var nitroEffectStyle = NitroEffectStyle(
        rawValue: UserDefaults.standard.string(forKey: "dashboard.nitroEffectStyle") ?? ""
    ) ?? .redGlow {
        didSet {
            UserDefaults.standard.set(nitroEffectStyle.rawValue, forKey: "dashboard.nitroEffectStyle")
            renderPreviewNow()
        }
    }
    private var nitroWarpExit: (onset: TimeInterval, endedAt: TimeInterval)?

    @Published var nitroTriggerMode = NitroTriggerMode(
        rawValue: UserDefaults.standard.string(forKey: "dashboard.nitroTriggerMode") ?? ""
    ) ?? .auto {
        didSet {
            UserDefaults.standard.set(nitroTriggerMode.rawValue, forKey: "dashboard.nitroTriggerMode")
            nitroSimulation = NitroSimulation()
        }
    }
    private var nitroSimulation = NitroSimulation()
    private var factoryNitroSeen = false

    @Published var nosEffectStrength: Double {
        didSet {
            UserDefaults.standard.set(nosEffectStrength, forKey: "dashboard.nosEffectStrength")
            renderPreviewNow()
        }
    }
    @Published var autoResumeAfterPower = true {
        didSet {
            UserDefaults.standard.set(autoResumeAfterPower, forKey: "projection.autoResumeAfterPower")
            vehicle.autoResumeProjection = autoResumeAfterPower
            if !autoResumeAfterPower && (waitingForPower || resumingUDP) {
                logStore.log("已在设置关闭自动重投，结束等待")
                stopStreaming()
            }
        }
    }
    @Published private(set) var waitingForPower = false
    @Published var streaming = false {
        didSet { if renderTimer != nil { installRenderTimer() } }
    }
    @Published var streamStatus = "未推流"
    private let wallpapers = ThemeWallpaperStore()
    private let resourceStore = ThemeResourceStore(directory: FileManager.default.urls(for: .applicationSupportDirectory,
        in: .userDomainMask)[0].appendingPathComponent("DashboardResources-v1"), verifyImage: DownloadedWallpaper.verify)
    private let downloadedWallpaper = DownloadedWallpaper()
    private var resourceRevision = 0

    func refreshResources() async throws -> Bool {
        let previous = await resourceStore.installed()
        let pack = try await resourceStore.update()
        applyResources(pack)
        return pack.revision > previous.revision
    }
    private func applyResources(_ pack: ThemeResources) {
        guard pack.revision > resourceRevision else { return }
        resourceRevision = pack.revision
        styles = pack.themes
        renderPreviewNow()
    }
    private var resourceGIF: URL? {
        guard selectedDownloadedTheme == nil else { return nil }
        return styles[theme.rawValue]?.wallpaperGIF.map { resourceStore.directory.appendingPathComponent($0 + ".gif") }
    }
    private func wallpaperFrame(at uptime: TimeInterval, nosReleaseStartedAt: TimeInterval?) -> UIImage? {
        wallpapers.frame(for: selectedWallpaperTheme, at: uptime, nosReleaseStartedAt: nosReleaseStartedAt)
            ?? downloadedWallpaper.frame(resourceGIF, at: uptime)
    }
    @Published private(set) var pendingWallpapers: [ThemeWallpaperTarget: UUID] = [:]
    @Published var wallpaperError: String?
    @Published var demoMode = false
    @Published var dashboardIP = "192.168.1.1" {
        didSet { UserDefaults.standard.set(dashboardIP, forKey: "dashboard.ip") }
    }
    @Published var fpsSelection = 15

    // vehicle connection (carwithin logic)
    let vehicle = NinebotVehicleConnection()
    // ANT BMS
    let bmsClient = ANTBMSClient()
    @Published var antBMSEnabled = false {
        didSet {
            UserDefaults.standard.set(antBMSEnabled, forKey: "antBMSEnabled")
            if antBMSEnabled { bmsClient.start() } else { bmsClient.stop() }
        }
    }
    @Published var bmsCardConfiguration = ANTBMSCardConfiguration()

    // xiaoha
    let xiaoha = XiaohaScanner()
    @Published var xiaohaEnabled = false {
        didSet {
            UserDefaults.standard.set(xiaohaEnabled, forKey: "xiaohaEnabled")
            if xiaohaEnabled { xiaoha.start() } else { xiaoha.stop() }
        }
    }
    @Published var latestXiaoha: XiaohaBatteryReading?

    let logStore = DiagnosticLogStore()

    private let fusion = SpeedFusionEngine()
    private let demo = DemoRideSimulator()
    private let renderer = DashboardRenderer()
    private let streamer = NinebotStreamer()
    private let bmsOverlay = BMSOverlayPresenter()
    private var lastPreviewAt: TimeInterval = 0
    private var lastStatusSampleAt: TimeInterval = -.infinity
    private var renderTimer: Timer?
    private var warpPreviewTimer: Timer?
    private var trip = TripStats(heartbeatTimeout: NinebotStreamer.heartbeatTimeout)
    private var cancellables = Set<AnyCancellable>()
    private var lastSpeedUpdateAt: TimeInterval = 0
    private var lastSnapshotTime = Date()
    private var navigationRequested = false
    private let wakeProbe = DashboardWakeProbe()
    private var rideVehicleID: UUID?
    private var returnObserved = false
    private var hadHeartbeat = false
    private var resumingUDP = false
    private var udpSession: UUID?

    init() {
        let savedNOSStrength = UserDefaults.standard.object(forKey: "dashboard.nosEffectStrength") as? Double ?? 1
        nosEffectStrength = savedNOSStrength.isFinite ? min(2, max(0, savedNOSStrength)) : 1
        let savedTheme = UserDefaults.standard.string(forKey: "dashboard.theme")
        if savedTheme == "powerMax" {
            theme = .virtualCockpit
            UserDefaults.standard.set(DashboardTheme.virtualCockpit.rawValue, forKey: "dashboard.theme")
        } else {
            theme = DashboardTheme(rawValue: savedTheme ?? "") ?? .firefly
        }
        if let savedDownload = UserDefaults.standard.string(forKey: "dashboard.downloadedTheme") {
            downloadedThemeID = themeStore.installed[savedDownload] == nil ? nil : savedDownload
        }
        dashboardIP = UserDefaults.standard.string(forKey: "dashboard.ip") ?? "192.168.1.1"
        antBMSEnabled = UserDefaults.standard.bool(forKey: "antBMSEnabled")
        xiaohaEnabled = UserDefaults.standard.bool(forKey: "xiaohaEnabled")
        bmsCardConfiguration = ANTBMSCardConfiguration(
            savedFields: UserDefaults.standard.stringArray(forKey: "antBMSCardFields"),
            sizeRawValue: UserDefaults.standard.object(forKey: "antBMSCardSize") as? Int,
            positionRawValue: UserDefaults.standard.object(forKey: "antBMSPosition") as? Int,
            backgroundRawValue: UserDefaults.standard.object(forKey: "antBMSCardBackground") as? Int)
        hybridSpeedEnabled = UserDefaults.standard.object(forKey: "dashboard.hybridSpeed") as? Bool ?? true
        speedSensitivityEnabled = UserDefaults.standard.object(forKey: "dashboard.speedSensitivity") as? Bool ?? true
        fusion.usesInertialSpeed = speedSensitivityEnabled
        speedSensitivityLevel = SpeedSensitivityLevel(
            rawValue: UserDefaults.standard.double(forKey: "dashboard.speedSensitivityLevel")
        ) ?? .standard
        fusion.gpsInternalLagSeconds = speedSensitivityLevel.rawValue
        let savedLimit = UserDefaults.standard.integer(forKey: "dashboard.dialLimit")
        dialLimit = SpeedometerScale.maximum(for: savedLimit)
        powerPercentEnabled = UserDefaults.standard.bool(forKey: "dashboard.powerPercentEnabled")
        powerPercentReference = PowerPercentDisplay(
            driveWatts: UserDefaults.standard.integer(forKey: "dashboard.powerPercentDriveWatts"),
            regenWatts: UserDefaults.standard.integer(forKey: "dashboard.powerPercentRegenWatts"))
        autoResumeAfterPower = (UserDefaults.standard.object(forKey: "projection.autoResumeAfterPower") as? Bool) ?? true
        vehicle.autoResumeProjection = autoResumeAfterPower
        wireCallbacks()
        Task { applyResources(await resourceStore.installed()) }
    }

    private func wireCallbacks() {
        Publishers.MergeMany(vehicle.$status.map { _ in () }.eraseToAnyPublisher(),
                             vehicle.$garage.map { _ in () }.eraseToAnyPublisher(),
                             vehicle.$phase.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
                             vehicle.$rangeMode.removeDuplicates().map { _ in () }.eraseToAnyPublisher())
            .sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        let center = NotificationCenter.default
        center.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                self?.streamer.setBackgrounded(true)
                self?.updateWarpPreviewTimer()
            }
            .store(in: &cancellables)
        center.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                self?.streamer.setBackgrounded(false)
                self?.updateWarpPreviewTimer()
            }
            .store(in: &cancellables)
        UIDevice.current.isBatteryMonitoringEnabled = true
        fusion.onHeading = { [weak self] degrees in self?.rideNavigation.updateCompass(degrees) }
        fusion.onLocation = { [weak self] fix in
            guard let self else { return }
            self.rideNavigation.ridingCruiseMapVisible = self.rideNavigation.enabled && self.displaysCruiseMap && !self.demoMode
            self.rideNavigation.locate(fix)
        }
        rideNavigation.onActive = { [weak self] _ in self?.renderPreviewNow() }
        fusion.onLog = { [weak self] in self?.logStore.log($0) }
        streamer.onLog = { [weak self] in self?.logStore.log($0) }
        streamer.onConfirmedHeartbeat = { [weak self] id, receivedAt in
            guard let self, self.streaming, self.udpSession == id, !self.waitingForPower,
                  self.streamer.state == .streaming else { return }
            self.trip.confirmHeartbeat(at: receivedAt)
        }
        streamer.onStateChange = { [weak self] id, state in
            guard let self else { return }
            Task { @MainActor in
                guard self.udpSession == id, self.streaming, !self.waitingForPower, self.streamer.state == state else { return }
                switch state {
                case .idle: break
                case .retrying(let message):
                    self.trip.pause(at: ProcessInfo.processInfo.systemUptime)
                    self.streamStatus = message
                case .waitingReply:
                    if self.hadHeartbeat && self.autoResumeAfterPower {
                        self.enterPowerStandby(knownOffline: true)
                        if self.navigationRequested { self.vehicle.pauseForMissingDashboard() }
                    } else if self.hadHeartbeat {
                        self.stopStreaming()
                    } else {
                        self.streamStatus = "等待九号仪表回应…"
                    }
                case .streaming:
                    self.hadHeartbeat = true
                    self.resumingUDP = false
                    self.streamStatus = "仪表已回应 · 正在推流"
                case .failed(let msg):
                    self.stopStreaming()
                    self.streamStatus = msg
                }
                self.objectWillChange.send()
            }
        }
        streamer.onDashboardFeedback = { [weak self] in self?.logStore.log($0) }
        vehicle.onProjectionStandby = { [weak self] in self?.enterPowerStandby(knownOffline: false) }
        vehicle.onDashboardExit = { [weak self] in
            guard let self, self.streaming else { return }
            // The vehicle manager owns the pending exit acknowledgement.
            self.navigationRequested = false
            self.stopStreaming()
        }
        wakeProbe.onLog = { [weak self] in self?.logStore.log($0) }
        vehicle.onLog = { [weak self] in self?.logStore.log($0) }
        bmsClient.onLog = { [weak self] in self?.logStore.log("BMS：" + $0) }
        bmsClient.onChange = { [weak self] in self?.objectWillChange.send() }
        xiaoha.onReading = { [weak self] reading in
            Task { @MainActor in self?.latestXiaoha = reading }
        }
    }

    // MARK: lifecycle

    func start() {
        guard renderTimer == nil else { return }
        fusion.start()
        fusion.setBackgroundLocationEnabled(false)
        if antBMSEnabled { bmsClient.start() }
        if xiaohaEnabled { xiaoha.start() }
        installRenderTimer()
    }

    private func installRenderTimer() {
        renderTimer?.invalidate()
        let fps = streaming ? fpsSelection : 15
        let timer = Timer(timeInterval: 1.0 / Double(fps), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        renderTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        updateWarpPreviewTimer()
    }

    private var isWarpTheme: Bool { theme == .warpTunnel && downloadedThemeID == nil }

    private var canPreview: Bool {
        previewOnScreen && !previewCovered && UIApplication.shared.applicationState != .background
    }

    private func updateWarpPreviewTimer() {
        guard renderTimer != nil, isWarpTheme, canPreview, !streaming else {
            warpPreviewTimer?.invalidate()
            warpPreviewTimer = nil
            return
        }
        guard warpPreviewTimer == nil else { return }
        // Animate from the latest telemetry snapshot without polling Bluetooth at preview cadence.
        let timer = Timer(timeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.requestFrame(preview: true, video: false, at: ProcessInfo.processInfo.systemUptime)
            }
        }
        timer.tolerance = 0.002
        warpPreviewTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        renderTimer?.invalidate(); renderTimer = nil
        updateWarpPreviewTimer()
        fusion.stop()
        stopLocalCarPlay()
        stopStreaming()
    }

    // MARK: streaming control — carwithin-style: BLE first, navi on, then stream

    func openCarDestination(_ url: URL, completion: @escaping (Bool) -> Void) {
        guard rideNavigation.enabled, localCarPlayActive else { completion(false); return }
        UIApplication.shared.open(url, options: [:]) { opened in
            completion(opened)
        }
    }

    func startLocalCarPlay(ssid: String, password: String) {
        guard rideNavigation.enabled, rideNavigation.car, !localCarPlayActive else { return }
        guard !ssid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (try? AccessoryMessages.WiFi(ssid: ssid, password: password)) != nil else {
            localCarPlayStatus = "请输入有效的 Wi-Fi 名称。密码需要 8–63 字节，开放网络可留空。"
            return
        }
        #if targetEnvironment(simulator)
        localCarPlayStatus = "本机 CarPlay 需要实体 iPhone。"
        #else
        guard let address = ReceiverConfiguration.wifiIPv4Address() else {
            localCarPlayStatus = "请先让 iPhone 加入 Wi-Fi。"
            return
        }
        guard let identity = try? AccessoryIdentityStore.load() else {
            localCarPlayStatus = "请先导入有效的 CarPlay 配件认证身份。"
            return
        }
        localCarPlayActive = true
        localCarPlayStatus = "正在启动本机 CarPlay…"
        let id = UUID()
        localCarPlayID = id
        let config = ReceiverConfiguration(name: "DashX", address: address, ssid: ssid, password: password,
                                           width: 872, height: 864, maxFPS: 30, audioEnabled: false,
                                           deviceID: ReceiverConfiguration.persistentDeviceID())
        let receiver = NativeReceiver()
        localCarPlayReceiver = receiver
        let frames = CarWithinMapVideo(size: CGSize(width: 436, height: 432), preferHardware: true, requestKeyframe: { [weak receiver] in
            receiver?.requestKeyFrame(reason: "DashX 地图")
        }, onError: { [weak self] error in
            DispatchQueue.main.async {
                guard let self, self.localCarPlayID == id else { return }
                self.logStore.log(error.localizedDescription)
            }
        })
        nativeMapFrames = frames
        let finish: (String) -> Void = { [weak self] message in
            guard let self, self.localCarPlayID == id else { return }
            self.stopLocalCarPlay()
            self.localCarPlayStatus = message
        }
        localCarPlayTransport.onStage = { [weak self] message in
            guard let self, self.localCarPlayID == id else { return }
            self.localCarPlayStatus = message
        }
        localCarPlayTransport.onFinished = finish
        receiver.onListening = { [weak self] port in
            guard let self, self.localCarPlayID == id else { return }
            var live = config
            live.port = port
            self.localCarPlayTransport.start(configuration: live, identity: identity)
        }
        receiver.onControlConnected = { [weak self] in
            guard let self, self.localCarPlayID == id else { return }
            self.localCarPlayTransport.didConnectControl()
        }
        receiver.onLog = { [weak self] message in
            guard let self, self.localCarPlayID == id else { return }
            self.logStore.log(message)
        }
        receiver.onFailure = { finish("本机 CarPlay 接收失败，请检查本地网络权限和连接日志。") }
        receiver.onVideo = { [weak frames] data, codec in
            guard codec == .h264 else { return }
            frames?.appendH264(data)
        }
        localCarPlayStartupTask = Task { [weak self] in
            for _ in 0..<120 {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, self?.localCarPlayID == id else { return }
                if let self, self.localCarPlayImage() != nil {
                    do {
                        try CarPlayWiFiPasswords.remember(password, for: ssid)
                        self.localCarPlayStatus = "正在接收本机 CarPlay 画面"
                    } catch {
                        self.localCarPlayStatus = "CarPlay 已连接，钥匙串未能保存此 Wi-Fi 密码"
                    }
                    return
                }
            }
            finish("等待本机 CarPlay 画面超时，请核对 Wi-Fi 信息和认证身份。")
        }
        localCarPlayKeepAlive.start()
        receiver.start(configuration: config, identity: identity)
        previewEpoch &+= 1
        renderPreviewNow()
        #endif
    }

    func localCarPlayImage() -> CGImage? {
        localCarPlayActive ? nativeMapFrames?.displayFrame().image : nil
    }

    func touchLocalCarPlay(_ points: [TouchPoint]) {
        localCarPlayReceiver?.touches(source: "DashX", points)
    }

    func showLocalCarPlayHome() {
        localCarPlayReceiver?.press(.home)
    }

    func stopLocalCarPlay() {
        localCarPlayID = nil
        localCarPlayTransport.stop()
        localCarPlayTransport.onFinished = nil
        localCarPlayTransport.onStage = nil
        localCarPlayReceiver?.stop()
        localCarPlayReceiver = nil
        localCarPlayStartupTask?.cancel()
        localCarPlayStartupTask = nil
        localCarPlayKeepAlive.stop()
        localCarPlayActive = false
        nativeMapFrames?.stop()
        nativeMapFrames = nil
        localCarPlayStatus = ""
        previewEpoch &+= 1
        renderPreviewNow()
    }

    func selectNavigationMode(_ mode: Int) {
        guard rideNavigation.enabled, mode != rideNavigation.mode else { return }
        stopLocalCarPlay()
        rideNavigation.setMode(mode)
    }

    func setNavigationEnabled(_ enabled: Bool) {
        guard rideNavigation.enabled != enabled else { return }
        rideNavigation.setEnabled(enabled)
        if !enabled && localCarPlayActive { stopLocalCarPlay() }
        renderPreviewNow()
    }

    func startStreaming() {
        guard !streaming else { return }
        trip.waitForNewRide(at: ProcessInfo.processInfo.systemUptime)
        rideVehicleID = vehicle.garage.selected?.id
        streaming = true
        streamStatus = "正在启动投屏…"
        fusion.setBackgroundLocationEnabled(true)
        // If a vehicle is paired, run the carwithin flow: connect BLE, authenticate,
        // send navi-on (0x71). The dashboard then wakes its Wi-Fi projection.
        if vehicle.garage.selected != nil {
            navigationRequested = true
            vehicle.startProjection()
            logStore.log("已通过 BLE 请求仪表开启导航投屏（免九号出行）")
        } else {
            logStore.log("未配对车辆：假定仪表已通过九号出行开启投屏")
            beginUDPStream()
        }
    }

    func retryWaitingProjection() {
        guard streaming, waitingForPower, autoResumeAfterPower else { return }
        if navigationRequested {
            guard rideVehicleID == vehicle.garage.selected?.id else { stopStreaming(); return }
            if vehicle.phase == .idle { vehicle.startProjection() }
            else { vehicle.dashboardIsBack() }
        } else {
            resumeVideo()
            beginUDPStream()
        }
        logStore.log("已手动请求重投，继续等待当前仪表")
    }

    func stopStreaming() {
        guard streaming else { return }
        trip.pause(at: ProcessInfo.processInfo.systemUptime)
        streaming = false
        waitingForPower = false
        returnObserved = false
        resumingUDP = false
        hadHeartbeat = false
        udpSession = nil
        rideVehicleID = nil
        wakeProbe.reset()
        streamStatus = "未推流"
        fusion.setBackgroundLocationEnabled(false)
        if navigationRequested {
            navigationRequested = false
            vehicle.stopProjection()
        }
        streamer.stop()
    }

    private func enterPowerStandby(knownOffline: Bool) {
        guard streaming, autoResumeAfterPower, !waitingForPower else { return }
        trip.pause(at: ProcessInfo.processInfo.systemUptime)
        waitingForPower = true
        returnObserved = false
        resumingUDP = false
        hadHeartbeat = false
        udpSession = nil
        wakeProbe.begin(knownOffline: knownOffline)
        streamer.stop(notifyDashboard: false)
        streamStatus = "等待仪表重新上线…"
        logStore.log("自动重投待机，等待原车辆蓝牙重连或仪表心跳恢复")
    }

    private func watchVehicleNavigation() {
        guard streaming else { return }
        if navigationRequested {
            guard rideVehicleID == vehicle.garage.selected?.id else { stopStreaming(); return }
            if vehicle.phase == .failed {
                let reason = vehicle.status
                stopStreaming()
                streamStatus = reason
                return
            }
        }

        let now = ProcessInfo.processInfo.systemUptime
        if waitingForPower {
            if navigationRequested && vehicle.phase == .active {
                resumeVideo()
            } else {
                guard streamer.state == .idle || streamer.state.isFailure else { return }
                if wakeProbe.detectsReturn(ip: dashboardIP.trimmingCharacters(in: .whitespacesAndNewlines), now: now) {
                    logStore.log("待机心跳已恢复，收到两次匹配回应")
                    returnObserved = true
                    if navigationRequested { vehicle.dashboardIsBack() }
                }
                guard returnObserved else { return }
                if navigationRequested {
                    if vehicle.phase == .idle {
                        returnObserved = false
                        vehicle.startProjection()
                    }
                    return
                }
                resumeVideo()
            }
        }
        if !navigationRequested || vehicle.phase == .active {
            beginUDPStream()
        }
    }

    private func resumeVideo() {
        wakeProbe.reset()
        returnObserved = false
        waitingForPower = false
        resumingUDP = true
        udpSession = nil
        streamStatus = "仪表已上线，正在恢复投屏…"
        logStore.log("仪表已上线，重新建立视频连接")
    }

    private func beginUDPStream() {
        guard udpSession == nil else { return }
        let id = UUID()
        udpSession = id
        var config = NinebotStreamer.Config()
        config.dashboardIP = dashboardIP.trimmingCharacters(in: .whitespacesAndNewlines)
        config.resumingAfterPower = resumingUDP
        config.fps = fpsSelection
        streamer.start(config: config, sessionID: id)
    }

    func toggleDemo() {
        demoMode.toggle()
        demo.setActive(demoMode)
        powerHold = MotorPowerPeakHold()
        snapshot.roundDialOutput = 0
        speedHistory.removeAll(keepingCapacity: true)
        historyAt = .distantPast
        logStore.log(demoMode ? "已进入模拟骑行模式" : "已退出模拟骑行模式")
    }

    func resetTrip() {
        trip.reset(at: ProcessInfo.processInfo.systemUptime)
        powerHold = MotorPowerPeakHold()
        snapshot.roundDialOutput = 0
        speedHistory.removeAll(keepingCapacity: true)
        historyAt = .distantPast
        if demoMode { demo.setActive(false); demo.setActive(true) }
        snapshot.maxSpeedKph = 0
        snapshot.heldOutputWatts = 0
        snapshot.peakPowerWatts = 0
        snapshot.peakRegenWatts = 0
        logStore.log("已重置行程里程、极速与功率峰值统计")
    }

    // MARK: main render tick (~15 Hz)

    private func tick() {
        var s = TelemetrySnapshot()
        let now = Date()
        let dt = min(1.0, now.timeIntervalSince(lastSnapshotTime))
        lastSnapshotTime = now

        s.longitudinalG = fusion.longitudinalG
        s.leanAngleDeg = fusion.leanAngleDeg
        s.altitudeMeters = fusion.hasGPSFix ? fusion.altitudeMeters : nil
        s.headingDegrees = fusion.headingDegrees
        s.hasGPSFix = fusion.hasGPSFix

        // Preserve auxiliary sources for any field the vehicle does not report.
        let antReading = bmsClient.freshReading
        if antBMSEnabled, let reading = antReading {
            s.batteryPercent = reading.stateOfCharge
            s.batteryVoltage = reading.voltage
            s.batteryCurrentAmps = reading.current
            s.batteryTempMax = reading.maximumTemperature
            s.batteryCellDeltaV = reading.cellDelta
            s.vehiclePowerWatts = Double(reading.power)
            s.batterySource = .antBMS
            s.antBMSConnected = true
        } else if xiaohaEnabled, let x = latestXiaoha, Date().timeIntervalSince(x.observedAt) < 30 {
            s.batteryPercent = x.percent
            s.batterySource = .xiaoha
        } else {
            s.batteryPercent = nil
            s.batterySource = .none
        }

        let uptime = ProcessInfo.processInfo.systemUptime
        let brakingSince = speedSelector.brakingRead(for: fusion.brakingEventAt,
            enabled: hybridSpeedEnabled && speedSensitivityEnabled && !demoMode && vehicle.phase == .active,
            previousWheel: snapshot.stockVehicle.speedKph, at: uptime)
        let stock = vehicle.pollStockTelemetry(at: uptime, includeSpeed: hybridSpeedEnabled,
                                               canSyncStatusTheme: streaming && !waitingForPower && streamer.state == .streaming,
                                               brakingSince: brakingSince)
        stock.apply(to: &s)
        if uptime - lastStockUI >= 0.5 {
            lastStockUI = uptime
            updateStockReadout(s)
        }
        let fix = fusion.speedFix(at: now)
        (s.speedKph, s.speedSource) = speedSelector.select(bluetooth: hybridSpeedEnabled ? stock.speedKph : nil,
            gps: fix?.kph, fixTime: fix?.time, phoneSpeed: (fix?.kph ?? 0) <= 1.5 ? 0 : fusion.speedKph,
            compensatedGPSSpeed: speedSensitivityEnabled ? fusion.speedKph : nil,
            wheelRequestAt: stock.speedRequestAt, now: uptime)

        trip.record(speed: s.speedKph, watts: s.vehiclePowerWatts, at: uptime)
        s.tripDistanceKm = trip.distanceKm
        s.maxSpeedKph = trip.maxSpeedKph
        s.tripDurationSec = trip.duration(at: uptime)
        s.peakPowerWatts = trip.peakPowerWatts
        s.peakRegenWatts = abs(trip.peakRegenWatts)

        s.bleConnected = vehicle.phase == .active
        s.dashboardConnected = streamer.state == .streaming
        let phoneLevel = UIDevice.current.batteryLevel
        s.phonePercent = phoneLevel >= 0 ? Int((phoneLevel * 100).rounded()) : nil
        s.timestamp = now

        if !s.bleConnected || demoMode {
            factoryNitroSeen = false
        } else if stock.nosPercent != nil {
            factoryNitroSeen = true
        }
        if demoMode { demo.snapshot(into: &s, at: uptime) }
        if !demoMode && (nitroTriggerMode == .algorithm || (nitroTriggerMode == .auto && !factoryNitroSeen)) {
            nitroSimulation.apply(to: &s, at: uptime)
        } else {
            nitroSimulation = NitroSimulation()
        }
        s.nosGlowIntensity = NOSGlowPulse.intensity(at: uptime, since: s.stockVehicle.nosReleaseStartedAt)
        s.heldOutputWatts = powerHold.update(s.vehiclePowerWatts, at: uptime)
        let gauge = MotorPowerGauge(s)
        let dialOutput = gauge.easedDialOutput(from: snapshot.roundDialOutput ?? 0, elapsed: dt)
        s.roundDialOutput = dialOutput
        let animatingDial = (theme == .bmwSport || theme == .sport) && abs(dialOutput - gauge.output) > 0.002
        s.dialLimit = dialLimit
        s.avgSpeedKph = s.tripDurationSec > 0 ? s.tripDistanceKm * 3600 / s.tripDurationSec : 0
        if now.timeIntervalSince(historyAt) >= 1 {
            speedHistory.append(s.speedKph)
            if speedHistory.count > 36 { speedHistory.removeFirst() }
            historyAt = now
        }
        s.speedHistory = speedHistory
        if let watts = s.vehiclePowerWatts, watts.isFinite {
            s.cockpitLastWatts = watts
            s.cockpitPowerMix = min(1, snapshot.cockpitPowerMix + max(0, dt) / 0.35)
        } else {
            s.cockpitLastWatts = snapshot.cockpitLastWatts
            s.cockpitPowerMix = max(0, snapshot.cockpitPowerMix - max(0, dt) / 0.35)
        }
        if let onset = snapshot.stockVehicle.nosReleaseStartedAt, s.stockVehicle.nosReleaseStartedAt == nil {
            nitroWarpExit = (onset, uptime)
        } else if s.stockVehicle.nosReleaseStartedAt != nil {
            nitroWarpExit = nil
        }
        if (snapshot.stockVehicle.nosReleaseStartedAt == nil) != (s.stockVehicle.nosReleaseStartedAt == nil) {
            lastPreviewAt = 0
        }
        snapshot = s
        if uiSpeedSource != s.speedSource { uiSpeedSource = s.speedSource }
        if uiConnected != s.dashboardConnected { uiConnected = s.dashboardConnected }

        watchVehicleNavigation()

        let fadingNitroWarp = nitroEffectStyle == .purpleWarp
            && nitroWarpExit.map { uptime - $0.endedAt < 0.5 } == true
        let animatedPreview = (selectedDownloadedTheme?.isAnimated ?? theme.isContinuousDynamic) || s.isSimulated || s.stockVehicle.nosReleaseStartedAt != nil || fadingNitroWarp || s.speedKph > 0.5
            || abs(s.vehiclePowerWatts ?? 0) > 15
        let previewInterval = (animatedPreview || localCarPlayActive || animatingDial) ? 0.061 : 0.19
        let normalWallpaper = wallpaperTarget(for: .normal)
        let sendVideo = streaming && !waitingForPower && (streamer.state == .streaming || streamer.state == .waitingReply)
        let wantsPreview = canPreview && (isWarpTheme ? warpPreviewTimer == nil :
            (wallpapers.isAnimated(normalWallpaper) || resourceGIF != nil || uptime - lastPreviewAt >= previewInterval))
        requestFrame(preview: wantsPreview, video: sendVideo, at: uptime)
    }

    private func updateStockReadout(_ live: TelemetrySnapshot) {
        let stock = live.stockVehicle
        let previous = stockUI.reading
        if stock.watts != previous.watts || stock.batteryPercent != previous.batteryPercent ||
            stock.rangeKm != previous.rangeKm || stock.rangeMode != previous.rangeMode {
            stockUI.reading = stock
        }

        let summary: String?
        switch (live.batterySource, live.batteryPercent) {
        case (.vehicleBLE, let percent?):
            let voltage = live.batteryVoltage.map { String(format: " · ANT %.1f V", $0) } ?? ""
            summary = "原厂 \(percent)%\(voltage)"
        case (.antBMS, let percent?):
            let voltage = live.batteryVoltage.map { String(format: " · %.1f V", $0) } ?? ""
            summary = "ANT BMS \(percent)%\(voltage)"
        case (.xiaoha, let percent?):
            summary = "小哈 \(percent)%"
        default:
            summary = nil
        }
        if stockUI.batterySummary != summary {
            stockUI.batterySummary = summary
        }
    }

    private var canShowPreviewTireExample: Bool {
        !streaming && !demoMode && !snapshot.stockVehicle.tires.hasSamples
    }

    // The render queue releases the slot without waiting for SwiftUI to publish the preview.
    private func requestFrame(preview wantsPreview: Bool, video: Bool, at uptime: TimeInterval) {
        guard wantsPreview || video, frameSlot.wait(timeout: .now()) == .success else { return }
        if wantsPreview { lastPreviewAt = uptime }
        var frame = snapshot
        frame.powerPercentReference = powerPercentReference
        frame.powerPercentEnabled = powerPercentEnabled
        frame.nosEffectStrength = nosEffectStrength
        let theme = self.theme, downloaded = selectedDownloadedTheme
        let nosStart = frame.stockVehicle.nosReleaseStartedAt
        if isWarpTheme {
            frame.timestamp = animationClockOrigin.addingTimeInterval(uptime)
            frame.nosGlowIntensity = NOSGlowPulse.intensity(at: uptime, since: nosStart)
        }
        let hasNitroWallpaper = wallpapers.image(for: wallpaperTarget(for: .nos)) != nil
        if hasNitroWallpaper {
            frame.nosGlowIntensity = 0
        }
        if !hasNitroWallpaper, nosEffectStrength > 0 {
            switch nitroEffectStyle {
            case .redGlow:
                frame.centerNOSPhase = NOSGlowPulse.phase(at: uptime, since: nosStart)
            case .purpleWarp:
                frame.nosGlowIntensity = 0
                if let nosStart {
                    frame.nitroWarpElapsed = max(0, uptime - nosStart)
                } else if let exit = nitroWarpExit, uptime - exit.endedAt < 0.5 {
                    frame.nitroWarpElapsed = max(0, exit.endedAt - exit.onset)
                    frame.nitroWarpFade = max(0, 1 - (uptime - exit.endedAt) / 0.5)
                }
            }
        }
        let s = frame, session = udpSession, epoch = previewEpoch
        let wallpaper = wallpaperFrame(at: uptime, nosReleaseStartedAt: nosStart)
        let style = (downloaded == nil ? styles[theme.rawValue] : nil) ?? ThemeStyle()
        let showsTireExample = wantsPreview && !video && canShowPreviewTireExample
        let showsNavigation = rideNavigation.enabled
        var guidance = showsNavigation && !rideNavigation.car
            ? rideNavigation.frame : GuidanceFrame()
        if showsNavigation && rideNavigation.car {
            if let nativeMapFrames {
                let video = nativeMapFrames.displayFrame()
                guidance = rideNavigation.carFrame(liveVideo: true, image: video.image)
                if video.recovering {
                    guidance.carNotice = "等待地图关键帧"
                    if video.image != nil { guidance.carImageCaption = "地图恢复中" }
                } else if localCarPlayActive && video.image == nil {
                    guidance.carNotice = "等待 CarPlay 画面"
                }
            } else {
                guidance = rideNavigation.carFrame(liveVideo: false, image: nil)
            }
        } else if displaysCruiseMap && showsNavigation && rideNavigation.destination == nil && s.isSimulated {
            guidance = .preview(mode: rideNavigation.mapMode, elapsed: s.tripDurationSec)
        }
        guidance.headingUp = rideNavigation.headingUp
        guidance.travelHeading = s.isSimulated && !rideNavigation.car ? s.headingDegrees : rideNavigation.travelHeading
        let renderer = self.renderer
        let samplesStatus = video && s.bleConnected && streamer.state == .streaming && uptime - lastStatusSampleAt >= 1
        drawing.async { [weak self, guidance, frameSlot] in
            defer { frameSlot.signal() }
            autoreleasepool {
                var buffer: CVPixelBuffer?
                var image: UIImage?
                var statusLuminance: Int?
                let capture: ((UIImage?) -> Void)? = wantsPreview ? { image = $0 } : nil
                let sample: ((Int) -> Void)? = samplesStatus ? { statusLuminance = $0 } : nil
                if video, let next = renderer.makePixelBuffer(),
                   renderer.render(snapshot: s, theme: theme, into: next, wallpaper: wallpaper, style: style,
                                   guidance: guidance, showsNavigation: showsNavigation, capturePreview: capture,
                                   captureStatusLuminance: sample, downloaded: downloaded) {
                    buffer = next
                } else if wantsPreview {
                    var previewSnapshot = s
                    if showsTireExample { previewSnapshot.stockVehicle.tires = .example }
                    image = renderer.renderPreviewImage(snapshot: previewSnapshot, theme: theme, wallpaper: wallpaper, style: style,
                                                        guidance: guidance, showsNavigation: showsNavigation, downloaded: downloaded)
                }
                let completed = (buffer, image, statusLuminance)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    guard self.theme == theme, self.previewEpoch == epoch else { return }
                    if let buffer = completed.0, self.streaming, !self.waitingForPower, self.udpSession == session {
                        self.streamer.submitFrame(buffer, timestampMs: Int64(uptime * 1000))
                        if let luminance = completed.2, self.streamer.state == .streaming {
                            self.lastStatusSampleAt = uptime
                            self.vehicle.observeDashboardStatus(luminance: luminance, at: uptime)
                        }
                    }
                    if let image = completed.1, self.previewOnScreen, !self.previewCovered,
                       !showsTireExample || self.canShowPreviewTireExample {
                        self.preview.frame = image
                    }
                }
            }
        }
    }

    func hasWallpaper(for target: ThemeWallpaperTarget) -> Bool {
        wallpapers.image(for: target) != nil
    }

    func importWallpaper(_ provider: NSItemProvider, for target: ThemeWallpaperTarget) {
        let request = UUID()
        pendingWallpapers[target] = request
        WallpaperPickerImport.load(provider) { [weak self] result in
            Task { @MainActor in
                guard let self, self.pendingWallpapers[target] == request else { return }
                self.pendingWallpapers[target] = nil
                do {
                    try self.wallpapers.save(result.get(), for: target)
                    if self.selectedWallpaperTheme == target.theme { self.renderPreviewNow() }
                } catch {
                    self.wallpaperError = "\(self.wallpaperThemeTitle(target)) · \(error.localizedDescription)"
                }
            }
        }
    }

    func resetWallpaper(for target: ThemeWallpaperTarget) {
        pendingWallpapers[target] = nil
        do {
            try wallpapers.reset(target)
            if selectedWallpaperTheme == target.theme { renderPreviewNow() }
        } catch {
            wallpaperError = "\(wallpaperThemeTitle(target)) · \(error.localizedDescription)"
        }
    }

    func renderPreviewNow() {
        previewEpoch &+= 1
        lastPreviewAt = 0
        requestFrame(preview: previewOnScreen && !previewCovered, video: false, at: ProcessInfo.processInfo.systemUptime)
    }
}

extension NinebotStreamer.State {
    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }
}
