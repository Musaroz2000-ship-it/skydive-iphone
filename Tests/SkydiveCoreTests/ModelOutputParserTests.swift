import XCTest
@testable import SkydiveCore

final class ModelOutputParserTests: XCTestCase {
    func testExtractsFencedJSON() {
        let text = """
        Sure, here is the plan:
        ```json
        {"steps":[{"title":"Search"}]}
        ```
        """
        let object = ModelOutputParser.extractJSONObject(from: text)
        XCTAssertEqual((object?["steps"] as? [[String: Any]])?.count, 1)
    }

    func testRepairsTrailingComma() {
        let object = ModelOutputParser.extractJSONObject(from: "{\"a\":1,\"b\":2,}")
        XCTAssertEqual(object?["a"] as? Int, 1)
    }

    func testIgnoresBracesInsideStrings() {
        let object = ModelOutputParser.extractJSONObject(from: "{\"text\":\"a } b\",\"n\":2}")
        XCTAssertEqual(object?["n"] as? Int, 2)
        XCTAssertEqual(object?["text"] as? String, "a } b")
    }

    func testWrapsTopLevelArray() {
        let object = ModelOutputParser.extractJSONObject(from: "[{\"title\":\"One\"}]")
        XCTAssertEqual((object?["steps"] as? [[String: Any]])?.count, 1)
    }

    func testReturnsNilForProse() {
        XCTAssertNil(ModelOutputParser.extractJSONObject(from: "I cannot help with that."))
    }

    func testJSONObjectCoercesScalars() {
        let object = JSONObject(["count": 3, "flag": "true", "params": ["url": "https://x.dev", "n": 5]])
        XCTAssertEqual(object?.int("count"), 3)
        XCTAssertEqual(object?.bool("flag"), true)
        XCTAssertEqual(object?.stringMap("params")?["n"], "5")
        XCTAssertEqual(object?.stringMap("params")?["url"], "https://x.dev")
    }
}
