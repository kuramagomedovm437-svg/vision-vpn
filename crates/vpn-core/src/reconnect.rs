/// Failure accounting for the control-plane health loop.
///
/// The data plane (sing-box) re-dials on its own; this tracker exists for the
/// case where the outbound is alive but the server stopped passing traffic
/// (Wi-Fi -> LTE handover, ISP-side RST storms). After `threshold` consecutive
/// failed probes the caller restarts the engine.
#[derive(Debug, Clone, Copy)]
pub struct HealthTracker {
    failures: u32,
    threshold: u32,
}

impl HealthTracker {
    pub fn new(threshold: u32) -> Self {
        Self {
            failures: 0,
            threshold: threshold.max(1),
        }
    }

    /// Returns `true` exactly once per run of failures, when a restart is due.
    pub fn record(&mut self, ok: bool) -> bool {
        if ok {
            self.failures = 0;
            return false;
        }
        self.failures += 1;
        if self.failures >= self.threshold {
            self.failures = 0;
            true
        } else {
            false
        }
    }

    pub fn failures(&self) -> u32 {
        self.failures
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn restarts_after_threshold_only() {
        let mut t = HealthTracker::new(3);
        assert!(!t.record(false));
        assert!(!t.record(false));
        assert!(t.record(false));
        assert_eq!(t.failures(), 0);
        assert!(!t.record(false));
    }

    #[test]
    fn success_resets_failures() {
        let mut t = HealthTracker::new(2);
        assert!(!t.record(false));
        assert!(!t.record(true));
        assert!(!t.record(false));
        assert!(t.record(false));
    }

    #[test]
    fn zero_threshold_still_requires_one_failure() {
        let mut t = HealthTracker::new(0);
        assert!(t.record(false));
    }
}
