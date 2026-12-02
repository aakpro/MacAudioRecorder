import Foundation
import CoreMedia

public extension CMSampleBuffer {
    func deepCopyPCM() -> CMSampleBuffer? {
        guard let formatDesc = CMSampleBufferGetFormatDescription(self),
              let sourceBlock = CMSampleBufferGetDataBuffer(self) else {
            return nil
        }
        let dataLength = CMBlockBufferGetDataLength(sourceBlock)
        guard dataLength > 0 else { return nil }

        var rawBytes = [UInt8](repeating: 0, count: dataLength)
        let copyStatus = rawBytes.withUnsafeMutableBytes { ptr -> OSStatus in
            guard let base = ptr.baseAddress else { return -1 }
            return CMBlockBufferCopyDataBytes(sourceBlock, atOffset: 0, dataLength: dataLength, destination: base)
        }
        guard copyStatus == kCMBlockBufferNoErr else { return nil }

        var newBlock: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: dataLength,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: dataLength,
            flags: 0,
            blockBufferOut: &newBlock
        ) == kCMBlockBufferNoErr, let newBlock else {
            return nil
        }

        let replaceStatus = rawBytes.withUnsafeBytes { ptr -> OSStatus in
            guard let base = ptr.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: newBlock, offsetIntoDestination: 0, dataLength: dataLength)
        }
        guard replaceStatus == kCMBlockBufferNoErr else { return nil }

        let numSamples = CMSampleBufferGetNumSamples(self)
        var timingCount: CMItemCount = 0
        guard CMSampleBufferGetSampleTimingInfoArray(self, entryCount: 0, arrayToFill: nil, entriesNeededOut: &timingCount) == noErr,
              timingCount > 0 else {
            return nil
        }
        var timings = Array(repeating: CMSampleTimingInfo(), count: Int(timingCount))
        guard CMSampleBufferGetSampleTimingInfoArray(self, entryCount: timingCount, arrayToFill: &timings, entriesNeededOut: &timingCount) == noErr else {
            return nil
        }

        var copy: CMSampleBuffer?
        let status = CMSampleBufferCreate(
            allocator: kCFAllocatorDefault,
            dataBuffer: newBlock,
            dataReady: true,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: formatDesc,
            sampleCount: numSamples,
            sampleTimingEntryCount: timingCount,
            sampleTimingArray: &timings,
            sampleSizeEntryCount: 0,
            sampleSizeArray: nil,
            sampleBufferOut: &copy
        )
        guard status == noErr else { return nil }
        return copy
    }
}
