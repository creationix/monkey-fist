# Where things stand

Updated on 2026-12-23. This is the list to pick up from. Remove items as they're done.

## State of main

- main is the published game (https://monkey-fist.revision.site/web/), last
  released as v1.3.0. Since then main has only had the Encantis 0.8, 0.8.1 and
  0.9.0 migrations (smaller wasm, the same play: the differential check found no
  differences in 20,000 cases and the Journey is byte for byte the same) and doc updates. No
  release is needed for those alone.
- Since 2026-12-23 main also has shared levels and the apps' feedback (below),
  which no release carries yet: the web game has them at once, the apps from
  the next release.
- Undo is unlimited and gives its tap back, and a tap on a rope that can't move is
  free. The apps get this with the next release. Plays logged with `v` 2 are scored
  this way; `v` 1 charged for both.
- On 2026-12-23 the whole web suite passed against the branch's session: 128
  tests, browser tests included (web/README.md says how to run them).

## Open work

1. **Issue #23, a way to know a level isn't stuck.** "Possibly knotted" now
   shows when the search runs out of budget (a1cd142). Still open: the guarded
   mode the issue asks for, a spinner while the solver looks for a way out that
   settles into a green check or a red cross, each with a soft sound.
2. **Store release.** The plan: finish testing on our own devices, then iOS
   TestFlight and a Google Play closed test together. A new Play account needs
   12 testers opted in for 14 days before a public release. CI
   builds the apps only on version tags or when run by hand
   (`.github/workflows/native-builds.yml`). The listing is in
   `flutter/store/google-play/`, and the tester and feedback pages are
   `testers/` and `feedback/`.
3. **Shared levels and feedback.** Finished Journey levels go to the `plays`
   table: from the web until someone turns that off, from the apps only after a
   yes, which test builds ask for (Tim's decisions, so the game can be sold to
   children). `testing.json` lists the Android builds that are in testing: take
   one off before promoting it. Feedback is answers to pick, with no text box, and
   goes to Tim's revision inbox. Read the plays with
   `node agent.mjs --sql monkey-fist plays '{"after": 0}'`. Still open:
   - Before a store release, Tim answers Play Console's Data safety and Families
     questions again, and Apple's privacy labels: `flutter/store/google-play/listing.md`
     says what the apps can send now.
   - The apps label what they send `store` or `test` by where they were
     installed from. Only a hand-installed copy has been seen on a device; check
     a TestFlight build and a Play test track when there is one.
   - Nothing reads the plays yet: a replay, or a report of where players get
     stuck, is the point of having them.
4. **Small cleanups.** Several Encantis modules keep their own copy of the same
   small table and equality helpers. They could share one in `encantis/src/lib/`
   if the bytes stay the same or shrink.
5. **Encantis feedback.** Some clearer forms of code were left out of the core
   because they compiled larger than the hand-written form. Each was reported to
   the Encantis project with a repro (one is on creationix/encantis#625). When
   a fix lands, try that form again.
   Clarity counts, not only size.
6. **Encantis 0.9.1** is out and is the `encantis` on the PATH; the build pins
   0.9.0 (`encantis/versions`), which is still installed as `encantis-0.9.0`.
   Moving the pin is Tim's call.

## Checks for an Encantis change

The generator must make the same boards and play the same way. Bytes can
change, behaviour can't.

- `encantis/build.sh`: every module's inline tests.
- `node --test encantis/tests/*.test.cjs` and the web tests that don't use
  a browser.
- A differential run: 20,000 random cases against a reference wasm,
  plus every Journey board from the C and the wasm builds. The scripts aren't
  in the repository: they're on the build server in `~/work/mf-081-tools/`
  (`verify.sh <tree>`, and `sizes.sh` for each module's size).
- The browser tests against the branch's preview address.

## Old branches

None of these are merged, and none needs to be. Delete them when you're sure
of that.

| Branch | Where | What it is |
|---|---|---|
| `android-auto` | local only | Android Auto and Automotive: lets the game run on a car screen while parked, a 9-line manifest change. The only one worth finishing; test it on a car head unit or the Android Auto emulator first. |
| `claude/encantis-fmt` | local only | `encantis fmt` over the core from 0.5's days. Out of date; rerun the formatter instead. |
| `claude/hint-like-solve` | local only | One route budget for hints and auto-solve, and `knotted()`. main has both now. |
| `ios-swift`, `android-kotlin` | GitHub and local | The native ports, paused once Flutter was chosen. `ios-swift` has REPORT.md on why. |
| `claude/moonbit-port` | GitHub and local | The MoonBit generator, which the Encantis one replaced. |
| `claude/zealous-goodall-ec14tb` | GitHub | A work-in-progress weave from 2026-11-13. It went in later in a different form. Don't deploy it. |
