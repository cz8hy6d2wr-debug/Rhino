import Foundation

public struct Whoop5OpticalBlockConfig: Equatable, Codable, Sendable {

    public let sampleCount: Int

    public let sourceA: UInt8

    public let driveA: UInt16

    public let sourceB: UInt8

    public let driveB: UInt16

    public let detectorASelect: UInt8

    public let rangeA: UInt32

    public let offsetA: Int16

    public let detectorBSelect: UInt8

    public let rangeB: UInt32

    public let offsetB: Int16

    public init(sampleCount: Int, sourceA: UInt8, driveA: UInt16, sourceB: UInt8, driveB: UInt16,
                detectorASelect: UInt8, rangeA: UInt32, offsetA: Int16,
                detectorBSelect: UInt8, rangeB: UInt32, offsetB: Int16) {
        self.sampleCount = sampleCount
        self.sourceA = sourceA
        self.driveA = driveA
        self.sourceB = sourceB
        self.driveB = driveB
        self.detectorASelect = detectorASelect
        self.rangeA = rangeA
        self.offsetA = offsetA
        self.detectorBSelect = detectorBSelect
        self.rangeB = rangeB
        self.offsetB = offsetB
    }
}

public struct RawOpticalChannel: Equatable, Codable, Sendable {

    public let metadata: [UInt8]

    public let samples: [Int32]

    public init(metadata: [UInt8], samples: [Int32]) {
        self.metadata = metadata
        self.samples = samples
    }
}

public struct Whoop5OpticalBlock: Equatable, Codable, Sendable {
    public let index: Int
    public let sampleCount: Int

    public let sharedMetadata: [UInt8]

    public let channels: [RawOpticalChannel]

    public let reserved: UInt8

    public let config: Whoop5OpticalBlockConfig

    public init(index: Int, sampleCount: Int, sharedMetadata: [UInt8],
                channels: [RawOpticalChannel], reserved: UInt8,
                config: Whoop5OpticalBlockConfig) {
        self.index = index
        self.sampleCount = sampleCount
        self.sharedMetadata = sharedMetadata
        self.channels = channels
        self.reserved = reserved
        self.config = config
    }

    public var rawHeader: [UInt8] {
        [UInt8(sampleCount)] + sharedMetadata + channels.flatMap(\.metadata)
    }

    public var readingsA: [Int32] { channels.first?.samples ?? [] }

    public var readingsB: [Int32] { channels.count > 1 ? channels[1].samples : [] }
}

public struct Whoop5OpticalFrame: Equatable, Codable, Sendable {

    public let recordIndex: Int

    public let baseTs: Int
    public let blocks: [Whoop5OpticalBlock]

    public let layoutVersion: UInt8

    public let checksum: UInt32

    public init(recordIndex: Int, baseTs: Int, blocks: [Whoop5OpticalBlock],
                layoutVersion: UInt8 = Whoop5RawOptical.layoutVersion, checksum: UInt32 = 0) {
        self.recordIndex = recordIndex
        self.baseTs = baseTs
        self.blocks = blocks
        self.layoutVersion = layoutVersion
        self.checksum = checksum
    }
}

public enum Whoop5RawOptical {
    public static let bufferLength = 2140
    public static let blockCount = 5
    public static let blockStart = 26
    public static let blockLength = 422
    public static let headerLength = 21
    public static let channelSlotLength = 200
    public static let channelCapacity = 50

    public static let layoutVersion: UInt8 = 20

    public static let recordClass: UInt8 = 0x2F

    public static let checksumOffset = 2136

    public static let sampleMax: Int32 = 524_287
    public static let sampleMin: Int32 = -524_288

    public static func decode(_ frame: [UInt8]) -> Whoop5OpticalFrame? {
        guard frame.count == bufferLength,
              frame[0] == 0xAA,
              verifyFrame(frame, family: .whoop5).ok,
              frame[8] == recordClass,
              frame[9] == layoutVersion else { return nil }

        var blocks: [Whoop5OpticalBlock] = []
        blocks.reserveCapacity(blockCount)

        for index in 0..<blockCount {
            let start = blockStart + index * blockLength
            let sampleCount = Int(frame[start])
            guard sampleCount <= channelCapacity else { return nil }

            let sharedMetadata = Array(frame[(start + 1)..<(start + 7)])
            var channels: [RawOpticalChannel] = []
            channels.reserveCapacity(2)
            for channelIndex in 0..<2 {
                let metadataStart = start + 7 + channelIndex * 7
                let metadata = Array(frame[metadataStart..<(metadataStart + 7)])
                let sampleStart = start + headerLength + channelIndex * channelSlotLength
                var samples: [Int32] = []
                samples.reserveCapacity(sampleCount)
                for sampleIndex in 0..<sampleCount {
                    samples.append(i32(frame, sampleStart + sampleIndex * 4))
                }
                channels.append(RawOpticalChannel(metadata: metadata, samples: samples))
            }

            blocks.append(Whoop5OpticalBlock(
                index: index,
                sampleCount: sampleCount,
                sharedMetadata: sharedMetadata,
                channels: channels,
                reserved: frame[start + blockLength - 1],
                config: Whoop5OpticalBlockConfig(
                    sampleCount: sampleCount,
                    sourceA: frame[start + 1],
                    driveA: u16(frame, start + 2),
                    sourceB: frame[start + 4],
                    driveB: u16(frame, start + 5),
                    detectorASelect: frame[start + 7],
                    rangeA: u32(frame, start + 8),
                    offsetA: i16(frame, start + 12),
                    detectorBSelect: frame[start + 14],
                    rangeB: u32(frame, start + 15),
                    offsetB: i16(frame, start + 19))))
        }

        return Whoop5OpticalFrame(
            recordIndex: Int(u32(frame, 11)),
            baseTs: Int(u32(frame, 15)),
            blocks: blocks,
            layoutVersion: frame[9],
            checksum: u32(frame, checksumOffset))
    }

    @inline(__always) private static func u16(_ frame: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(frame[offset]) | (UInt16(frame[offset + 1]) << 8)
    }

    @inline(__always) private static func i16(_ frame: [UInt8], _ offset: Int) -> Int16 {
        Int16(bitPattern: u16(frame, offset))
    }

    @inline(__always) private static func u32(_ frame: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(frame[offset]) | (UInt32(frame[offset + 1]) << 8)
            | (UInt32(frame[offset + 2]) << 16) | (UInt32(frame[offset + 3]) << 24)
    }

    @inline(__always) private static func i32(_ frame: [UInt8], _ offset: Int) -> Int32 {
        Int32(bitPattern: u32(frame, offset))
    }
}
