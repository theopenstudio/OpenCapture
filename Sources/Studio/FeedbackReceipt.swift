import Foundation

struct FeedbackReceipt: Decodable {
  let id: UUID
  let state: String
  let phase, version, owner, reason, issue, url: String?

  var shipped: Bool { state == "done" }
  var label: String {
    if shipped { return version.map { "Fixed in " + $0 } ?? "Completed" }
    if state == "dropped" { return "Declined" }
    switch phase {
    case "tonight": return "Scheduled for tonight"
    case "building": return "In progress"
    case "held": return "On hold"
    case "failed": return "Needs attention"
    default: return issue == nil ? "Received" : "Filed in Linear"
    }
  }

  var link: URL? {
    guard let issue, let url, let target = URL(string: url),
      target.scheme == "https", target.host == "linear.app", target.user == nil,
      target.password == nil, target.port == nil, target.query == nil, target.fragment == nil,
      target.pathComponents.count == 4, target.pathComponents[2] == "issue",
      target.lastPathComponent == issue, issue.range(of: #"^[A-Z][A-Z0-9]*-[0-9]+$"#, options: .regularExpression) != nil
    else { return nil }
    return target
  }

  private struct Report: Decodable {
    let schema: Int
    let notes: [FeedbackReceipt]
  }

  static func read(_ file: URL) -> [UUID: FeedbackReceipt]? {
    guard let data = try? Data(contentsOf: file),
      let report = try? JSONDecoder().decode(Report.self, from: data), report.schema == 1 else { return nil }
    return Dictionary(report.notes.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
  }
}
