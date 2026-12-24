import Testing
import AppKit
@testable import Perch

/// W-1 T-74, REQ-16 / REQ-30: the ⌥Tab list keeps every window Core Graphics knows about.
@Suite struct WindowSwitcherMergeTests {
    typealias CG = WindowSwitcher.CGWin
    static func cg(_ id: UInt32, _ pid: pid_t, x: CGFloat = 0, title: String = "", on: Bool = true) -> CG {
        CG(id: id, pid: pid, frame: CGRect(x: x, y: 0, width: 400, height: 300), title: title, onScreen: on)
    }
    static func ax(_ pid: pid_t, x: CGFloat, title: String, min: Bool = false) -> WindowSwitcher.Gathered {
        (pid, CGRect(x: x, y: 0, width: 400, height: 300), title, min, AX.app(pid), "App\(pid)")
    }
    let names: [pid_t: String] = [1: "One", 2: "Two", 3: "Three"]

    // AC-14: no Accessibility answer at all, every CG window is still listed, titled by app.
    @Test func AC14_mergeKeepsEveryCGWindow() {
        let list = WindowSwitcher.merge(cg: [Self.cg(10, 1), Self.cg(11, 2), Self.cg(12, 3)], ax: [], names: names)
        #expect(list.map(\.app) == ["One", "Two", "Three"])
        #expect(list.map(\.title) == ["One", "Two", "Three"])
    }

    // AC-14: a window on another desktop (off-screen, AX cannot see it) is included.
    @Test func AC14_otherSpaceWindowIncluded() {
        let list = WindowSwitcher.merge(cg: [Self.cg(10, 1, title: "A"), Self.cg(11, 2, x: 500, on: false)],
                                        ax: [Self.ax(1, x: 0, title: "A")], names: names)
        #expect(list.count == 2 && list[1].pid == 2)
    }

    // AC-14 / AC-27: an app whose AX read timed out (nothing gathered) is still listed.
    @Test func AC27_timedOutAppStillListed() {
        let list = WindowSwitcher.merge(cg: [Self.cg(10, 1), Self.cg(11, 2)], ax: [Self.ax(1, x: 0, title: "Doc")], names: names)
        #expect(list.count == 2)
        #expect(list[0].title == "Doc" && list[0].element != nil)
        #expect(list[1].title == "Two" && list[1].element == nil)
    }

    // AC-14: front to back, then off-screen windows; minimized flag comes from AX.
    @Test func AC14_orderFrontToBackThenRest() {
        let cg = [Self.cg(1, 1, x: 0, on: false), Self.cg(2, 2, x: 10), Self.cg(3, 3, x: 20)]
        let list = WindowSwitcher.merge(cg: cg, ax: [Self.ax(1, x: 0, title: "Min", min: true)], names: names)
        #expect(list.map(\.pid) == [2, 3, 1])
        #expect(list[2].minimized && list[2].title == "Min")
    }

    // AC-14: Perch's own windows are not in the Core Graphics list.
    @Test func AC14_perchExcluded() {
        let me = ProcessInfo.processInfo.processIdentifier
        #expect(!WindowSwitcher.cgWindows().contains { $0.pid == me })
    }

    // AC-14: more than 12 gives an "and N more" count, nothing dropped from the list itself.
    @Test func AC14_moreThanTwelveCounted() {
        let cg = (0..<15).map { Self.cg(UInt32($0), pid_t(100 + $0), x: CGFloat($0) * 100) }
        let list = WindowSwitcher.merge(cg: cg, ax: [], names: [:])
        let s = WindowSwitcher.shown(list)
        #expect(list.count == 15 && s.rows.count == 12 && s.more == 3)
    }

    // An AX-only window (no CG match) is appended, not lost.
    @Test func AC14_axOnlyWindowKept() {
        let list = WindowSwitcher.merge(cg: [Self.cg(1, 1)], ax: [Self.ax(2, x: 900, title: "Solo")], names: names)
        #expect(list.map(\.title) == ["One", "Solo"])
    }

    // W-1 T-77, REQ-16 AC-14: the duplicate-row fixes.

    // Frame off by a few points (shadow, rounding): still one row.
    @Test func AC14_frameOffByFewPointsIsOneRow() {
        let g: WindowSwitcher.Gathered = (1, CGRect(x: 5, y: 22, width: 392, height: 290), "Doc", false, AX.app(1), "One")
        let list = WindowSwitcher.merge(cg: [Self.cg(10, 1)], ax: [g], names: names)
        #expect(list.count == 1 && list[0].title == "Doc" && list[0].id == "cg10")
    }

    // Electron-like app: AX lists 2 windows, CG shows 4 surfaces (helpers at odd sizes, on-screen
    // and off-screen buffers): 2 rows.
    @Test func AC14_axAnsweredTwoWindowsFourSurfacesTwoRows() {
        let cg = [Self.cg(10, 1, x: 0), CG(id: 11, pid: 1, frame: CGRect(x: 0, y: 0, width: 400, height: 60), title: "", onScreen: true),
                  Self.cg(12, 1, x: 500), CG(id: 13, pid: 1, frame: CGRect(x: 300, y: 300, width: 150, height: 110), title: "", onScreen: false)]
        let list = WindowSwitcher.merge(cg: cg, ax: [Self.ax(1, x: 0, title: "A"), Self.ax(1, x: 500, title: "B")], names: names)
        #expect(list.map(\.title) == ["A", "B"])
    }

    // AX frame differs a lot from CG (full screen / title bar): paired by title, no extra row.
    @Test func AC14_pairedByTitleWhenFramesDiffer() {
        let g: WindowSwitcher.Gathered = (1, CGRect(x: 0, y: 0, width: 900, height: 700), "Doc", false, AX.app(1), "One")
        let list = WindowSwitcher.merge(cg: [Self.cg(10, 1, title: "Doc")], ax: [g], names: names)
        #expect(list.count == 1)
    }

    // Without an AX answer, near-identical surfaces of one app collapse to one row.
    @Test func AC14_quickListCollapsesNearDuplicates() {
        let cg = [Self.cg(10, 1), Self.cg(11, 1, x: 2), Self.cg(12, 2)]
        #expect(WindowSwitcher.merge(cg: cg, ax: [], names: names).map(\.pid) == [1, 2])
    }

    // Off-screen, near an AX window: a duplicate, not another Space.
    @Test func AC14_offscreenNearAXWindowDropped() {
        let cg = [Self.cg(10, 1, title: "Here"), Self.cg(11, 1, x: 20, title: "Here", on: false)]
        #expect(WindowSwitcher.merge(cg: cg, ax: [Self.ax(1, x: 0, title: "Here")], names: names).count == 1)
    }

    // T-95: the swap from quick list to enriched list keeps the selection on the same window.
    @Test func AC14_swapKeepsSelectionAndOrder() {
        let cg = [Self.cg(10, 1, x: 0), Self.cg(11, 2, x: 500), Self.cg(12, 3, x: 1000)]
        let quick = WindowSwitcher.merge(cg: cg, ax: [], names: names)
        #expect(quick.map(\.id) == ["app1", "app2", "app3"])
        let full = WindowSwitcher.merge(cg: cg, ax: [Self.ax(2, x: 500, title: "Two doc")], names: names)
        #expect(full.map(\.id) == ["app1", "cg11", "app3"])
        // Selected app2 became the real window of the same app.
        #expect(WindowSwitcher.reselect(old: quick, selection: 1, new: full) == 1)
        #expect(WindowSwitcher.reselect(old: quick, selection: 2, new: full) == 2)
        // If rows before it vanish, the highlight follows the window.
        #expect(WindowSwitcher.reselect(old: quick, selection: 2, new: Array(full.dropFirst())) == 1)
        // If its own row vanishes, the nearest valid row.
        #expect(WindowSwitcher.reselect(old: quick, selection: 2, new: Array(full.prefix(2))) == 1)
    }

    // T-95 live data: apps on other Spaces, AX empty, hidden helpers: one row per app.
    static func hid(_ id: UInt32, _ pid: pid_t, _ w: CGFloat, _ h: CGFloat) -> CG {
        CG(id: id, pid: pid, frame: CGRect(x: 0, y: 0, width: w, height: h), title: "", onScreen: false)
    }
    @Test func AC14_otherSpaceAppsOneRowEach() {
        let cg = [Self.hid(1, 1, 1223, 845), Self.hid(2, 1, 500, 665), Self.hid(3, 1, 64, 64), Self.hid(4, 1, 1470, 38),
                  Self.hid(5, 1, 1470, 33), Self.hid(6, 1, 1, 1), Self.hid(7, 1, 1, 1),
                  Self.hid(8, 2, 1000, 660), Self.hid(9, 2, 500, 500), Self.hid(10, 2, 1470, 33), Self.hid(11, 2, 1470, 33),
                  Self.hid(12, 2, 1470, 33), Self.hid(13, 2, 1470, 33),
                  Self.hid(14, 3, 800, 600), Self.hid(15, 3, 500, 500)]
        let list = WindowSwitcher.merge(cg: cg, ax: [], names: names)
        #expect(list.map(\.id) == ["app1", "app2", "app3"])
        #expect(list.allSatisfy { $0.otherDesktop && $0.element == nil && $0.title == $0.app })
    }

    // T-95: AX answered 2 windows; a 500x500 off-screen helper adds nothing.
    @Test func AC14_twoAXWindowsPlusOffscreenHelperTwoRows() {
        let cg = [Self.cg(10, 1, x: 0), Self.cg(11, 1, x: 500), Self.hid(12, 1, 500, 500)]
        let list = WindowSwitcher.merge(cg: cg, ax: [Self.ax(1, x: 0, title: "A"), Self.ax(1, x: 500, title: "B")], names: names)
        #expect(list.map(\.title) == ["A", "B"])
    }

    // T-95: an AX window and its on-screen CG twin are one row.
    @Test func AC14_axWindowPlusOnscreenCGPairIsOneRow() {
        let list = WindowSwitcher.merge(cg: [Self.cg(10, 1)], ax: [Self.ax(1, x: 2, title: "Doc")], names: names)
        #expect(list.count == 1 && list[0].id == "cg10" && list[0].element != nil)
    }

    // T-95: an on-screen CG window AX did not pair is kept.
    @Test func AC14_unpairedOnscreenCGKept() {
        let list = WindowSwitcher.merge(cg: [Self.cg(10, 1), Self.cg(11, 1, x: 900)], ax: [Self.ax(1, x: 0, title: "Doc")], names: names)
        #expect(list.map(\.id) == ["cg10", "cg11"])
    }
}
