///|
/// Placeholder adapters for later backends. First vertical slice uses
/// append-log probe only; these stubs document the extension points.
#derive(Eq, Debug)
pub(all) enum FileProbeStub {
  /// Probe whether an expected write/append fingerprint is present exactly once.
  NotImplemented
}

///|
#derive(Eq, Debug)
pub(all) enum McpProbeStub {
  /// Probe via MCP idempotency / query endpoint.
  NotImplemented
}

///|
pub fn file_probe_stub(_path : String, _fingerprint : String) -> ProbeResult {
  StillUnknown
}

///|
pub fn mcp_probe_stub(_query : String) -> ProbeResult {
  StillUnknown
}
