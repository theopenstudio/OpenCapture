import AppKit
import Testing

@testable import Studio

/// Two 1920 by 1080 displays, measured on a Mac whose Dock had moved to the
/// left one while macOS still reserved its space on the right one.
struct PlacementTests {
  let left = NSRect(x: 0, y: 0, width: 1920, height: 1080)
  let right = NSRect(x: 1920, y: 0, width: 1920, height: 1080)
  let dock = NSRect(x: 41, y: 10, width: 1838, height: 71)
  let size = NSSize(width: 54, height: 20)

  @Test func sitsAboveADockThatMacOSReportsOnAnotherDisplay() {
    let visible = NSRect(x: 0, y: 0, width: 1920, height: 1050)
    let spot = WidgetPlace.frame(size, screen: left, visible: visible, dock: dock)
    #expect(!spot.intersects(dock))
    #expect(spot.minY == dock.maxY + 5)
    #expect(spot.midX == left.midX)
  }
  @Test func dropsToTheEdgeWhenTheDockHasLeftTheDisplay() {
    let visible = NSRect(x: 1920, y: 83, width: 1920, height: 997)
    let spot = WidgetPlace.frame(size, screen: right, visible: visible, dock: dock)
    #expect(spot.minY == 5 && spot.midX == right.midX)
  }
  @Test func trustsMacOSWhenTheDockCannotBeRead() {
    let visible = NSRect(x: 0, y: 83, width: 1920, height: 967)
    #expect(WidgetPlace.frame(size, screen: left, visible: visible, dock: nil).minY == 88)
  }
  @Test func usesTheEdgeWhileTheDockIsHidden() {
    let hidden = NSRect(x: 41, y: -75, width: 1838, height: 71)
    let spot = WidgetPlace.frame(size, screen: left, visible: left, dock: hidden)
    #expect(spot.minY == 5)
  }
  @Test func ignoresADockOnTheSide() {
    let side = NSRect(x: 5, y: 100, width: 71, height: 880)
    let visible = NSRect(x: 83, y: 0, width: 1837, height: 1050)
    let spot = WidgetPlace.frame(size, screen: left, visible: visible, dock: side)
    #expect(spot.minY == 5 && abs(spot.midX - visible.midX) < 1)
  }
  @Test func convertsAccessibilityCoordinatesFromTheTopOfTheMainDisplay() {
    #expect(
      WidgetPlace.flip(CGRect(x: 41, y: 999, width: 1838, height: 71), mainHeight: 1080) == dock)
  }
}
