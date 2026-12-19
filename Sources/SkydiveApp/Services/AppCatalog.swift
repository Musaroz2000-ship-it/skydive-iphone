import Foundation

/// Apps that can be opened from a third-party app through a documented URL scheme.
/// Anything not listed here cannot be opened reliably, so the agent is told to use a Shortcut
/// or the Mac node instead of pretending.
enum AppCatalog {
    struct Entry {
        let name: String
        let scheme: String
        let aliases: [String]
    }

    static let entries: [Entry] = [
        Entry(name: "Safari", scheme: "safari", aliases: ["safari", "browser", "сафари", "браузер"]),
        Entry(name: "Shortcuts", scheme: "shortcuts", aliases: ["shortcuts", "команды"]),
        Entry(name: "Files", scheme: "shareddocuments", aliases: ["files", "файлы"]),
        Entry(name: "Notes", scheme: "mobilenotes", aliases: ["notes", "заметки"]),
        Entry(name: "Maps", scheme: "maps", aliases: ["maps", "карты"]),
        Entry(name: "Calendar", scheme: "calshow", aliases: ["calendar", "календарь"]),
        Entry(name: "Photos", scheme: "photos-redirect", aliases: ["photos", "фото"]),
        Entry(name: "Music", scheme: "music", aliases: ["music", "музыка"]),
        Entry(name: "Messages", scheme: "sms", aliases: ["messages", "сообщения"]),
        Entry(name: "Mail", scheme: "mailto", aliases: ["mail", "почта"]),
        Entry(name: "Chrome", scheme: "googlechrome", aliases: ["chrome", "хром"]),
        Entry(name: "Firefox", scheme: "firefox", aliases: ["firefox", "фаерфокс"]),
        Entry(name: "Telegram", scheme: "tg", aliases: ["telegram", "телеграм"]),
        Entry(name: "WhatsApp", scheme: "whatsapp", aliases: ["whatsapp", "вотсап"])
    ]

    static func scheme(for name: String) -> String? {
        let target = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !target.isEmpty else { return nil }
        if let entry = entries.first(where: { $0.name.lowercased() == target || $0.aliases.contains(target) }) {
            return entry.scheme
        }
        return entries.first { entry in
            entry.aliases.contains { target.contains($0) } || entry.name.lowercased().contains(target)
        }?.scheme
    }

    static func url(for name: String) -> URL? {
        guard let scheme = scheme(for: name) else { return nil }
        switch scheme {
        case "sms": return URL(string: "sms:")
        case "mailto": return URL(string: "mailto:")
        case "maps": return URL(string: "maps://")
        default: return URL(string: "\(scheme)://")
        }
    }
}
