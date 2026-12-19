import Foundation

/// Snapshot of what the *current device and build* can actually do. The app fills this in from
/// system APIs; nothing here is assumed to work.
public struct DeviceCapabilitySnapshot: Sendable {
    public var screenCapture: CapabilityAvailability
    public var ocr: CapabilityAvailability
    public var speechInput: CapabilityAvailability
    public var speechOutput: CapabilityAvailability
    public var deepLinks: CapabilityAvailability
    public var shortcuts: CapabilityAvailability
    public var appIntents: CapabilityAvailability
    public var fileSystem: CapabilityAvailability
    public var clipboard: CapabilityAvailability
    public var externalNode: CapabilityAvailability
    public var backgroundAutomation: CapabilityAvailability

    public init(
        screenCapture: CapabilityAvailability = .unavailable("not configured"),
        ocr: CapabilityAvailability = .available,
        speechInput: CapabilityAvailability = .unavailable("not configured"),
        speechOutput: CapabilityAvailability = .available,
        deepLinks: CapabilityAvailability = .available,
        shortcuts: CapabilityAvailability = .available,
        appIntents: CapabilityAvailability = .available,
        fileSystem: CapabilityAvailability = .available,
        clipboard: CapabilityAvailability = .available,
        externalNode: CapabilityAvailability = .unavailable("not configured"),
        backgroundAutomation: CapabilityAvailability = .unavailable("not configured")
    ) {
        self.screenCapture = screenCapture
        self.ocr = ocr
        self.speechInput = speechInput
        self.speechOutput = speechOutput
        self.deepLinks = deepLinks
        self.shortcuts = shortcuts
        self.appIntents = appIntents
        self.fileSystem = fileSystem
        self.clipboard = clipboard
        self.externalNode = externalNode
        self.backgroundAutomation = backgroundAutomation
    }

    public static let inAppOnly = DeviceCapabilitySnapshot(
        screenCapture: .unavailable(L10n.t("Запустите трансляцию Skydive, чтобы передавать экран", "Start the Skydive broadcast to share this screen")),
        ocr: .available,
        speechInput: .needsPermission(L10n.t("Разрешите микрофон и распознавание речи", "Allow microphone and speech recognition")),
        speechOutput: .available,
        deepLinks: .available,
        shortcuts: .available,
        appIntents: .available,
        fileSystem: .available,
        clipboard: .available,
        externalNode: .unavailable(L10n.t("Mac-узел не настроен", "No Mac node configured")),
        backgroundAutomation: .unavailable(L10n.t("Включите фоновые задачи на экране «Автоматизация»", "Enable background refresh in Automation"))
    )
}

public struct CapabilityRegistry: Sendable {
    public init() {}

    public func descriptors(_ snapshot: DeviceCapabilitySnapshot) -> [CapabilityDescriptor] {
        [
            CapabilityDescriptor(
                id: .inAppBrowser,
                availability: .available,
                actions: [.browserOpen, .browserSearch, .browserExtract, .browserClick, .browserFill, .browserScroll, .browserBack],
                limitation: L10n.t("Управляет WKWebView внутри приложения: полная автоматизация DOM, но без доступа к вкладкам Safari.", "Controls a WKWebView owned by the app. Full DOM automation; no access to Safari tabs.")
            ),
            CapabilityDescriptor(
                id: .webSearch,
                availability: .available,
                actions: [.browserSearch],
                limitation: L10n.t("Открывает страницу выбранной поисковой системы во встроенном браузере.", "Uses the selected search engine's HTML page inside the in-app browser.")
            ),
            CapabilityDescriptor(
                id: .deepLinks,
                availability: snapshot.deepLinks,
                actions: [.openURL, .openApp],
                limitation: L10n.t("Открывает другое приложение по URL-схеме. iOS не даёт читать или нажимать элементы внутри него.", "Opens another app through its URL scheme. iOS gives no way to read or tap inside it.")
            ),
            CapabilityDescriptor(
                id: .shortcuts,
                availability: snapshot.shortcuts,
                actions: [.runShortcut],
                limitation: L10n.t("Запускает созданные вами ярлыки. Ярлыки не могут нажимать произвольные элементы в других приложениях.", "Runs shortcuts you created. Shortcuts cannot tap arbitrary UI inside other apps.")
            ),
            CapabilityDescriptor(
                id: .appIntents,
                availability: snapshot.appIntents,
                actions: [.finish],
                limitation: L10n.t("Skydive отдаёт свои интенты Siri и Shortcuts, но не может вызывать интенты других приложений.", "Skydive exposes its own intents to Siri/Shortcuts; it cannot call other apps' intents.")
            ),
            CapabilityDescriptor(
                id: .screenCapture,
                availability: snapshot.screenCapture,
                actions: [.observe],
                limitation: L10n.t("Трансляция всего экрана через ReplayKit. Кадры читаются, но нажатия внедрить нельзя.", "ReplayKit broadcast of the whole screen. Frames are readable; touches are not injectable.")
            ),
            CapabilityDescriptor(
                id: .ocr,
                availability: snapshot.ocr,
                actions: [.observe],
                limitation: L10n.t("Распознавание текста Apple Vision. Кнопки выводятся из геометрии текста.", "Apple Vision text recognition. Buttons are inferred from text geometry.")
            ),
            CapabilityDescriptor(
                id: .speechInput,
                availability: snapshot.speechInput,
                actions: [],
                limitation: L10n.t("Распознавание речи на устройстве или на сервере, в зависимости от доступности; нужно разрешение.", "On-device or server speech recognition depending on availability; requires user permission.")
            ),
            CapabilityDescriptor(
                id: .speechOutput,
                availability: snapshot.speechOutput,
                actions: [.speak],
                limitation: L10n.t("Озвучивание через AVSpeechSynthesizer.", "AVSpeechSynthesizer output.")
            ),
            CapabilityDescriptor(
                id: .fileSystem,
                availability: snapshot.fileSystem,
                actions: [.writeFile],
                limitation: L10n.t("Пишет только внутри папки Documents приложения.", "Writes only inside the app's Documents directory.")
            ),
            CapabilityDescriptor(
                id: .clipboard,
                availability: snapshot.clipboard,
                actions: [.copyToClipboard],
                limitation: L10n.t("UIPasteboard; другие приложения могут показать уведомление о вставке.", "UIPasteboard; other apps may show a paste notice.")
            ),
            CapabilityDescriptor(
                id: .externalNode,
                availability: snapshot.externalNode,
                actions: [.externalLaunchApp, .externalTap, .externalType, .externalSwipe],
                limitation: L10n.t("Нужен Mac с запущенным мостом Skydive и подключённым iPhone. Это единственный путь к реальным нажатиям в других приложениях.", "Needs a Mac running the Skydive node bridge with the iPhone connected. This is the only route to real taps in other apps.")
            ),
            CapabilityDescriptor(
                id: .backgroundAutomation,
                availability: snapshot.backgroundAutomation,
                actions: [],
                limitation: L10n.t("BGTaskScheduler запускается по решению iOS; фиксированное время не гарантируется.", "BGTaskScheduler runs when iOS decides; not guaranteed at a fixed time.")
            ),
            CapabilityDescriptor(
                id: .systemAutomation,
                availability: .unavailable(L10n.t("iOS не даёт публичного API, чтобы стороннее приложение нажимало элементы в других приложениях", "iOS does not expose a public API for third-party apps to tap other apps")),
                actions: [],
                limitation: L10n.t("Voice Control, Switch Control и AssistiveTouch — пользовательские функции доступности без API автоматизации.", "Voice Control, Switch Control and AssistiveTouch are user-driven accessibility features with no automation API.")
            )
        ]
    }

    public func allowedActions(_ snapshot: DeviceCapabilitySnapshot) -> [ActionKind] {
        var allowed: Set<ActionKind> = [.observe, .finish, .askUser, .speak, .writeFile, .copyToClipboard]
        allowed.formUnion([.browserOpen, .browserSearch, .browserExtract, .browserClick, .browserFill, .browserScroll, .browserBack])
        if snapshot.deepLinks.isUsable { allowed.formUnion([.openURL, .openApp]) }
        if snapshot.shortcuts.isUsable { allowed.insert(.runShortcut) }
        if snapshot.externalNode.isUsable { allowed.formUnion([.externalLaunchApp, .externalTap, .externalType, .externalSwipe]) }
        return ActionKind.allCases.filter { allowed.contains($0) }
    }

    public func promptSummary(_ snapshot: DeviceCapabilitySnapshot) -> String {
        let descriptors = descriptors(snapshot)
        let lines = descriptors.map { descriptor in
            "- \(descriptor.id.rawValue): \(descriptor.availability.label) — \(descriptor.limitation)"
        }
        let actions = allowedActions(snapshot).map(\.rawValue).joined(separator: ", ")
        return (["capabilities:"] + lines + ["allowed_actions: \(actions)"]).joined(separator: "\n")
    }
}
