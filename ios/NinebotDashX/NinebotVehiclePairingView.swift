import SwiftUI
import UIKit

struct NinebotVehiclePairingView: View {
    @ObservedObject var connection: NinebotVehicleConnection
    let locked: Bool
    @ViewState private var vehicleToForget: NinebotVehicle?
    @ViewState private var confirmsRemoval = false
    @ViewState private var copiedLogs = false
    @ViewState private var selectedConnectedID: UUID?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section {
                if connection.readyForButtonPress {
                    Label(connection.status, systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(.green)
                } else {
                    Text(connection.status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                vehicleRow(CWL("不自动连接"), selected: connection.garage.selected == nil) {
                    connection.selectVehicle(nil)
                }
                ForEach(connection.garage.vehicles) { vehicle in
                    vehicleRow(vehicle.name, selected: vehicle.id == connection.garage.selected?.id) {
                        connection.selectVehicle(vehicle.id)
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        Button(CWL("删除"), role: .destructive) {
                            vehicleToForget = vehicle
                            confirmsRemoval = true
                        }
                    }
                }
                if !locked, connection.canQuickRePair {
                    Button(CWL("一键重新配对（按 P 键）")) {
                        connection.rePairSelectedVehicle()
                    }
                }
            } header: {
                Text(CWL("已配对车辆"))
            } footer: {
                if locked {
                    Text(CWL("停止投屏后可添加或更换车辆。"))
                } else if connection.garage.selected != nil {
                    Text(CWL("切回九号出行连过蓝牙导致认证失败时，直接点「一键重新配对（按 P 键）」即可，无需删除重扫。"))
                }
            }
            .disabled(locked || !connection.canChooseVehicle)

            if !locked, connection.canScan {
                connectedSection
            }

            if !locked {
                Section {
                    if connection.canBeginPairing {
                        Button(CWL("建立本机配对")) { connection.beginPairing() }
                    }
                    if connection.canClearStaleKey {
                        Button(CWL("清除残留配对密钥并重配"), role: .destructive) {
                            connection.clearStaleKey()
                        }
                    }
                    if connection.isPairing {
                        Button(connection.isScanning ? CWL("停止扫描") : CWL("取消配对")) { connection.cancelPairing() }
                    } else {
                        Button(CWL("扫描附近车辆")) { connection.startScan() }
                            .disabled(!connection.canScan)
                    }
                    if connection.canScan, connection.verifyingConnectedID == nil {
                        let listedIDs = Set((connection.connectedDevices ?? []).map(\.id))
                        ForEach(connection.devices.filter { !listedIDs.contains($0.id) }) { device in
                            Button {
                                connection.connectForPairing(device)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(device.name)
                                    Text(device.detail)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .disabled(!device.isConnectable)
                        }
                    }
                } header: {
                    Text(CWL("添加车辆"))
                } footer: {
                    Text(CWL("通电后扫描并选择自己的车辆。发起配对后请等待约 5–8 秒，待提示「车机已就绪」并震动后再短按车上的 P 键。"))
                }
            }

            if !connection.debugLogs.isEmpty {
                Section {
                    Button(copiedLogs ? CWL("已复制蓝牙日志") : CWL("复制蓝牙日志")) {
                        UIPasteboard.general.string = connection.debugLogs.joined(separator: "\n")
                        copiedLogs = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedLogs = false }
                    }
                    Text(connection.debugLogs.suffix(12).joined(separator: "\n"))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } header: {
                    Text(CWL("蓝牙诊断日志"))
                }
            }
        }
        .onAppear { if !locked { connection.showConnectedDevices() } }
        .onChange(of: locked) { isLocked in
            if isLocked { connection.hideConnectedDevices() } else { connection.showConnectedDevices() }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active, !locked { connection.refreshConnectedDevices() }
        }
        .onChange(of: connection.canScan) { available in
            if available, !locked { connection.refreshConnectedDevices() }
        }
        .onChange(of: connection.connectedDevices) { devices in
            if let id = selectedConnectedID, devices?.contains(where: { $0.id == id }) != true {
                selectedConnectedID = nil
            }
        }
        .onDisappear {
            connection.hideConnectedDevices()
            if !locked { connection.cancelPairing() }
        }
        .confirmationDialog(CWL("删除本机配对记录？"), isPresented: $confirmsRemoval, titleVisibility: .visible,
                            presenting: vehicleToForget) { vehicle in
            Button(CWL("删除 {1}", [vehicle.name]), role: .destructive) { connection.forgetVehicle(vehicle.id) }
        }
    }

    private var connectedSection: some View {
        Section {
            if let devices = connection.connectedDevices {
                if devices.isEmpty {
                    Text("没有找到已连接的兼容蓝牙设备。").foregroundStyle(.secondary)
                }
                ForEach(devices) { device in
                    Button {
                        selectedConnectedID = device.id
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(device.name).foregroundStyle(.primary)
                                Text("设备标识末六位 " + String(device.id.uuidString.suffix(6)))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if selectedConnectedID == device.id {
                                Image(systemName: "checkmark").accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(selectedConnectedID == device.id ? .isSelected : [])
                }
                if let id = selectedConnectedID, devices.contains(where: { $0.id == id }) {
                    let saved = connection.garage.vehicles.contains { $0.id == id }
                    Button(saved ? "使用这辆已配对车辆" : "继续配对所选车辆") {
                        connection.useConnectedDevice(id)
                    }
                }
            }
            Button("刷新已连接设备") { connection.refreshConnectedDevices() }
        } header: {
            Text("手机已连接的蓝牙设备")
        } footer: {
            Text("选择自己的车。首次配对会核对九号车辆广播，请按 App 提示短按车上的 P 键。")
        }
        .disabled(connection.verifyingConnectedID != nil)
    }

    private func vehicleRow(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
