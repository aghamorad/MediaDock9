# Console publication storm

A benign synthetic text process emitting 7,000 lines exceeded 9,000 observable
console publications per turn, including temporary over-limit snapshots.
Every line invalidated the entire retained array twice after reaching its
existing history limit. Keep the existing 5,000 displayed and 2,000 diagnostic
history limits and redaction, but publish each already bounded read chunk
as a coherent pair of final snapshots, never a transient over-limit array.
No command launch, extractor, account, provider, or file-path behavior changes.

Regression: compile and run tests/runtime/ConsolePublication.swift with only
the existing generic runtime dependencies in a fresh, offline sandbox. It
runs /usr/bin/awk solely to produce invented text, checks exact order and
final retained history, diagnostic suffix, private marker refusal, bounded
snapshot and publication count. Record POSIX process CPU, actual elapsed
time, main actor heartbeat, and independently measured physical footprint.
Do not claim zero RAM or a whole-app/device/provider performance result.
