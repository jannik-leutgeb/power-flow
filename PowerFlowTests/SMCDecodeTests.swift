import Foundation
import Testing
@testable import PowerFlow

@Suite("SMCReader — ABI & Decoder")
struct SMCDecodeTests {
    @Test("SMCParamStruct hat exakt die 80 Kernel-ABI-Bytes")
    func paramStructSize() {
        #expect(SMCReader.paramStructStride == 80)
    }

    @Test("FourCC-Roundtrip")
    func fourCCRoundtrip() {
        #expect(SMCReader.fourCC("PSTR") == 0x5053_5452)
        #expect(SMCReader.typeString(SMCReader.fourCC("PSTR")) == "PSTR")
        #expect(SMCReader.typeString(SMCReader.fourCC("flt ")) == "flt ")
    }

    @Test("flt: Little-Endian-Float")
    func decodeFloat() {
        let value = Float(13.203125)
        let bits = value.bitPattern
        let bytes: [UInt8] = [
            UInt8(bits & 0xFF), UInt8((bits >> 8) & 0xFF),
            UInt8((bits >> 16) & 0xFF), UInt8((bits >> 24) & 0xFF),
        ]
        let decoded = SMCReader.decode(bytes: bytes, type: SMCReader.fourCC("flt "))
        #expect(near(decoded ?? -1, 13.203125, 1e-6))
    }

    @Test("flt: NaN/Inf → nil")
    func decodeNonFinite() {
        let bits = Float.nan.bitPattern
        let bytes: [UInt8] = [
            UInt8(bits & 0xFF), UInt8((bits >> 8) & 0xFF),
            UInt8((bits >> 16) & 0xFF), UInt8((bits >> 24) & 0xFF),
        ]
        #expect(SMCReader.decode(bytes: bytes, type: SMCReader.fourCC("flt ")) == nil)
    }

    @Test("sp78: signierter 7.8-Festkommawert, Big Endian")
    func decodeSp78() {
        #expect(SMCReader.decode(bytes: [0x1E, 0x80], type: SMCReader.fourCC("sp78")) == 30.5)
        #expect(SMCReader.decode(bytes: [0xFF, 0x00], type: SMCReader.fourCC("sp78")) == -1.0)
    }

    @Test("ui8/ui16/ui32: vorzeichenlose Big-Endian-Integer")
    func decodeUnsigned() {
        #expect(SMCReader.decode(bytes: [42], type: SMCReader.fourCC("ui8 ")) == 42)
        #expect(SMCReader.decode(bytes: [0x01, 0x02], type: SMCReader.fourCC("ui16")) == 258)
        #expect(SMCReader.decode(bytes: [0x00, 0x01, 0x00, 0x00], type: SMCReader.fourCC("ui32")) == 65536)
    }

    @Test("ioft: 48.16-Festkomma, Little Endian")
    func decodeIoft() {
        // 2.5 * 65536 = 163840 = 0x28000 → LE: 00 80 02 00 …
        let bytes: [UInt8] = [0x00, 0x80, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00]
        #expect(SMCReader.decode(bytes: bytes, type: SMCReader.fourCC("ioft")) == 2.5)
    }

    @Test("Zu kurze Daten und unbekannte Typen → nil")
    func decodeInvalid() {
        #expect(SMCReader.decode(bytes: [0x00, 0x01], type: SMCReader.fourCC("flt ")) == nil)
        #expect(SMCReader.decode(bytes: [0x01], type: SMCReader.fourCC("sp78")) == nil)
        #expect(SMCReader.decode(bytes: [1, 2, 3, 4], type: SMCReader.fourCC("abcd")) == nil)
        #expect(SMCReader.decode(bytes: [], type: SMCReader.fourCC("ui8 ")) == nil)
    }
}
