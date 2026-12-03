# Replay AI Core

This workspace uses Cold Clear to analyze replays and guide live marathon placements.

It keeps only the parts needed to:

- evaluate a played placement,
- compare the score with the previous step,
- rank all legal current placements,
- recommend a short AI plan from a board, hold piece, and next queue.

## Crates

- `libtetris`: board, pieces, movement search, locking, line clear, T-spin, combo, B2B, garbage.
- `opening-book`: required by `cold-clear`; optional for opening book suggestions.
- `bot`: Cold Clear search and evaluation logic.
- `replay-analysis`: thin API wrapper for replay analysis use.
- `marathon-assist` exposes the live placement solver to Godot as a GDExtension.

## Live marathon assistance

The placement guide and automatic placement share one Rust worker per game. Each new piece
or hold replaces the pending board snapshot. Cold Clear searches the visible queue with the
current piece kept in play. The worker then maps legal moves from each possible active pose
to the highest-ranked reachable landing. Godot asks for a route from the player's actual
position after three seconds of play and uses the normal game lock and scoring routines.

Build the extension with `cargo build --release --locked -p marathon-assist` from this workspace.
The platform libraries and their Godot resource paths are listed in
[`bin/marathon_assist.gdextension`](bin/marathon_assist.gdextension). The macOS library is universal.

## Main API

Use `replay_analysis::AnalysisState` as input state.

Important functions:

- `score_placement(state, played, previous_score, weights)`
- `rank_current_moves(state, previous_score, weights)`
- `recommend_plan(state, weights, think_nodes, incoming_garbage, max_steps)`

## License

This extraction includes Cold Clear code and remains under MPL-2.0.
Keep `LICENSE` with redistributed copies. If you modify MPL-covered source files and distribute
the result, provide the modified source files under MPL-2.0.
