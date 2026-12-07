import AVFoundation
import Vision
import UIKit

/// Runs the camera in the background and continuously reads whatever text
/// is in front of it. No preview UI is required to use it; it works even
/// if the screen is off-camera or the phone is in a pocket/holder.
final class CameraTextService: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {

    private let session = AVCaptureSession()
    private let videoQueue = DispatchQueue(label: "scanspeak.video.queue")
    private var lastRecognizedText: String = ""
    private var stableCount = 0

    /// Called once a block of text has been seen consistently for a few
    /// frames in a row, so we don't fire on a blurry half-second glance.
    var onStableText: ((String) -> Void)?

    func requestPermissionAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                if granted { self?.configureAndStart() }
            }
        default:
            break // Denied/restricted — caller should prompt the user to enable it in Settings.
        }
    }

    private func configureAndStart() {
        session.beginConfiguration()
        session.sessionPreset = .high

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.setSampleBufferDelegate(self, queue: videoQueue)
        output.alwaysDiscardsLateVideoFrames = true
        if session.canAddOutput(output) {
            session.addOutput(output)
        }

        session.commitConfiguration()
        videoQueue.async { [weak self] in
            self?.session.startRunning()
        }
    }

    func stop() {
        videoQueue.async { [weak self] in
            self?.session.stopRunning()
        }
    }

    func captureVideoOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let request = VNRecognizeTextRequest { [weak self] request, _ in
            guard let self else { return }
            let text = (request.results as? [VNRecognizedTextObservation])?
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: " ") ?? ""
            self.handle(recognized: text)
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right, options: [:])
        try? handler.perform([request])
    }

    // AVCaptureVideoDataOutputSampleBufferDelegate requires this exact name:
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        captureVideoOutput(output, didOutput: sampleBuffer, from: connection)
    }

    private func handle(recognized text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else { stableCount = 0; return }

        if trimmed == lastRecognizedText {
            stableCount += 1
        } else {
            lastRecognizedText = trimmed
            stableCount = 0
        }

        // Seen the same text on ~5 consecutive frames (roughly half a second
        // to a second depending on device) — treat it as a real, held-still read.
        if stableCount == 5 {
            DispatchQueue.main.async { [weak self] in
                self?.onStableText?(trimmed)
            }
        }
    }
}
