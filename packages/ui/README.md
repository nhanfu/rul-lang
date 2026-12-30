# ui: a terminal user interface

A package (`package.toml`, no capability), learn-from-blood D, step U0. The API is in the header of `ui.rux`.

It takes Blood's model and fits it to Rux:

| Blood | Here |
|---|---|
| `draw` declares a frame, `on` changes the state | the program builds a tree every frame, and `switch`es on the action that `ui::key` gives |
| the engine hands control back (`Pump`), no stored callback | the program's own loop: read a byte, `ui::key`, change the state, draw |
| a view in columns of growing `Vec`s | fixed regions: 256 nodes, 8192 bytes of text, a screen of at most 200 x 60; what does not fit is counted (`ui::dropped`) |
| two layout passes without recursion | the same: sizes from the last node to the first, places from the first to the last |
| `linear struct Group` | the same: a container that is not closed is a compile error |
| actions are data | a button has an action number, and focus stays on its number from frame to frame |

`layout`, `render` and `flush` have `cost` clauses, so the proof kernel bounds the steps of one frame: 76558, 7788232
and 2220122.

`examples/checklist` is a small app. `sh rux/check_ui.sh` runs `sh rux/check_libs.sh ui` and compares the screens of the
app for some key sequences. The tests of `tests/` are `rul test` tests: hand screens, the keys, `flush`, and 600 random
trees whose screens a second reading of the layout rules (in Python) drew once. They run on a copy of the package without
its `cost` lines, because a test build has no proof; `tests/ui_proof.rux`, built by `ruxc` with the package as it is,
keeps the proof.

## Not done

The frame ABI and hosts for the web and native (U1, U2), a theme shared with a GPU, accessibility, more of a widget
kit (U3), motion, wide (CJK) and combining characters, scrolling lists, text input.
