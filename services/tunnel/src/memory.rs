//! What the extension on an iPhone may take before the system ends it.

const MIB: u64 = 1 << 20;

/// The Core works to this, and closes its connections once only `MARGIN` is left of it.
#[cfg(target_os = "ios")]
pub(crate) const LIMIT: u64 = 50 * MIB;
pub(crate) const MARGIN: u64 = 5 * MIB;

pub(crate) fn is_short(left: u64) -> bool {
    left <= MARGIN
}
