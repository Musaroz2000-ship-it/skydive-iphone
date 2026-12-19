import XCTest
@testable import SkydiveCore

final class SSEParserTests: XCTestCase {
    func testParsesEventSplitAcrossChunks() {
        var parser = SSEParser()
        XCTAssertTrue(parser.feed("data: {\"a\":").isEmpty)
        let events = parser.feed("1}\n\n")
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.data, "{\"a\":1}")
    }

    func testParsesMultipleEventsInOneChunk() {
        var parser = SSEParser()
        let events = parser.feed("data: one\n\ndata: two\n\n")
        XCTAssertEqual(events.map(\.data), ["one", "two"])
    }

    func testHandlesCRLFAndComments() {
        var parser = SSEParser()
        let events = parser.feed(": keep-alive\r\n\r\ndata: hello\r\n\r\n")
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.data, "hello")
    }

    func testJoinsMultilineDataAndEventName() {
        var parser = SSEParser()
        let events = parser.feed("event: message\ndata: line1\ndata: line2\n\n")
        XCTAssertEqual(events.first?.event, "message")
        XCTAssertEqual(events.first?.data, "line1\nline2")
    }

    func testFinishFlushesTrailingEvent() {
        var parser = SSEParser()
        _ = parser.feed("data: [DONE]")
        let events = parser.finish()
        XCTAssertEqual(events.first?.data, "[DONE]")
    }

    func testIgnoresBlankInput() {
        var parser = SSEParser()
        XCTAssertTrue(parser.feed("\n\n").isEmpty)
        XCTAssertTrue(parser.finish().isEmpty)
    }
}
