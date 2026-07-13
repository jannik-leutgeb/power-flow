import Foundation
import IOKit

/// Granular power rails read via SMC, used where the IORegistry is not sufficient.
struct SMCPowerReadings: Sendable {
    /// PSTR — total system power (W).
    var systemTotalW: Double?
    /// PDTR — DC-in (adapter) power delivery rate (W).
    var dcInW: Double?
    /// PPBR — battery power (W).
    var batteryW: Double?
}

/// Read-only client for the AppleSMC user client. This type never writes to the SMC.
/// Requires a non-sandboxed process (see PowerFlow.entitlements).
final class SMCReader {

    // MARK: - AppleSMC ABI (must match the kernel's 80-byte SMCParamStruct)

    private struct SMCVersion {
        var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0
        var release: UInt16 = 0
    }

    private struct SMCPLimitData {
        var version: UInt16 = 0, length: UInt16 = 0
        var cpuPLimit: UInt32 = 0, gpuPLimit: UInt32 = 0, memPLimit: UInt32 = 0
    }

    private struct SMCKeyInfoData {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
        // C tail-pads this struct to 12 bytes; Swift does not — pad explicitly
        // so `result` lands at offset 40 as the kernel expects.
        var padding0: UInt8 = 0
        var padding1: UInt8 = 0
        var padding2: UInt8 = 0
    }

    private struct SMCParamStruct {
        var key: UInt32 = 0
        var vers = SMCVersion()
        var pLimitData = SMCPLimitData()
        var keyInfo = SMCKeyInfoData()
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) =
                   (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    }

    private enum Command: UInt8 {
        case readKey = 5
        case getKeyInfo = 9
    }

    /// kSMCHandleYPCEvent — the single struct-method selector AppleSMC exposes.
    private static let kernelIndex: UInt32 = 2

    private var connection: io_connect_t = 0
    private var keyInfoCache: [UInt32: SMCKeyInfoData] = [:]

    init?() {
        guard MemoryLayout<SMCParamStruct>.stride == 80 else {
            assertionFailure("SMCParamStruct ABI mismatch: \(MemoryLayout<SMCParamStruct>.stride) bytes")
            return nil
        }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess,
              connection != 0
        else { return nil }
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    func readPower() -> SMCPowerReadings {
        SMCPowerReadings(
            systemTotalW: readValue("PSTR"),
            dcInW: readValue("PDTR"),
            batteryW: readValue("PPBR")
        )
    }

    /// Reads a numeric SMC key ("flt ", "ioft", "sp78", "ui8/16/32"); nil if absent.
    func readValue(_ name: String) -> Double? {
        guard name.utf8.count == 4 else { return nil }
        let key = Self.fourCC(name)
        guard let info = keyInfo(for: key), info.dataSize > 0, info.dataSize <= 32 else { return nil }

        var input = SMCParamStruct()
        input.key = key
        input.keyInfo.dataSize = info.dataSize
        input.data8 = Command.readKey.rawValue
        guard let output = call(&input) else { return nil }

        let bytes = withUnsafeBytes(of: output.bytes) { Array($0.prefix(Int(info.dataSize))) }
        return Self.decode(bytes: bytes, type: info.dataType)
    }

    // MARK: - Plumbing

    private func call(_ input: inout SMCParamStruct) -> SMCParamStruct? {
        var output = SMCParamStruct()
        var outputSize = MemoryLayout<SMCParamStruct>.stride
        let status = IOConnectCallStructMethod(
            connection, Self.kernelIndex,
            &input, MemoryLayout<SMCParamStruct>.stride,
            &output, &outputSize
        )
        guard status == kIOReturnSuccess, output.result == 0 else { return nil }
        return output
    }

    /// Exposed for tests — the user-client ABI depends on this exact size (80 bytes).
    static var paramStructStride: Int { MemoryLayout<SMCParamStruct>.stride }

    private func keyInfo(for key: UInt32) -> SMCKeyInfoData? {
        if let cached = keyInfoCache[key] { return cached }
        var input = SMCParamStruct()
        input.key = key
        input.data8 = Command.getKeyInfo.rawValue
        guard let output = call(&input) else { return nil }
        keyInfoCache[key] = output.keyInfo
        return output.keyInfo
    }

    static func decode(bytes: [UInt8], type: UInt32) -> Double? {
        switch typeString(type) {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let raw = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            let value = Double(Float(bitPattern: raw))
            return value.isFinite ? value : nil
        case "ioft":   // 48.16 fixed point, little endian
            guard bytes.count >= 8 else { return nil }
            var raw: UInt64 = 0
            for (index, byte) in bytes.prefix(8).enumerated() { raw |= UInt64(byte) << (8 * index) }
            return Double(raw) / 65536
        case "sp78":   // signed fixed point 7.8, big endian
            guard bytes.count >= 2 else { return nil }
            let raw = Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
            return Double(raw) / 256
        case "ui8 ":
            return bytes.first.map(Double.init)
        case "ui16":
            guard bytes.count >= 2 else { return nil }
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
        case "ui32":
            guard bytes.count >= 4 else { return nil }
            let raw = UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3])
            return Double(raw)
        default:
            return nil
        }
    }

    static func fourCC(_ name: String) -> UInt32 {
        name.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }

    static func typeString(_ type: UInt32) -> String {
        let scalars = [24, 16, 8, 0].compactMap { Unicode.Scalar(UInt8(truncatingIfNeeded: type >> $0)) as Unicode.Scalar? }
        return String(String.UnicodeScalarView(scalars))
    }
}
