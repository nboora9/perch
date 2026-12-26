import Testing
@testable import Perch

/// W-13 command side: `perch-hook notify` flags (REQ-1, 2, 15, 18). The wire format is the payload dictionary.
struct AgentResultCommandTests {
    private func p(_ a: [String], env: [String: String] = [:]) -> [String: Any]? {
        AgentHookClient.notifyPayload(a, env: env, cwd: "/work/x")
    }
    private func status(_ a: [String]) -> String? { p(a)?["status"] as? String }

    @Test func test_AC1_resultTypes() {
        #expect(status(["--result", "success", "m"]) == "success")
        #expect(status(["--result", "failed", "m"]) == "failed")
        #expect(status(["--result", "needs-decision", "m"]) == "needs-decision")
        #expect(status(["--result=failed", "m"]) == "failed")
        #expect(status(["--result", " FAILED ", "m"]) == "failed")
        #expect(status(["--failed", "m"]) == "failed")
        #expect(status(["--needs", "m"]) == "needs-decision")
        #expect(status(["m"]) == "success")
        #expect(status(["--started"]) == "started")
        #expect(status(["--working"]) == "started")
        #expect(status(["--error", "m"]) == "failed")
        #expect(status(["--waiting", "m"]) == "needs-decision")
    }

    @Test func test_AC1_lastFlagWinsAndFields() {
        #expect(status(["--failed", "--result", "success", "m"]) == "success")
        #expect(status(["--result", "success", "--needs", "m"]) == "needs-decision")
        let out = p(["--title", "Deploy", "It", "broke", "--result", "failed"])!
        #expect(out["message"] as? String == "It broke")
        #expect(out["title"] as? String == "Deploy")
        #expect(out["cwd"] as? String == "/work/x")
        #expect(p(["m"])?["title"] == nil)
    }

    @Test func test_AC2_unknownTypeSendsOnlyUnknown() {
        for args in [["--result", "banana", "secret text"], ["--result"], ["--result="], ["--result=banana", "x"]] {
            let out = p(args)!
            #expect(out["status"] as? String == "unknown")
            #expect(out.keys.sorted() == ["status"])
        }
        #expect(status(["--result", "banana", "--result", "failed"]) == "failed")
    }

    @Test func test_AC15_oldFlagsStillAccepted() {
        let out = p(["--title", "Perch team", "message"])!
        #expect(out["status"] as? String == "success" && out["title"] as? String == "Perch team")
        #expect(p(["--failed"]) != nil && p(["--needs"]) != nil && p(["--started"]) != nil)
    }

    @Test func test_AC18_perchNotifyOff() {
        for args in [["--result", "success", "m"], ["--result", "failed", "m"], ["--result", "needs-decision", "m"], ["--result", "banana"], ["--started"], ["m"]] {
            #expect(p(args, env: ["PERCH_NOTIFY": "off"]) == nil)
        }
        for v in ["on", "0", "OFF", "", "Off"] { #expect(p(["m"], env: ["PERCH_NOTIFY": v]) != nil) }
        #expect(p(["m"], env: ["OTHER": "off"]) != nil)
    }
}
