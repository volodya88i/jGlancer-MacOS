import Foundation

/// Opus packets into an Ogg file (RFC 7845): an OpusHead page, an OpusTags page, then the audio, about a second a
/// page. Core Audio encodes Opus but writes no Ogg, and no third-party code is allowed (D-133).
final class OggOpusWriter {
    private let handle: FileHandle
    private let serial = UInt32.random(in: 1 ... UInt32.max)
    private var sequence: UInt32 = 0
    private var pending: [Data] = []
    private var pendingSamples: Int64 = 0
    /// 48 kHz samples of every packet written so far, the encoder's delay included.
    private var samples: Int64 = 0

    static let packetsPerPage = 50

    /// - Parameters:
    ///   - preSkip: the encoder's delay in 48 kHz samples, which players drop at the start.
    ///   - inputRate: the source's sample rate (for information).
    init(url: URL, channels: Int, preSkip: Int, inputRate: Int, vendor: String, comments: [String]) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw ConvertError.failed }
        handle = try FileHandle(forWritingTo: url)
        var head = Data("OpusHead".utf8)
        head.append(1)
        head.append(UInt8(channels))
        Self.append(UInt16(preSkip), to: &head)
        Self.append(UInt32(inputRate), to: &head)
        Self.append(UInt16(0), to: &head) // output gain
        head.append(0) // mapping family 0: mono or stereo
        try writePage([head], granule: 0, flags: 0x02)
        var tags = Data("OpusTags".utf8)
        tags.append(VorbisComment.body(vendor: vendor, comments: comments))
        try writePage([tags], granule: 0, flags: 0)
    }

    /// One Opus packet of `frames` 48 kHz samples.
    func append(_ packet: Data, frames: Int) throws {
        pending.append(packet)
        pendingSamples += Int64(frames)
        if pending.count >= Self.packetsPerPage {
            samples += pendingSamples
            pendingSamples = 0
            try writePage(pending, granule: samples, flags: 0)
            pending = []
        }
    }

    /// The last page; `granule` (pre-skip plus the source's length at 48 kHz) trims the encoder's padding.
    func finish(granule: Int64) throws {
        samples += pendingSamples
        try writePage(pending, granule: min(granule, samples), flags: 0x04)
        try handle.close()
    }

    private func writePage(_ packets: [Data], granule: Int64, flags: UInt8) throws {
        var lacing: [UInt8] = []
        for packet in packets {
            lacing += Array(repeating: 255, count: packet.count / 255)
            lacing.append(UInt8(packet.count % 255))
        }
        precondition(lacing.count <= 255, "an Ogg page holds 255 segments")
        var page = Data("OggS".utf8)
        page.append(0)
        page.append(flags)
        Self.append(UInt64(bitPattern: granule), to: &page)
        Self.append(serial, to: &page)
        Self.append(sequence, to: &page)
        Self.append(UInt32(0), to: &page) // CRC, filled below
        page.append(UInt8(lacing.count))
        page.append(contentsOf: lacing)
        for packet in packets {
            page.append(packet)
        }
        let crc = OggCRC.checksum(page)
        page.replaceSubrange(22 ..< 26, with: withUnsafeBytes(of: crc.littleEndian) { Data($0) })
        try handle.write(contentsOf: page)
        sequence += 1
    }

    private static func append(_ value: some FixedWidthInteger, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
}

/// Ogg's CRC-32: polynomial 0x04C11DB7, not reflected, starting at 0.
enum OggCRC {
    private static let table: [UInt32] = (0 ..< 256).map { index in
        var value = UInt32(index) << 24
        for _ in 0 ..< 8 {
            value = value & 0x8000_0000 != 0 ? value << 1 ^ 0x04C1_1DB7 : value << 1
        }
        return value
    }

    static func checksum(_ data: Data) -> UInt32 {
        data.reduce(UInt32(0)) { crc, byte in crc << 8 ^ table[Int(crc >> 24 ^ UInt32(byte))] }
    }
}
