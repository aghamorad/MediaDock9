# A sidebar click on the already selected route must not invalidate the shell

The section selection is a command to navigate, not a refresh command. Assigning the
same value to an unguarded published property invalidated every observer of the
application model, despite zero visible state change. SwiftUI can coalesce those
notifications in one run loop turn but a repeated click after a turn still rebuilds
work. Guard equality in the route setter, **before** assigning to the published
storage; a didSet check on an already published property is too late. Genuine
navigation still notifies observers; Rescan is a separate action.

Run `zsh scripts/test_lean_shell.sh` from the private candidate checkout on macOS
with Xcode. The fixture refuses to boot without its disposable home, stays
non-activating, denies network/child processes/actual home reads, disables machine
probes, never invokes the app's updater, and uses only the empty landing route and
troubleshooting route. It creates four hidden 980 × 760 native hosting windows,
tests no-op vs actual route changes, checks teardown, and reports separate 5s+
open/closed CPU (POSIX time) and physical memory. Synthetic repeated-selection
latency is not physical clicking, end-to-end startup, or hardware validation.
The stock retro bevel is intentionally unchanged. A one-canvas experiment matched
integer geometry but not all fractional raster samples. Do not trade changed
corner/edge pixels for a faster microbenchmark.
