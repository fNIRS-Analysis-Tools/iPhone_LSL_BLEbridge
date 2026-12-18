import Combine
import CoreBluetooth
import Foundation

@MainActor
final class MarkerPeripheral: NSObject, ObservableObject, CBPeripheralManagerDelegate {
    private let serviceID = CBUUID(string: "AF86515B-646A-428A-8C59-146906D6F534")
    private let markerID = CBUUID(string: "F3370ED1-769A-4E08-9559-852160F6C0AE")
    private var manager: CBPeripheralManager!
    private var marker: CBMutableCharacteristic?
    private var subscribers: [UUID: CBCentral] = [:]
    private var sequence: UInt8 = 0
    private var pendingFrames: [Data] = []
    private var nextFrame = 0
    private var pendingMessage = ""
    private var completion: ((Bool) -> Void)?
    private var isActive = true

    @Published private(set) var status = "Starting Bluetooth..."
    @Published private(set) var hasError = false
    @Published private(set) var lastResult = "Waiting for the laptop bridge."
    @Published private(set) var isSending = false
    var hasSubscriber: Bool { subscribers.count == 1 }

    override init() {
        super.init()
        manager = CBPeripheralManager(delegate: self, queue: nil)
    }

    func sendMarker(_ message: String, completion: ((Bool) -> Void)? = nil) {
        guard !isSending, marker != nil, subscribers.count == 1, let central = subscribers.values.first else {
            lastResult = "Exactly one bridge must be subscribed; marker not sent."
            completion?(false)
            return
        }
        guard let frames = MarkerFrames.encode(message, sequence: sequence, maximumLength: central.maximumUpdateValueLength) else {
            lastResult = "Enter a nonempty message of at most \(maximumMarkerBytes) UTF-8 bytes."
            completion?(false)
            return
        }
        sequence &+= 1
        pendingFrames = frames
        pendingMessage = message
        nextFrame = 0
        self.completion = completion
        isSending = true
        lastResult = "Sending marker..."
        sendPendingFrames()
    }

    private func sendPendingFrames() {
        guard isSending, let marker, subscribers.count == 1, let central = subscribers.values.first else { return }
        while nextFrame < pendingFrames.count {
            guard manager.updateValue(pendingFrames[nextFrame], for: marker, onSubscribedCentrals: [central]) else { return }
            nextFrame += 1
        }
        finishSending(success: true)
    }

    private func finishSending(success: Bool) {
        guard isSending else { return }
        lastResult = success
            ? "Sent to Bluetooth: \(pendingMessage). Confirm receipt on the laptop."
            : "Connection lost before the marker was sent. Try again."
        pendingFrames = []
        isSending = false
        let callback = completion
        completion = nil
        callback?(success)
    }

    func stop() {
        isActive = false
        finishSending(success: false)
        manager.stopAdvertising()
        manager.removeAllServices()
        subscribers.removeAll()
        marker = nil
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        guard isActive else { return }
        finishSending(success: false)
        subscribers.removeAll()
        marker = nil
        hasError = false
        switch peripheral.state {
        case .poweredOn:
            let characteristic = CBMutableCharacteristic(
                type: markerID, properties: [.notify], value: nil, permissions: []
            )
            let service = CBMutableService(type: serviceID, primary: true)
            service.characteristics = [characteristic]
            marker = characteristic
            status = "Starting Bluetooth service..."
            peripheral.removeAllServices()
            peripheral.add(service)
        case .poweredOff:
            hasError = true
            status = "Bluetooth is off. Turn it on in Settings."
        case .unauthorized:
            hasError = true
            status = "Bluetooth permission denied. Enable it in Settings."
        case .unsupported:
            hasError = true
            status = "Bluetooth Low Energy is not supported on this device."
        case .resetting, .unknown:
            status = "Waiting for Bluetooth..."
        @unknown default:
            hasError = true
            status = "Bluetooth is unavailable."
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard isActive else { return }
        if let error {
            hasError = true
            status = "Could not publish Bluetooth service: \(error.localizedDescription)"
            return
        }
        peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [serviceID]])
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        guard isActive else { return }
        if let error {
            hasError = true
            status = "Could not advertise Bluetooth service: \(error.localizedDescription)"
        } else if subscribers.isEmpty {
            hasError = false
            status = "Advertising. Start the bridge on your Mac."
        }
    }

    func peripheralManager(
        _ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic
    ) {
        guard isActive else { return }
        guard characteristic.uuid == markerID else { return }
        subscribers[central.identifier] = central
        if subscribers.count > 1 { finishSending(success: false) }
        hasError = false
        status = subscribers.count == 1
            ? "Bridge subscribed. Ready to send."
            : "Multiple bridges subscribed. Leave only one connected."
    }

    func peripheralManager(
        _ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic
    ) {
        guard isActive else { return }
        guard characteristic.uuid == markerID else { return }
        finishSending(success: false)
        subscribers.removeValue(forKey: central.identifier)
        if subscribers.isEmpty {
            status = "Bridge disconnected. Waiting for reconnection."
        } else if subscribers.count == 1 {
            status = "Bridge subscribed. Ready to send."
        }

    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        sendPendingFrames()
    }
}
