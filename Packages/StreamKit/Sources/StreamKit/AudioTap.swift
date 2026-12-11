#if !os(watchOS)
import AVFoundation
import MediaToolbox

/// Copies the decoded audio of a playing stream to a handler, for on-device live captions.
///
/// Uses an `MTAudioProcessingTap` on the item's audio mix. It works for progressive streams (Shoutcast, Icecast,
/// MP3 and AAC files). HLS streams expose no audio track to an audio mix, so they cannot be tapped.
/// The handler runs on the audio render thread: keep it short.
public typealias AudioTapHandler = @Sendable (AVAudioPCMBuffer) -> Void

final class AudioTapContext: @unchecked Sendable {
    let handler: AudioTapHandler
    var format: AVAudioFormat?
    init(handler: @escaping AudioTapHandler) { self.handler = handler }
}

enum AudioTap {
    static func audioMix(for track: AVAssetTrack, handler: @escaping AudioTapHandler) -> AVAudioMix? {
        let context = AudioTapContext(handler: handler)
        let info = Unmanaged.passRetained(context).toOpaque()
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: info,
            init: { _, clientInfo, storageOut in storageOut.pointee = clientInfo },
            finalize: { tap in
                Unmanaged<AudioTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, description in
                let context = Unmanaged<AudioTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                var asbd = description.pointee
                context.format = AVAudioFormat(streamDescription: &asbd)
            },
            unprepare: nil,
            process: { tap, frames, _, bufferList, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, bufferList, flagsOut, nil, framesOut) == noErr else { return }
                let context = Unmanaged<AudioTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                let count = AVAudioFrameCount(framesOut.pointee)
                guard count > 0, let format = context.format,
                      let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return }
                copy.frameLength = count
                let source = UnsafeMutableAudioBufferListPointer(bufferList)
                let destination = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
                for index in 0..<min(source.count, destination.count) {
                    guard let from = source[index].mData, let to = destination[index].mData else { continue }
                    memcpy(to, from, Int(min(source[index].mDataByteSize, destination[index].mDataByteSize)))
                }
                context.handler(copy)
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr,
              let tap else {
            Unmanaged<AudioTapContext>.fromOpaque(info).release()
            return nil
        }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }
}
#endif

#if !os(watchOS)
/// HLS streams: an audio mix tap receives nothing, so on OS 27 and later the decoded audio is read from an
/// `AVPlayerItemSampleBufferOutput` (HLS only) attached to the playing item. No restart is needed.
@available(iOS 27.0, macOS 27.0, tvOS 27.0, *)
final class HLSAudioReader: @unchecked Sendable {
    private let output: AVPlayerItemSampleBufferOutput
    private var task: Task<Void, Never>?

    init?(item: AVPlayerItem, handler: @escaping AudioTapHandler) {
        var asbd = AudioStreamBasicDescription(mSampleRate: 44_100, mFormatID: kAudioFormatLinearPCM,
                                               mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                               mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
                                               mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        var description: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil,
                                             magicCookieSize: 0, magicCookie: nil, extensions: nil,
                                             formatDescriptionOut: &description) == noErr, let description else { return nil }
        let configuration = AVPlayerItemSampleBufferOutputAudioConfiguration()
        configuration.requestedAudioFormat = description
        output = AVPlayerItemSampleBufferOutput(configuration: configuration)
        item.add(output)
        let output = self.output
        task = Task.detached(priority: .utility) {
            while !Task.isCancelled {
                guard let next = await output.nextSampleBuffer() else {
                    try? await Task.sleep(for: .milliseconds(200))
                    continue
                }
                next.sampleBuffer.withUnsafeSampleBuffer { sampleBuffer in
                    if let pcm = Self.pcmBuffer(from: sampleBuffer) { handler(pcm) }
                }
            }
        }
    }

    func stop(item: AVPlayerItem?) {
        task?.cancel()
        item?.remove(output)
    }

    static func pcmBuffer(from sampleBuffer: CMSampleBuffer) -> AVAudioPCMBuffer? {
        let frames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frames > 0, let description = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description) else { return nil }
        var streamDescription = asbd.pointee
        guard let format = AVAudioFormat(streamDescription: &streamDescription),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sampleBuffer, at: 0, frameCount: Int32(frames),
                                                           into: buffer.mutableAudioBufferList) == noErr else { return nil }
        return buffer
    }
}
#endif
