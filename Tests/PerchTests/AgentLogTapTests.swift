import Testing

/// Every suite that sets the global `AgentLog.tap` is nested here. `.serialized` on a parent runs its
/// children one at a time, so one suite never overwrites or clears another's tap.
@Suite("Agent log taps", .serialized)
enum AgentLogTapTests {}
