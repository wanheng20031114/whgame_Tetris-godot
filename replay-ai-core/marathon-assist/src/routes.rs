use cold_clear::evaluation::{Evaluator, Standard};
use libtetris::{Piece, RotationState};
use replay_analysis::{godot_placement, make_board, search_move, AnalysisState};
use std::cmp::Reverse;
use std::collections::{HashMap, HashSet, VecDeque};

const SEARCH_NODES: u32 = 1_200;
const ROTATIONS: [RotationState; 4] = [
    RotationState::North,
    RotationState::East,
    RotationState::South,
    RotationState::West,
];
pub const PIECES: [Piece; 7] = [
    Piece::I,
    Piece::O,
    Piece::T,
    Piece::S,
    Piece::Z,
    Piece::J,
    Piece::L,
];

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct Pose {
    pub x: i32,
    pub y: i32,
    pub rot: i32,
}

impl Pose {
    // Reverse only moves which the game can also play without a wall kick.
    // Exploring upward first favors lining up in the air before descending.
    fn predecessors(self) -> [Self; 6] {
        [
            Self {
                y: self.y - 1,
                ..self
            },
            Self {
                x: self.x - 1,
                ..self
            },
            Self {
                x: self.x + 1,
                ..self
            },
            Self {
                rot: (self.rot + 1) % 4,
                ..self
            },
            Self {
                rot: (self.rot + 3) % 4,
                ..self
            },
            Self {
                rot: (self.rot + 2) % 4,
                ..self
            },
        ]
    }
}

pub struct Routes(HashMap<Pose, Pose>);

impl Routes {
    pub fn build(
        state: &AnalysisState,
        incoming: u32,
        cancelled: impl Fn() -> bool,
    ) -> Option<Self> {
        let weights = Standard::default();
        let preferred = search_move(state, &weights, SEARCH_NODES, incoming, &cancelled)
            .map(|(suggestion, _)| suggestion.expected_location);
        let piece = state.next[0];
        let mut board = make_board(state);
        board.advance_queue();
        let mut legal = HashSet::new();
        let mut landings = Vec::new();
        for (rot, &rotation) in ROTATIONS.iter().enumerate() {
            if cancelled() {
                return None;
            }
            // A vertical I may have its Godot pivot one column outside the well.
            for x in -1..10 {
                // The game allows kicked pieces to protrude above the hidden buffer.
                for y in -4..40 {
                    let pose = Pose {
                        x,
                        y,
                        rot: rot as i32,
                    };
                    let placement = godot_placement(piece, rotation, x, y);
                    let cells = placement.cells();
                    if cells
                        .iter()
                        .any(|&(x, y)| !(0..10).contains(&x) || (y < 40 && board.occupied(x, y)))
                    {
                        continue;
                    }
                    legal.insert(pose);
                    if !cells
                        .iter()
                        .any(|&(x, y)| y <= 40 && board.occupied(x, y - 1))
                    {
                        continue;
                    }
                    if cells.iter().any(|&(_, y)| y >= 40) {
                        // Godot clips these cells on lock. Prefer any fully in-bounds landing.
                        landings.push(((false, false, i32::MIN), pose));
                        continue;
                    }
                    let mut after = board.clone();
                    let lock = after.lock_piece(placement);
                    let (value, reward) = weights.evaluate(&lock, &after, 0, piece);
                    let preferred = preferred.is_some_and(|best| best.same_location(&placement));
                    landings.push((
                        (!lock.locked_out, preferred, value.value() + reward.value()),
                        pose,
                    ));
                }
            }
        }

        // Flood backwards from the best destinations. Each legal pose is visited once,
        // so a player can change columns, rotate or soft-drop while the search runs.
        // Equal-score destinations share a flood to choose the shortest legal route.
        landings.sort_by_key(|(score, _)| Reverse(*score));
        let mut next = HashMap::new();
        let mut frontier = VecDeque::new();
        for group in landings.chunk_by(|a, b| a.0 == b.0) {
            for &(_, target) in group {
                if legal.remove(&target) {
                    next.insert(target, target);
                    frontier.push_back(target);
                }
            }
            while let Some(to) = frontier.pop_front() {
                for from in to.predecessors() {
                    if legal.remove(&from) {
                        next.insert(from, to);
                        frontier.push_back(from);
                    }
                }
            }
        }
        Some(Self(next))
    }

    pub fn path(&self, start: Pose) -> Vec<Pose> {
        let mut path = Vec::new();
        let mut pose = start;
        while let Some(&next) = self.0.get(&pose) {
            path.push(pose);
            if next == pose {
                break;
            }
            pose = next;
        }
        path
    }
}
