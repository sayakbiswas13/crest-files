# Vendored crates

## gpui_platform_windows 0.3.0 (Apache-2.0, licence file kept beside it)

An unchanged copy of the crates.io release except for one change, marked `RUSTY FILES PATCH` in
`src/platform.rs` (`begin_vsync_thread`), `src/vsync.rs` (`IDLE_INTERVAL`, `idle_wait`, `wake_idle`)
and `src/events.rs` (`handle_msg`):

- Upstream, the vsync thread waits on `DwmFlush` and invalidates every window on every display
  refresh, whether or not any window is on the screen. Hidden in the tray on a 144 Hz display that
  was 0.5-1% of one core, and it woke a graphics-driver thread each time.
- Here, while no window is presentable (visible, not minimized, not cloaked) the thread waits
  50 ms between looks instead, or until a window gets `WM_SHOWWINDOW`, `WM_SIZE` or
  `WM_WINDOWPOSCHANGED` (without that wake the frames after the first came up to 50 ms late:
  measured, one 77 ms gap on opening). The presentability message and the invalidation still run at that slower
  pace; the device-lost check, which wakes a graphics-driver thread, runs on every 20th look (about
  once a second) until a window is back on the screen. The first frame of a window that is shown does not wait for this thread: Windows
  sends the paint, and `draw_window` falls back when no frame signal is latched.

When GPUI is updated: copy the new release here, apply the same edits, and measure again
(numbers in `CLAUDE.md`, "Lighter while away"). Drop the patch if upstream stops pacing hidden windows.
