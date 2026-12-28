import Foundation

/// GitHub's Mac is a small virtual machine. A test it cannot run is turned off there, and only
/// there, with the reason. Every test runs on a real Mac.
let onGitHub = ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != nil
