import ReplayKit
import CoreImage
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Foundation
import SkydiveCore

/// Broadcast upload extension: receives whole-screen frames while the user's broadcast is running
/// and writes a downscaled JPEG into the shared App Group container for the app to read.
/// iOS gives no API to capture the screen silently, so this is the supported path.
final class SampleHandler: RPBroadcastSampleHandler {
    private let context = CIContext(options: [.useSoftwareRenderer: false])
    private var store: BroadcastFrameStore?
    private var lastWrite = Date.distantPast
    private let minimumInterval: TimeInterval = 0.7

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        store = BroadcastFrameStore.appGroup()
        if store == nil {
            finishBroadcastWithError(
                NSError(
                    domain: "com.skydive.broadcast",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "App Group group.com.skydive.app is unavailable. Add the App Groups capability to both Skydive targets."]
                )
            )
        }
    }

    override func broadcastFinished() {
        store = nil
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video, let store else { return }
        let now = Date()
        guard now.timeIntervalSince(lastWrite) >= minimumInterval else { return }
        lastWrite = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let source = CIImage(cvPixelBuffer: pixelBuffer)
        let width = source.extent.width
        let height = source.extent.height
        guard width > 0, height > 0 else { return }
        let scale = min(1.0, 1280.0 / max(width, height))
        let scaled = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.55] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return }

        try? store.writeFrame(jpeg: data as Data, width: cgImage.width, height: cgImage.height)
    }
}
