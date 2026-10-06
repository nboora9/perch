import CoreGraphics
import Foundation
import Testing
@testable import Perch

@Suite("Canvas geometry")
struct CanvasGeometryTests {
    @Test func placementFrameIsCentredOnItsPosition() {
        let f = widget(x: 10, y: 100, w: 120, h: 80).frame(customs: [])
        #expect(f == CGRect(x: -50, y: 60, width: 120, height: 80))
    }

    @Test func cameraExistsOnlyOnARealNotch() {
        #expect(CanvasGeometry.camera(notch, physical: false) == nil)
        let cam = try! #require(CanvasGeometry.camera(notch, physical: true))
        #expect(cam.midX == 0)
        #expect(cam.width == notch.width + CanvasGeometry.cameraClearance * 2)
    }

    @Test func itemOverTheCameraMovesOffItByTheShortestRoute() {
        let cam = CanvasGeometry.camera(notch, physical: true)!   // x −96…96, y 0…34
        // Well inside the housing: dropping below (30 pt) beats sliding right (86 pt).
        let middle = widget(x: 30, y: 16, w: 40, h: 20)
        let down = CanvasGeometry.avoidingCamera(middle, notch: notch, physical: true, customs: [])
        #expect(!down.frame(customs: []).intersects(cam))
        #expect(down.x == middle.x && down.y > middle.y)
        // Near the right edge: sliding right (26 pt) beats dropping below.
        let edge = widget(x: 90, y: 16, w: 40, h: 20)
        let right = CanvasGeometry.avoidingCamera(edge, notch: notch, physical: true, customs: [])
        #expect(!right.frame(customs: []).intersects(cam))
        #expect(right.x > edge.x && right.y == edge.y)
    }

    @Test func itemClearOfTheCameraStaysPut() {
        let p = widget(x: 0, y: 200)
        #expect(CanvasGeometry.avoidingCamera(p, notch: notch, physical: true, customs: []) == p)
    }

    @Test func settledFindsAFreeSpotNearTheDrop() {
        let a = widget(x: -80, y: 120)
        let b = widget(.calendar, x: -60, y: 125)   // dropped mostly on top of `a`
        let bounds = CGRect(x: -400, y: 0, width: 800, height: 400)
        let s = CanvasGeometry.settled(b, among: [a], notch: notch, customs: [], bounds: bounds)
        let gapped = a.frame(customs: []).insetBy(dx: -(Magnet.gap - 0.5), dy: -(Magnet.gap - 0.5))
        #expect(!s.frame(customs: []).intersects(gapped))
        #expect(bounds.contains(s.frame(customs: [])))
        #expect(abs(s.x - b.x) + abs(s.y - b.y) < 200)
    }

    @Test func settledLeavesAFreeItemAlone() {
        let a = widget(x: -150, y: 120)
        let b = widget(x: 150, y: 120)
        let bounds = CGRect(x: -400, y: 0, width: 800, height: 400)
        #expect(CanvasGeometry.settled(b, among: [a], notch: notch, customs: [], bounds: bounds) == b)
    }

    @Test func notchlessScreensPullSideItemsTowardTheCentre() {
        let right = widget(x: 150, y: 16, w: 40, h: 20)
        let left = widget(x: -150, y: 16, w: 40, h: 20)
        let r = CanvasGeometry.resolved([right, left], notch: notch, physical: false, customs: [])
        #expect(r[0].x < right.x)
        #expect(r[1].x > left.x)
        #expect(r[0].x == -r[1].x)   // still symmetric
    }

    /// The hover bug on an external display: a date and a clock below the camera row slid in
    /// under the centred volume slider. Rows below the camera keep their places.
    @Test func notchlessScreensLeaveRowsBelowTheCameraAlone() {
        let date = widget(x: -150, y: 90, w: 60, h: 20)
        let slider = widget(x: 0, y: 90, w: 140, h: 20)
        let time = widget(x: 150, y: 90, w: 60, h: 20)
        let r = CanvasGeometry.resolved([date, slider, time], notch: notch, physical: false, customs: [])
        #expect(r == [date, slider, time])
        #expect(!r[0].frame(customs: []).intersects(r[1].frame(customs: [])))
        #expect(!r[2].frame(customs: []).intersects(r[1].frame(customs: [])))
    }

    /// Controls is the island's right end, not its whole right half (you asked, 7 Oct).
    @Test func onlyTheRightEndPullsControls() {
        let w: CGFloat = 200
        #expect(CanvasGeometry.pullsControls(atX: 190, islandWidth: w))
        #expect(CanvasGeometry.pullsControls(atX: 141, islandWidth: w))
        #expect(!CanvasGeometry.pullsControls(atX: 120, islandWidth: w))   // right of centre, but not the end
        #expect(!CanvasGeometry.pullsControls(atX: 30, islandWidth: w))
    }

    @Test func emptyIslandSizes() {
        #expect(CanvasGeometry.size(of: [], notch: notch, physical: true, customs: [], open: false) == notch)
        let open = CanvasGeometry.size(of: [], notch: notch, physical: true, customs: [], open: true)
        #expect(open.width == 320)
    }

    @Test func islandIsSymmetricAboutTheCamera() {
        // One widget off to the right still makes an island centred on the camera.
        let p = widget(x: 200, y: 120, w: 100, h: 80)
        let s = CanvasGeometry.size(of: [p], notch: notch, physical: true, customs: [], open: false)
        #expect(s.width == 2 * (250 + CanvasGeometry.panelPad))
        #expect(s.height == 160 + CanvasGeometry.panelBottomPad)
    }

    @Test func openIslandHasRoomForThePageDots() {
        let p = widget(x: 0, y: 120, w: 100, h: 80)
        let closed = CanvasGeometry.size(of: [p], notch: notch, physical: true, customs: [], open: false)
        let open = CanvasGeometry.size(of: [p], notch: notch, physical: true, customs: [], open: true)
        #expect(open.height == closed.height + CanvasGeometry.footerHeight)
        #expect(open.width >= 320)
    }
}
