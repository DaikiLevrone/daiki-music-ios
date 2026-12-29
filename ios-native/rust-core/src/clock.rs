use std::time::{Duration,Instant};
pub struct Elsewhere {
    pub playing: bool,
    /// Where the song was at `at`. It's counted on from there, at `speed`, while it plays.
    pub pos: Duration,
    pub at: Instant,
    /// Zero while it isn't known.
    pub length: Duration,
    pub speed: f32,
    pub volume: f32,
}
impl Elsewhere {
    pub fn position(&self, now: Instant) -> Duration {
        let on = if self.playing { now.saturating_duration_since(self.at).mul_f32(self.speed.max(0.0)) } else { Duration::ZERO };
        let pos = self.pos + on;
        if self.length.is_zero() { pos } else { pos.min(self.length) }
    }
}