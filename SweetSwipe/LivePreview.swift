@preconcurrency import AVKit
import AVFAudio
import Combine
import CoreMedia
import Foundation
@preconcurrency import ScreenCaptureKit

@MainActor
final class LivePreview: NSObject, ObservableObject {
    @Published private(set) var status = "Ready to start."
    @Published private(set) var sharing = false
    @Published private(set) var busy = false
    @Published private(set) var canFloat = false
    @Published private(set) var floating = false

    let layer = AVSampleBufferDisplayLayer()
    private let picker = SCContentSharingPicker.shared
    private let queue = DispatchQueue(label: "SweetSwipe.Scan", qos: .userInitiated)
    private var stream: SCStream?
    private var receiver: CaptureReceiver?
    private var controller: AVPictureInPictureController?
    private var observation: NSKeyValueObservation?
    private var timer: Timer?
    private var lastFrame = Date.distantPast
    private var lastCard: GameScan.Result?
    private var lastRender = Date.distantPast
    private var generation = 0
    private var returningToApp = false
    private var audioActive = false

    override init() {
        super.init()
        layer.videoGravity = .resizeAspect
        var clock: CMTimebase?
        let host = CMClockGetHostTimeClock()
        if CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault, sourceClock: host,
                                           timebaseOut: &clock) == 0, let clock {
            CMTimebaseSetTime(clock, time: CMClockGetTime(host))
            CMTimebaseSetRate(clock, rate: 1)
            layer.controlTimebase = clock
        }

        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let content = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
        let controller = AVPictureInPictureController(contentSource: content)
        controller.delegate = self
        controller.requiresLinearPlayback = true
        self.controller = controller
        observation = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.canFloat = self?.controller?.isPictureInPicturePossible == true
            }
        }
    }

    var supportsFloating: Bool { controller != nil }

    func requestSharing() {
        guard controller != nil, !busy, !sharing else { return }
        busy = true
        generation += 1
        let receiver = CaptureReceiver(owner: self, generation: generation)
        self.receiver = receiver
        var options = SCContentSharingPickerConfiguration()
        options.showsMicrophoneControl = false
        picker.defaultConfiguration = options
        picker.add(receiver)
        picker.isActive = true
        status = "Approve sharing in the iPhone picker."
        picker.present()
    }

    func startFloating() {
        guard sharing, let controller, controller.isPictureInPicturePossible, !floating else { return }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
            try audio.setActive(true)
            audioActive = true
        } catch {
            status = "Picture in Picture could not prepare playback. \(error.localizedDescription)"
            return
        }
        returningToApp = false
        controller.startPictureInPicture()
    }

    fileprivate func begin(_ filter: SCContentFilter, generation: Int) async {
        guard generation == self.generation, busy, stream == nil, let receiver else { return }
        status = "Starting screen capture…"
        let settings = SCStreamConfiguration()
        let stream = SCStream(filter: filter, configuration: settings, delegate: receiver)
        self.stream = stream
        do {
            try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: queue)
            try await stream.startCapture()
            guard self.generation == generation else {
                try? await stream.stopCapture()
                return
            }
            sharing = true
            busy = false
            lastFrame = Date()
            status = "Tap Float Preview, then open Candy Crush."
            show(.scanning, force: true)
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in self?.checkStream() }
            }
        } catch {
            await end(generation: generation, message: error.localizedDescription)
        }
    }

    fileprivate func receive(_ card: GameScan.Result, generation: Int) {
        guard sharing, generation == self.generation else { return }
        lastFrame = Date()
        show(card)
    }

    private func show(_ card: GameScan.Result, force: Bool = false) {
        guard force || card != lastCard || Date().timeIntervalSince(lastRender) >= 0.5 else { return }
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed { layer.flushAndRemoveImage() }
        guard renderer.isReadyForMoreMediaData, let sample = BoardCard.make(card) else { return }
        renderer.enqueue(sample)
        lastCard = card
        lastRender = Date()
    }

    private func checkStream() {
        if Date().timeIntervalSince(lastFrame) > 3 { show(.scanning) }
    }

    func stop() async {
        await end(generation: generation, message: "Screen sharing stopped.")
    }

    fileprivate func end(generation: Int, message: String) async {
        guard generation == self.generation else { return }
        self.generation += 1
        let endGeneration = self.generation
        let previous = stream
        stream = nil
        sharing = false
        busy = previous != nil
        timer?.invalidate()
        timer = nil
        if let receiver { picker.remove(receiver) }
        picker.isActive = false
        receiver = nil
        if controller?.isPictureInPictureActive == true { controller?.stopPictureInPicture() }
        deactivateAudio()
        lastCard = nil
        layer.flushAndRemoveImage()
        if let previous { try? await previous.stopCapture() }
        if self.generation == endGeneration {
            busy = false
            status = message
        }
    }

    private func deactivateAudio() {
        guard audioActive else { return }
        audioActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    func showDemo() {
        guard !sharing, !busy else { return }
        let cells = [0, 1, 3, 4, 2, 0, 3, 1, 5, 0, 4, 2, 2, 3, 1, 4]
        let board = Board(rows: 4, cols: 4, cells: cells,
                          advice: .init(from: 7, to: 6))
        show(.board(board), force: true)
    }
}

extension LivePreview: AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        floating = true
        if sharing { status = "Preview is floating. Open Candy Crush." }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        floating = false
        deactivateAudio()
        if sharing && !returningToApp {
            Task { @MainActor in await stop() }
        } else if sharing {
            status = "Tap Float Preview to return to the game."
        }
        returningToApp = false
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        deactivateAudio()
        status = "Couldn’t open the floating preview. \(error.localizedDescription)"
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        returningToApp = true
        completionHandler(true)
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {}
    func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        false
    }
    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {}
    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}

private final class CaptureReceiver: NSObject, SCStreamDelegate, SCStreamOutput, SCContentSharingPickerObserver, @unchecked Sendable {
    private weak var owner: LivePreview?
    private let generation: Int
    private let scan = GameScan()
    private var lastSample: UInt64 = 0

    init(owner: LivePreview, generation: Int) {
        self.owner = owner
        self.generation = generation
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        Task { @MainActor in await owner?.begin(filter, generation: generation) }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in await owner?.end(generation: generation, message: "Screen sharing cancelled.") }
    }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor in await owner?.end(generation: generation, message: error.localizedDescription) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in await owner?.end(generation: generation, message: error.localizedDescription) }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        let now = DispatchTime.now().uptimeNanoseconds
        guard type == .screen, now - lastSample >= 200_000_000,
              CMSampleBufferGetImageBuffer(sampleBuffer) != nil else { return }
        lastSample = now
        let result = autoreleasepool { scan.read(sampleBuffer) }
        Task { @MainActor in owner?.receive(result, generation: generation) }
    }
}
