import Foundation
import IOKit.hidsystem

// IOKit exports these symbols but ships no public declarations for them.
@_silgen_name("IOHIDEventSystemClientCreate")
private func hidClientCreate(_ allocator: CFAllocator?) -> IOHIDEventSystemClient?
@_silgen_name("IOHIDEventSystemClientSetMatching")
private func hidClientSetMatching(_ client: IOHIDEventSystemClient, _ matching: CFDictionary) -> Int32
@_silgen_name("IOHIDServiceClientCopyEvent")
private func hidServiceCopyEvent(_ service: IOHIDServiceClient, _ type: Int64, _ options: Int32, _ timestamp: Int64) -> CFTypeRef?
@_silgen_name("IOHIDEventGetFloatValue")
private func hidEventFloatValue(_ event: CFTypeRef, _ field: Int32) -> Double

struct Temperatures {
    var chipCelsius: Double?
    var batteryCelsius: Double?
    var driveCelsius: Double?

    var isEmpty: Bool { chipCelsius == nil && batteryCelsius == nil && driveCelsius == nil }
}

struct TemperatureScale {
    var range: ClosedRange<Double>

    static let chip = TemperatureScale(range: 20...110)
    static let battery = TemperatureScale(range: 10...50)
    static let drive = TemperatureScale(range: 20...75)

    func fraction(of celsius: Double) -> Double {
        min(max((celsius - range.lowerBound) / (range.upperBound - range.lowerBound), 0.03), 1)
    }
}

struct TemperatureThresholds {
    var warmAt: Double
    var hotAt: Double

    static let battery = TemperatureThresholds(warmAt: 40, hotAt: 45)
    static let drive = TemperatureThresholds(warmAt: 60, hotAt: 70)

    func level(for celsius: Double) -> Level {
        celsius >= hotAt ? .bad : (celsius >= warmAt ? .warn : .good)
    }
}

final class TemperatureSensors {
    private let client: IOHIDEventSystemClient?
    private let appleVendorUsagePage = 0xff00
    private let temperatureSensorUsage = 5
    private let temperatureEventType: Int64 = 15
    private let plausibleCelsius = 0.0...130.0

    init() {
        client = hidClientCreate(kCFAllocatorDefault)
        if let client {
            let matching = ["PrimaryUsagePage": appleVendorUsagePage, "PrimaryUsage": temperatureSensorUsage]
            _ = hidClientSetMatching(client, matching as CFDictionary)
        }
    }

    func read() -> Temperatures {
        guard let client, let sensors = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else {
            return Temperatures()
        }

        var chip: [Double] = [], battery: [Double] = [], drive: [Double] = []
        for sensor in sensors {
            guard let name = IOHIDServiceClientCopyProperty(sensor, "Product" as CFString) as? String,
                  let event = hidServiceCopyEvent(sensor, temperatureEventType, 0, 0) else { continue }
            let celsius = hidEventFloatValue(event, Int32(temperatureEventType << 16))
            guard plausibleCelsius.contains(celsius) else { continue }

            if name.contains("tdie") {
                chip.append(celsius)
            } else if name.contains("battery") {
                battery.append(celsius)
            } else if name.hasPrefix("NAND") {
                drive.append(celsius)
            }
        }
        return Temperatures(
            chipCelsius: chip.max(),
            batteryCelsius: battery.isEmpty ? nil : battery.reduce(0, +) / Double(battery.count),
            driveCelsius: drive.max()
        )
    }
}
