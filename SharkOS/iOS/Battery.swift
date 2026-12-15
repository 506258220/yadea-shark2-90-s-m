// SPDX-License-Identifier: GPL-3.0-or-later
import CoreBluetooth
import Combine

/// Only read or subscribe to status data exposed by the selected device.
final class Battery: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var status = "可选雅迪状态通知或标准电量。标准读数可能来自配件。"
    @Published var devices: [CBPeripheral] = []
    @Published var value: Int?
    private var manager: CBCentralManager?
    private var selected: CBPeripheral?
    var active: Bool { selected != nil || scanning }
    private var timeout: Timer?
    private let service = CBUUID(string: "180F")
    private let level = CBUUID(string: "2A19")
    private let services = [YadeaVehicleBLEUUID.statusServiceV1, YadeaVehicleBLEUUID.statusServiceLegacy,
                            YadeaVehicleBLEUUID.mainService].map { CBUUID(string:$0) }
    private let notifications = [YadeaVehicleBLEUUID.statusNotifyV1, YadeaVehicleBLEUUID.statusNotifyLegacy,
                                 YadeaVehicleBLEUUID.mainChar].map { CBUUID(string:$0) }
    private var frames: [CBUUID:YadeaBLEFrameAssembler] = [:]
    private var vehicle = false
    private var scanning = false

    func scan(vehicle: Bool) {
        stop()
        self.vehicle = vehicle
        scanning = true
        devices = []
        if let manager { centralManagerDidUpdateState(manager) }
        else { manager = CBCentralManager(delegate: self, queue: nil) }
    }

    func stop() {
        scanning = false
        frames.removeAll()
        timeout?.invalidate()
        manager?.stopScan()
        if let selected { manager?.cancelPeripheralConnection(selected) }
        selected = nil
        value = nil
        devices = []
        status = "蓝牙测试已停止"
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            stop()
            status = "请开启蓝牙并允许访问"
            return
        }
        guard scanning else { return }
        status = vehicle ? "请选择自己的雅迪车辆" : "正在查找标准电量服务…"
        central.scanForPeripherals(withServices: vehicle ? nil : [service])
        timeout = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.manager?.stopScan()
            self.scanning = false
            self.status = self.devices.isEmpty ? "未发现设备，请确认蓝牙已打开" : "请选择自己的设备"
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard scanning else { return }
        if vehicle && peripheral.name == nil {
            let ids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
            guard ids.contains(where:services.contains) else { return }
        }
        if !devices.contains(peripheral) { devices.append(peripheral) }
    }

    func read(_ device: CBPeripheral) {
        stop()
        selected = device
        status = "读取中…"
        device.delegate = self
        manager?.connect(device)
        timeout = Timer.scheduledTimer(withTimeInterval: 12, repeats: false) { [weak self] _ in
            self?.stop()
            guard let self else { return }
            self.status = self.vehicle ? "未收到雅迪电量通知，可能需要厂商授权或设备不兼容" : "蓝牙读取超时"
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        if selected === peripheral { peripheral.discoverServices(vehicle ? services : [service]) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard selected === peripheral else { return }
        for s in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(vehicle ? notifications : [level], for:s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard selected === peripheral else { return }
        for c in service.characteristics ?? [] {
            if vehicle && notifications.contains(c.uuid) && !c.properties.intersection([.notify,.indicate]).isEmpty {
                frames[c.uuid] = YadeaBLEFrameAssembler()
                peripheral.setNotifyValue(true, for:c)
            } else if !vehicle && c.uuid == level && c.properties.contains(.read) {
                peripheral.readValue(for:c)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard selected === peripheral, error == nil else { return }
        if vehicle {
            guard let data = characteristic.value, let parser = frames[characteristic.uuid] else { return }
            for frame in parser.feed(data) {
                guard let sample = YadeaTtpParser.parse(frame),
                      let level = sample.socPercent ?? sample.primarySOCPercent, (0...100).contains(level) else { continue }
                value = Int(level.rounded())
                status = "雅迪状态通知 · \(Int(level.rounded()))%（请与仪表核对）"
                timeout?.invalidate()
                timeout = Timer.scheduledTimer(withTimeInterval:30,repeats:false) { [weak self] _ in
                    self?.value = nil
                    self?.status = "车辆通知已过期，等候更新"
                }
            }
            return
        }
        guard characteristic.uuid == level,
              let n = characteristic.value?.first, n <= 100 else { return }
        stop()
        value = Int(n)
        status = "\(peripheral.name ?? "设备") · \(n)%（单次读取，未验证是否为动力电池）"
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard selected === peripheral else { return }
        stop()
        status = "设备已断开"
    }
}
