# 0001: Stay on AppKit, no GPUI port

Date: 2026-12-18. Status: accepted.

## Context

GPUI (https://gpui.rs/, Zed's GPU-rendered Rust UI framework) was evaluated as a
replacement for the AppKit front end. Its main gain is cross-platform support
(macOS, Windows, Linux). Costs: a Zig-to-Rust rewrite or FFI layer, likely worse
cold start (GPU device and font atlas setup, larger binary), loss of native
NSVisualEffectView and system text input, rebuilt focus/activation handling,
and pre-1.0 API churn. Rendering throughput is not a bottleneck: few rows are
visible and cost sits in search.

## Decision

Stay on AppKit. No GPUI work. Cross-platform is not a goal.

## Consequences

- Startup latency and native macOS feel remain the priorities.
- Revisit only if Linux or Windows support becomes a real goal; then prefer a
  thin front end over the plain-Zig core (`menu`, `search`, `accept`, `ipc`),
  as terminal mode already does, and measure with `just startup-bench`.
