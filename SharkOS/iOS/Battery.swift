// SPDX-License-Identifier: GPL-3.0-or-later
import CoreBluetooth
import Combine

/// Explicit opt-in. Standard Battery Service only, no vendor commands.
final class Battery: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var status = "仅测试标准蓝牙电量服务，读数可能来自配件"
    @Published var devices: [CBPeripheral] = []
    @Published var value: Int?
    private var manager: CBCentralManager?
    private var selected: CBPeripheral?
    private var timeout: Timer?
    private let service = CBUUID(string: "180F")
    private let level = CBUUID(string: "2A19")

    func scan() {
        stop()
        devices = []
        if let manager { centralManagerDidUpdateState(manager) }
        else { manager = CBCentralManager(delegate: self, queue: nil) }
    }

    func stop() {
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
        status = "正在查找公开标准电量服务的设备…"
        central.scanForPeripherals(withServices: [service])
        timeout = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.manager?.stopScan()
            self.status = self.devices.isEmpty ? "未发现标准电量服务，车辆可能使用专有协议" : "请选择自己的设备"
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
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
            self?.status = "蓝牙读取超时"
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        if selected === peripheral { peripheral.discoverServices([service]) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard selected === peripheral, let s = peripheral.services?.first(where: { $0.uuid == service }) else { return }
        peripheral.discoverCharacteristics([level], for: s)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard selected === peripheral, let c = service.characteristics?.first(where: { $0.uuid == level && $0.properties.contains(.read) }) else { return }
        peripheral.readValue(for: c)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard selected === peripheral, error == nil, characteristic.uuid == level,
              let n = characteristic.value?.first, n <= 100 else { return }
        stop()
        value = Int(n)
        status = "\(peripheral.name ?? "设备") · \(n)%（单次读取，未验证是否为动力电池）"
    }
}
