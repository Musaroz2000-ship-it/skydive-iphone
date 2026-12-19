import Foundation

public enum BrowserPageParser {
    public struct Page: Sendable {
        public var url: String
        public var title: String
        public var text: String
        public var elements: [ScreenElement]
        public var error: String?

        public init(url: String, title: String, text: String, elements: [ScreenElement], error: String? = nil) {
            self.url = url
            self.title = title
            self.text = text
            self.elements = elements
            self.error = error
        }
    }

    public static func parse(json: String) -> Page? {
        guard let object = JSONObject(try? JSONSerialization.jsonObject(with: Data(json.utf8))) else { return nil }
        let url = object.string("url") ?? ""
        let title = object.string("title") ?? ""
        let text = object.string("text") ?? ""
        var elements: [ScreenElement] = []
        for item in object.array("elements") ?? [] {
            guard let element = JSONObject(item), let label = element.string("label") else { continue }
            let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let role = ElementRole(rawValue: element.string("role") ?? "") ?? .unknown
            let frame = NormalizedRect(
                x: element["x"] as? Double ?? 0,
                y: element["y"] as? Double ?? 0,
                width: element["w"] as? Double ?? 0,
                height: element["h"] as? Double ?? 0
            )
            elements.append(.make(label: trimmed, role: role, frame: frame, source: .browserDOM))
        }
        return Page(url: url, title: title, text: text, elements: elements, error: object.string("error"))
    }

    public static func observation(from page: Page) -> Observation {
        let context = [page.title, page.url].filter { !$0.isEmpty }.joined(separator: " — ")
        let summary = "In-app browser: \(page.title.isEmpty ? "page" : page.title)"
        return Observation(
            source: .inAppBrowser,
            summary: summary,
            elements: page.elements,
            text: page.text,
            context: context
        )
    }
}

public enum BrowserActionResult {
    public static func parse(_ json: String) -> (ok: Bool, message: String) {
        guard let object = JSONObject(try? JSONSerialization.jsonObject(with: Data(json.utf8))) else {
            return (false, "unreadable page response")
        }
        if let ok = object.bool("ok") {
            if ok {
                let label = object.string("label") ?? object.string("field") ?? ""
                return (true, label.isEmpty ? "done" : label)
            }
            return (false, object.string("reason") ?? "page refused the action")
        }
        return (true, object.string("state") ?? "ok")
    }
}
