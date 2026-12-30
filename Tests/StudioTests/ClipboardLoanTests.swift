import AppKit
import Testing

@testable import Studio

struct ClipboardLoanTests {
  private func board() -> NSPasteboard {
    let board = NSPasteboard(name: .init("OpenCapture-loan-" + UUID().uuidString))
    put("mine", board)
    return board
  }
  private func put(_ text: String, _ board: NSPasteboard) {
    board.clearContents()
    board.setString(text, forType: .string)
  }
  private func paste(_ text: String, _ board: NSPasteboard, arrived: Bool = true) throws {
    let before = try #require(ClipboardLoan.before(board))
    put(text, board)
    ClipboardLoan.giveBack(
      before, owned: board.changeCount, text: text, on: board, after: 0.1, arrived: { arrived })
  }
  private func wait() async throws { try await Task.sleep(nanoseconds: 500_000_000) }

  @Test func theOldClipboardComesBackAfterAPasteNobodyConfirms() async throws {
    let board = board()
    defer { board.releaseGlobally() }
    try paste("words", board)
    #expect(board.string(forType: .string) == "words")
    try await wait()
    #expect(board.string(forType: .string) == "mine")
  }
  @Test func wordsThatDidNotArriveStayOnTheClipboard() async throws {
    let board = board()
    defer { board.releaseGlobally() }
    try paste("words", board, arrived: false)
    try await wait()
    #expect(board.string(forType: .string) == "words")
  }
  @Test func whatIsCopiedInBetweenStays() async throws {
    let board = board()
    defer { board.releaseGlobally() }
    try paste("words", board)
    put("newer", board)
    try await wait()
    #expect(board.string(forType: .string) == "newer")
  }
  @Test func twoPastesInARowBringBackWhatWasThereBeforeBoth() async throws {
    let board = board()
    defer { board.releaseGlobally() }
    try paste("one", board)
    try paste("two", board)
    try await wait()
    #expect(board.string(forType: .string) == "mine")
  }
}
