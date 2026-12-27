# Console updates were invalidating the shell and losing the live tail

The outer app model forwarded every change to the command runner, including
an output-only message. Only a busy/idle transition changes the unrelated
shell buttons. Observe those two states in the app model and observe the
runner directly in the console. Keep copy/export actions reading fresh state
at invocation. The console keeps its original styles, selectable text,
retention and controls. Follow the newest entry identity, not the row count:
when a 5,000-entry history rolls over the count is constant.

**Repeat:** run `zsh scripts/test_lean_console.sh` from the exact candidate.
The harness mounts the real console offscreen with a disposable preference
suite and HOME, disabled machine probes, network/forks and private-library
reads denied. It injects synthetic published fields in a temporary test-only
copy of CommandRunner, never running a provider, shell command, or App scene.
To compare both source trees, run the *candidate* script with the path to the
separate clean baseline checkout. The baseline intentionally fails twelve
of twenty-four assertions across four native host lifetimes. After a rollover,
the scroll view remained 79,832pt from the bottom before the fix and 10pt
afterward (the bottom padding). For 64 non-busy detail changes, unrelated
model broadcasts went from 64 to zero; two genuine busy/idle transitions
still notified, all 5,000 retained entries were preserved and all four
hidden hosts released. No total console speed, whole-app RAM, native mouse
selection, accessibility or installed foreground acceptance is claimed.
