import Darwin
import Foundation
import IOKit

struct FanReading: Identifiable, Sendable {
    let id: Int
    let rpm: Double
}

struct SystemReading: Identifiable, Sendable {
    let time: Date
    let cpu: Double?
    let gpu: Double?
    let memoryUsed: UInt64?
    let memoryTotal: UInt64
    let cpuTemperature: Double?
    let gpuTemperature: Double?
    let fans: [FanReading]
    let thermalState: ProcessInfo.ThermalState

    var id: Date { time }

    var memoryPercent: Double? {
        guard memoryTotal > 0, let memoryUsed else { return nil }
        return Double(memoryUsed) / Double(memoryTotal) * 100
    }
}

actor SystemSampler {
    private let host = mach_host_self()
    private let totalMemory = ProcessInfo.processInfo.physicalMemory
    private lazy var sensors = SMCSensors()
    private var previousTicks: host_cpu_load_info?

    deinit { mach_port_deallocate(mach_task_self_, host) }

    func resetCPU() { previousTicks = nil }

    func read() -> SystemReading {
        let (cpuTemperature, gpuTemperature, fans) = sensors?.read() ?? (nil, nil, [])
        return SystemReading(time: Date(), cpu: cpuLoad(), gpu: gpuLoad(),
                             memoryUsed: usedMemory(), memoryTotal: totalMemory,
                             cpuTemperature: cpuTemperature, gpuTemperature: gpuTemperature,
                             fans: fans, thermalState: ProcessInfo.processInfo.thermalState)
    }

    private func cpuLoad() -> Double? {
        var load = host_cpu_load_info()
        let capacity = MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let status = withUnsafeMutablePointer(to: &load) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        defer { previousTicks = load }
        guard let previousTicks else { return nil }

        let current = load.cpu_ticks
        let previous = previousTicks.cpu_ticks
        let busy = UInt64(current.0 &- previous.0) + UInt64(current.1 &- previous.1)
            + UInt64(current.3 &- previous.3)
        let total = busy + UInt64(current.2 &- previous.2)
        return total > 0 ? Double(busy) / Double(total) * 100 : nil
    }

    private func usedMemory() -> UInt64? {
        var vm = vm_statistics64()
        let capacity = MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let status = withUnsafeMutablePointer(to: &vm) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        // App memory, wired memory and compressed memory, excluding reclaimable file caches.
        let app = max(0, Int64(vm.internal_page_count) - Int64(vm.purgeable_count))
        let pages = UInt64(app) + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)
        return min(totalMemory, pages * UInt64(vm_kernel_page_size))
    }

    private func gpuLoad() -> Double? {
        var iterator: io_iterator_t = 0
        guard let services = IOServiceMatching("IOAccelerator"),
              IOServiceGetMatchingServices(kIOMainPortDefault, services, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var result: Double?
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { return result }
            defer { IOObjectRelease(service) }
            guard let values = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString,
                                                               kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
                  let utilization = (values["Device Utilization %"] ?? values["GPU Activity(%)"]) as? NSNumber,
                  (0...100).contains(utilization.doubleValue) else { continue }
            result = max(result ?? 0, utilization.doubleValue)
        }
    }
}

private final class SMCSensors {
    private struct Sensor {
        let key: UInt32
        let length: UInt32
        let type: String
    }

    private enum Command: UInt8 {
        case read = 5, indexedKey = 8, info = 9
    }

    private let connection: io_connect_t
    private let cpu: [Sensor]
    private let gpu: [Sensor]
    private let fans: [Int: Sensor]

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var conn: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &conn) == KERN_SUCCESS else { return nil }
        connection = conn

        var cpu: [Sensor] = []
        var gpu: [Sensor] = []
        for key in Self.temperatureKeys(conn) {
            guard let sensor = Self.info(conn, key: key) else { continue }
            let prefix = Self.name(key).prefix(2)
            if prefix == "Tg" { gpu.append(sensor) }
            else { cpu.append(sensor) }
        }
        self.cpu = cpu
        self.gpu = gpu

        var fans: [Int: Sensor] = [:]
        for index in 0..<8 {
            guard let sensor = Self.info(conn, key: Self.code("F\(index)Ac")) else { continue }
            fans[index + 1] = sensor
        }
        self.fans = fans
    }

    deinit { IOServiceClose(connection) }

    func read() -> (cpu: Double?, gpu: Double?, fans: [FanReading]) {
        let speeds = fans.keys.sorted().compactMap { id -> FanReading? in
            guard let sensor = fans[id], let rpm = value(sensor), (0...15_000).contains(rpm) else { return nil }
            return FanReading(id: id, rpm: rpm)
        }
        return (temperature(cpu), temperature(gpu), speeds)
    }

    private func temperature(_ sensors: [Sensor]) -> Double? {
        let values = sensors.compactMap(value).filter { (10...125).contains($0) }
        // Some unsupported SMC temperature channels return a constant 40 °C.
        return values.filter { $0 != 40 }.max() ?? values.max()
    }

    private func value(_ sensor: Sensor) -> Double? {
        guard let response = Self.call(connection, .read, key: sensor.key, length: sensor.length) else { return nil }
        switch (sensor.type, sensor.length) {
        case ("flt ", 4):
            return Double(Float(bitPattern: Self.word(response, at: 48)))
        case ("sp78", 2):
            let bits = UInt16(response[48]) << 8 | UInt16(response[49])
            return Double(Int16(bitPattern: bits)) / 256
        case ("fpe2", 2):
            return Double(UInt16(response[48]) << 8 | UInt16(response[49])) / 4
        default:
            return nil
        }
    }

    private static func temperatureKeys(_ conn: io_connect_t) -> [UInt32] {
        guard let keyCount = info(conn, key: code("#KEY")), keyCount.length == 4,
              let response = call(conn, .read, key: keyCount.key, length: keyCount.length) else { return [] }
        let count = UInt32(bigEndian: word(response, at: 48))
        guard (1...8192).contains(count) else { return [] }
        return (0..<count).compactMap { index in
            guard let row = call(conn, .indexedKey, index: index) else { return nil }
            let key = word(row, at: 0)
            return ["Tp", "Te", "Tg"].contains(name(key).prefix(2)) ? key : nil
        }
    }

    private static func info(_ conn: io_connect_t, key: UInt32) -> Sensor? {
        guard let response = call(conn, .info, key: key) else { return nil }
        let length = word(response, at: 28)
        guard (1...32).contains(length) else { return nil }
        return Sensor(key: key, length: length, type: name(word(response, at: 32)))
    }

    // AppleSMC's C layout uses 80 bytes, with the operation at byte 42. Only read operations are exposed.
    private static func call(_ conn: io_connect_t, _ command: Command,
                             key: UInt32 = 0, length: UInt32 = 0, index: UInt32 = 0) -> [UInt8]? {
        var input = [UInt8](repeating: 0, count: 80)
        input.withUnsafeMutableBytes { bytes in
            bytes.storeBytes(of: key, toByteOffset: 0, as: UInt32.self)
            bytes.storeBytes(of: length, toByteOffset: 28, as: UInt32.self)
            bytes[42] = command.rawValue
            bytes.storeBytes(of: index, toByteOffset: 44, as: UInt32.self)
        }
        var output = [UInt8](repeating: 0, count: input.count)
        var size = output.count
        let result = input.withUnsafeBytes { request in
            output.withUnsafeMutableBytes { response in
                IOConnectCallStructMethod(conn, 2, request.baseAddress, request.count, response.baseAddress, &size)
            }
        }
        return result == KERN_SUCCESS && size == input.count && output[40] == 0 ? output : nil
    }

    private static func word(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
    }

    private static func code(_ name: String) -> UInt32 {
        name.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private static func name(_ code: UInt32) -> String {
        withUnsafeBytes(of: code.bigEndian) { String(decoding: $0, as: UTF8.self) }
    }
}
