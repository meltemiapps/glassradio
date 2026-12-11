import AVFoundation

/// Receives decoded PCM audio for live captions (`CaptionFeed`). Called off the main thread: keep it short.
public typealias AudioTapHandler = @Sendable (AVAudioPCMBuffer) -> Void
