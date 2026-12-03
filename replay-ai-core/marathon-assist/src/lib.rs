mod routes;

use godot::prelude::*;
use replay_analysis::AnalysisState;
use routes::{Pose, Routes, PIECES};
use std::sync::{Arc, Condvar, Mutex};
use std::thread::{self, JoinHandle};

struct MarathonExtension;

#[gdextension]
unsafe impl ExtensionLibrary for MarathonExtension {}

#[derive(Default)]
struct Mailbox {
    generation: u64,
    pending: Option<(AnalysisState, u32)>,
    ready: Option<Routes>,
    stopping: bool,
}

// The worker owns plain Rust data. All Godot objects and packed arrays stay on
// the main thread. At most one replacement job waits behind the running job.
type Shared = Arc<(Mutex<Mailbox>, Condvar)>;

fn run(shared: Shared) {
    let (mutex, wake) = &*shared;
    loop {
        let mut mail = wake
            .wait_while(mutex.lock().unwrap(), |m| {
                m.pending.is_none() && !m.stopping
            })
            .unwrap();
        if mail.stopping {
            return;
        }
        let generation = mail.generation;
        let (state, incoming) = mail.pending.take().unwrap();
        drop(mail);
        let routes = Routes::build(&state, incoming, || {
            let current = mutex.lock().unwrap();
            current.generation != generation || current.stopping
        });
        let mut mail = mutex.lock().unwrap();
        if generation == mail.generation {
            mail.ready = routes;
        }
    }
}

#[derive(GodotClass)]
#[class(base=RefCounted)]
struct MarathonSolver {
    shared: Shared,
    worker: Option<JoinHandle<()>>,
    base: Base<RefCounted>,
}

#[godot_api]
impl IRefCounted for MarathonSolver {
    fn init(base: Base<RefCounted>) -> Self {
        let shared = Shared::default();
        let thread_mail = Arc::clone(&shared);
        let worker = thread::Builder::new()
            .name("marathon-placement".into())
            .spawn(move || run(thread_mail))
            .unwrap();
        Self {
            shared,
            worker: Some(worker),
            base,
        }
    }
}

#[godot_api]
impl MarathonSolver {
    #[func]
    fn submit(
        &mut self,
        rows: PackedInt32Array,
        queue: PackedByteArray,
        b2b: bool,
        combo: i32,
        incoming: u32,
    ) {
        let (mutex, wake) = &*self.shared;
        let mut mail = mutex.lock().unwrap();
        mail.generation += 1;
        mail.ready = None;
        mail.pending = None;
        if rows.len() != 40
            || queue.is_empty()
            || queue
                .as_slice()
                .iter()
                .any(|&p| usize::from(p) >= PIECES.len())
        {
            godot_error!("Invalid marathon board or preview queue");
            return;
        }
        let mut state = AnalysisState {
            next: queue
                .as_slice()
                .iter()
                .map(|&p| PIECES[usize::from(p)])
                .collect(),
            use_hold: false,
            b2b,
            combo: combo.max(0) as u32,
            ..Default::default()
        };
        for (row, &mask) in state.field.iter_mut().rev().zip(rows.as_slice()) {
            for (x, cell) in row.iter_mut().enumerate() {
                *cell = mask & (1 << x) != 0;
            }
        }
        mail.pending = Some((state, incoming));
        wake.notify_one();
    }

    #[func]
    fn route_from(&self, pose: Vector3i) -> Array<Vector3i> {
        let mail = self.shared.0.lock().unwrap();
        let Some(routes) = &mail.ready else {
            return Array::new();
        };
        routes
            .path(Pose {
                x: pose.x,
                y: pose.y,
                rot: pose.z,
            })
            .into_iter()
            .map(|p| Vector3i::new(p.x, p.y, p.rot))
            .collect()
    }
}

impl Drop for MarathonSolver {
    fn drop(&mut self) {
        self.shared.0.lock().unwrap().stopping = true;
        self.shared.1.notify_one();
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}
