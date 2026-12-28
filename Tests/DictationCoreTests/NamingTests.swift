import DictationCore
import Testing

struct NamingTests {
  @Test(arguments: [
    ("Um, so, can you send me the numbers for Thursday? I want to look.", "Can you send me the numbers for Thursday"),
    ("Hey Dana, the invoice is wrong.", "The invoice is wrong"),
    ("Hi there, okay so I think we should move the launch to next week because of the holiday",
      "I think we should move the launch"),
    ("Good morning. Check the slow chart.", "Check the slow chart"),
    ("remind me to call the bank.", "Remind me to call the bank"),
    ("iPhone build is broken again!", "iPhone build is broken again"),
    ("Ask Mr. Jones about it. Then go.", "Ask Mr. Jones about it"),
    ("No. We cannot ship today.", "No. We cannot ship today"),
    ("Version 3.5 is out. Read it", "Version 3.5 is out"),
    ("Right click is broken", "Right click is broken"),
    ("Hello world page needs a title", "Hello world page needs a title"),
    ("Er kommt morgen nach Berlin. Bitte anrufen.", "Er kommt morgen nach Berlin"),
    ("Um die Ecke ist ein Café", "Um die Ecke ist ein Café"),
    ("明日の会議の資料を送ってください。お願いします", "明日の会議の資料を送ってください"),
    ("um, so basically I need you to refactor the login flow", "I need you to refactor the login flow"),
    ("Why is this bar so much lower than the others?", "Why is this bar so much lower"),
    ("example.com/pricing is down", "example.com/pricing is down"),
    ("Okay.", "Okay"),
    ("Um, hmm.", "Um, hmm"),
  ])
  func fromWords(_ said: String, _ name: String) {
    #expect(CaptureName.from(words: said) == name)
  }
  @Test func nothingToNameAndVeryLong() {
    #expect(CaptureName.from(words: "") == nil && CaptureName.from(words: " ... !? ") == nil)
    let unbroken = String(repeating: "a", count: 200)
    #expect(CaptureName.from(words: unbroken)?.count == CaptureName.limit)
    let long = String(repeating: "会議の資料", count: 30)
    #expect(CaptureName.from(words: long)?.count == CaptureName.limit)
  }
  private func line(_ text: String, _ height: Double, _ top: Double, _ sure: Double = 1) -> CaptureName.Line {
    .init(text: text, height: height, top: top, confidence: sure)
  }
  @Test func theLargestLineThatSaysSomething() {
    let lines = [
      line("Safari File Edit View History", 0.02, 0.015), line("9:41", 0.2, 0.3),
      line("Tue Dec 27 9:41 PM", 0.09, 0.2), line("§ ×", 0.3, 0.4), line("OK", 0.25, 0.5),
      line("Blurry nonsense", 0.2, 0.6, 0.1), line("Quarterly revenue", 0.06, 0.35),
      line("Smaller text under it", 0.03, 0.5),
    ]
    #expect(CaptureName.from(lines: lines, pixels: 1200) == "Quarterly revenue")
    // About as large: the upper one.
    #expect(CaptureName.from(lines: [line("Below", 0.05, 0.7), line("Above", 0.048, 0.2)], pixels: 900) == "Above")
    // A small crop has no menu bar, so its top line counts.
    #expect(CaptureName.from(lines: [line("Settings", 0.02, 0.02)], pixels: 300) == "Settings")
    #expect(CaptureName.from(lines: [line("10:42", 0.1, 0.5), line("—", 0.1, 0.2)], pixels: 900) == nil)
    #expect(CaptureName.from(lines: [], pixels: 900) == nil)
  }
}
