import Foundation
import CoreGraphics
import ImageIO
import ReplayKit
import SwiftUI
import UIKit
import SkydiveCore

/// Reads frames produced by the ReplayKit broadcast extension. iOS does not let an app read the
/// screen silently: the user starts a broadcast, and the extension writes frames into the shared
/// app-group container.
@MainActor
final class ScreenCaptureService: ObservableObject {
    @Published private(set) var lastFrameDate: Date?
    @Published private(set) var lastFrameSize: CGSize?
    @Published private(set) var isAvailable: Bool

    private let store: BroadcastFrameStore?

    init() {
        let store = BroadcastFrameStore.appGroup()
        self.store = store
        self.isAvailable = store != nil
    }

    var isFresh: Bool {
        guard let age = store?.age() else { return false }
        return age < 5
    }

    var statusDescription: String {
        guard isAvailable else {
            return L10n.t("Нет контейнера App Group. Добавьте возможность group.com.skydive.app приложению и расширению трансляции.", "App Group container missing. Add the group.com.skydive.app capability to the app and the broadcast extension.")
        }
        if isFresh { return L10n.t("Получаю кадры экрана от расширения трансляции.", "Receiving screen frames from the broadcast extension.") }
        return L10n.t("Трансляция не запущена. Пункт управления → «Повтор экрана» → Skydive.", "No live broadcast. Open Control Center → Broadcast → Skydive to share the screen.")
    }

    func latestImage() -> CGImage? {
        guard let (data, meta) = store?.readLatest() else { return nil }
        lastFrameDate = meta.timestamp
        lastFrameSize = CGSize(width: meta.width, height: meta.height)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    func clear() {
        store?.clear()
        lastFrameDate = nil
        lastFrameSize = nil
    }
}

/// Public, App-Store-safe way to offer the broadcast picker inside the app.
struct BroadcastPickerView: UIViewRepresentable {
    var preferredExtensionIdentifier: String?

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let view = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 60, height: 60))
        view.preferredExtension = preferredExtensionIdentifier
        view.showsMicrophoneButton = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
