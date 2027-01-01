import Foundation
import Testing

@testable import Studio

struct FeedbackReceiptTests {
  @Test func report() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let id = UUID()
    #expect(FeedbackReceipt.read(file) == nil)
    func read(_ fields: String) throws -> FeedbackReceipt {
      let json = #"{"schema":1,"notes":[{"id":"\#(id)","state":"waiting"\#(fields)}]}"#
      try Data(json.utf8).write(to: file)
      return try #require(FeedbackReceipt.read(file)?[id])
    }
    #expect(try read("").label == "Received")
    let active = try read(#","issue":"APP-1","url":"https://linear.app/demo/issue/APP-1","phase":"building""#)
    #expect(active.link != nil)
    #expect(active.label == "In progress")
    #expect(try read(#","issue":"APP-1","url":"https://linear.app/demo/issue/APP-2""#).link == nil)
    #expect(try read(#","issue":"APP-1","url":"https://linear.app.example/demo/issue/APP-1""#).link == nil)
    let done = #"{"schema":1,"notes":[{"id":"\#(id)","state":"done","version":"1.2"}]}"#
    try Data(done.utf8).write(to: file)
    #expect(FeedbackReceipt.read(file)?[id]?.label == "Fixed in 1.2")
  }
}
