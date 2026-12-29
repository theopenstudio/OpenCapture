import DictationCore
import Testing

struct DisplayFollowerTests {
  /// Where the pointer was and when. Answers with the displays the video went to.
  private func went(_ path: [(UInt32?, Double)]) -> [UInt32] {
    var follower = DisplayFollower(on: 1), went = [UInt32]()
    for (display, time) in path where follower.see(display, at: time) {
      went.append(follower.display)
    }
    return went
  }

  @Test func itGoesOnceThePointerHasSettled() {
    #expect(went([(1, 0), (2, 1), (2, 1.3)]) == [])
    #expect(went([(1, 0), (2, 1), (2, 1.3), (2, 1.41), (2, 5)]) == [2])
    #expect(went([(2, 1), (2, 1.5), (1, 6), (1, 6.5)]) == [2, 1])
  }
  @Test func brushingAnEdgeDoesNotSwitch() {
    let path = (0..<20).map(Double.init).flatMap {
      [(2, $0), (2, $0 + 0.3), (1, $0 + 0.35)] as [(UInt32?, Double)]
    }
    #expect(went(path) == [])
  }
  @Test func eachDisplayGetsItsOwnTime() {
    #expect(went([(2, 0), (3, 0.3), (3, 0.5)]) == [])
    #expect(went([(2, 0), (3, 0.3), (3, 0.5), (3, 0.75)]) == [3])
  }
  @Test func aPointerThatIsNowhereStartsAgain() {
    #expect(went([(2, 0), (nil, 0.2), (2, 0.5)]) == [])
  }
}
