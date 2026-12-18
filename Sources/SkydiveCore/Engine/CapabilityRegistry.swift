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
        screenCapture: .unavailable("Start the Skydive broadcast to share this screen"),
        ocr: .available,
        speechInput: .needsPermission("Allow microphone and speech recognition"),
        speechOutput: .available,
        deepLinks: .available,
        shortcuts: .available,
        appIntents: .available,
        fileSystem: .available,
        clipboard: .available,
        externalNode: .unavailable("No Mac node configured"),
        backgroundAutomation: .unavailable("Enable background refresh in Automation")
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
                limitation: "Controls a WKWebView owned by the app. Full DOM automation; no access to Safari tabs."
            ),
            CapabilityDescriptor(
                id: .webSearch,
                availability: .available,
                actions: [.browserSearch],
                limitation: "Uses the selected search engine's HTML page inside the in-app browser."
            ),
            CapabilityDescriptor(
                id: .deepLinks,
                availability: snapshot.deepLinks,
                actions: [.openURL, .openApp],
                limitation: "Opens another app through its URL scheme. iOS gives no way to read or tap inside it."
            ),
            CapabilityDescriptor(
                id: .shortcuts,
                availability: snapshot.shortcuts,
                actions: [.runShortcut],
                limitation: "Runs shortcuts you created. Shortcuts cannot tap arbitrary UI inside other apps."
            ),
            CapabilityDescriptor(
                id: .appIntents,
                availability: snapshot.appIntents,
                actions: [.finish],
                limitation: "Skydive exposes its own intents to Siri/Shortcuts; it cannot call other apps' intents."
            ),
            CapabilityDescriptor(
                id: .screenCapture,
                availability: snapshot.screenCapture,
                actions: [.observe],
                limitation: "ReplayKit broadcast of the whole screen. Frames are readable; touches are not injectable."
            ),
            CapabilityDescriptor(
                id: .ocr,
                availability: snapshot.ocr,
                actions: [.observe],
                limitation: "Apple Vision text recognition. Buttons are inferred from text geometry."
            ),
            CapabilityDescriptor(
                id: .speechInput,
                availability: snapshot.speechInput,
                actions: [],
                limitation: "On-device or server speech recognition depending on availability; requires user permission."
            ),
            CapabilityDescriptor(
                id: .speechOutput,
                availability: snapshot.speechOutput,
                actions: [.speak],
                limitation: "AVSpeechSynthesizer output."
            ),
            CapabilityDescriptor(
                id: .fileSystem,
                availability: snapshot.fileSystem,
                actions: [.writeFile],
                limitation: "Writes only inside the app's Documents directory."
            ),
            CapabilityDescriptor(
                id: .clipboard,
                availability: snapshot.clipboard,
                actions: [.copyToClipboard],
                limitation: "UIPasteboard; other apps may show a paste notice."
            ),
            CapabilityDescriptor(
                id: .externalNode,
                availability: snapshot.externalNode,
                actions: [.externalLaunchApp, .externalTap, .externalType, .externalSwipe],
                limitation: "Needs a Mac running the Skydive node bridge with the iPhone connected. This is the only route to real taps in other apps."
            ),
            CapabilityDescriptor(
                id: .backgroundAutomation,
                availability: snapshot.backgroundAutomation,
                actions: [],
                limitation: "BGTaskScheduler runs when iOS decides; not guaranteed at a fixed time."
            ),
            CapabilityDescriptor(
                id: .systemAutomation,
                availability: .unavailable("iOS does not expose a public API for third-party apps to tap other apps"),
                actions: [],
                limitation: "Voice Control, Switch Control and AssistiveTouch are user-driven accessibility features with no automation API."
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
