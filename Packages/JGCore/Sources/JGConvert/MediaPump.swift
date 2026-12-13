import AVFoundation
import Foundation

/// Moves samples from an asset reader's outputs into an asset writer's inputs (one lane each) on its own queue,
/// as the inputs ask for them; reports progress by the first lane's sample times; stops on cancellation.
final class MediaPump: @unchecked Sendable {
    private let reader: AVAssetReader
    private let writer: AVAssetWriter
    private let outputs: [AVAssetReaderOutput]
    private let inputs: [AVAssetWriterInput]
    private let duration: Double
    private let progress: @Sendable (Double) -> Void
    private let queue = DispatchQueue(label: "jGlancer.convert.pump")
    // State below is touched on `queue` only.
    private var done: Set<Int> = []
    private var continuation: CheckedContinuation<Void, any Error>?
    private var reported = 0.0
    private var isOver = false
    /// The writer is closing the file: a stop now waits for it (the caller then removes the file), so the file can't
    /// reappear after.
    private var isFinishing = false

    init(
        reader: AVAssetReader, writer: AVAssetWriter, lanes: [(AVAssetReaderOutput, AVAssetWriterInput)], duration: Double,
        progress: @escaping @Sendable (Double) -> Void
    ) {
        self.reader = reader
        self.writer = writer
        outputs = lanes.map(\.0)
        inputs = lanes.map(\.1)
        self.duration = duration
        self.progress = progress
    }

    func run() async throws {
        guard reader.startReading() else { throw reader.error ?? ConvertError.unreadable }
        guard writer.startWriting() else { throw writer.error ?? ConvertError.failed }
        writer.startSession(atSourceTime: .zero)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                queue.async {
                    // Cancelled before the pumping began.
                    if self.isOver {
                        self.reader.cancelReading()
                        self.writer.cancelWriting()
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    self.continuation = continuation
                    for lane in self.inputs.indices {
                        self.inputs[lane].requestMediaDataWhenReady(on: self.queue) { self.pump(lane) }
                    }
                }
            }
        } onCancel: {
            queue.async { self.end(CancellationError()) }
        }
    }

    private func pump(_ lane: Int) {
        let input = inputs[lane]
        while !isOver, !done.contains(lane), input.isReadyForMoreMediaData {
            guard let sample = outputs[lane].copyNextSampleBuffer() else {
                input.markAsFinished()
                done.insert(lane)
                if done.count == inputs.count {
                    finishWriting()
                }
                return
            }
            if lane == 0 {
                report(CMSampleBufferGetPresentationTimeStamp(sample).seconds)
            }
            guard input.append(sample) else {
                end(writer.error ?? ConvertError.failed)
                return
            }
        }
    }

    private func report(_ seconds: Double) {
        guard duration > 0, seconds.isFinite else { return }
        let fraction = min(max(seconds / duration, 0), 1)
        if fraction - reported >= 0.01 {
            reported = fraction
            progress(fraction)
        }
    }

    private func finishWriting() {
        if reader.status == .failed {
            end(reader.error ?? ConvertError.unreadable)
            return
        }
        isFinishing = true
        writer.finishWriting {
            self.queue.async {
                self.end(self.writer.status == .completed ? nil : self.writer.error ?? ConvertError.failed, closed: true)
            }
        }
    }

    /// Resumes the caller once: nil on success; on an error reading and writing stop.
    private func end(_ error: (any Error)?, closed: Bool = false) {
        if isFinishing, !closed {
            return
        }
        guard let continuation else {
            isOver = true
            return
        }
        self.continuation = nil
        if let error {
            isOver = true
            reader.cancelReading()
            if writer.status == .writing {
                writer.cancelWriting()
            }
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }
}
