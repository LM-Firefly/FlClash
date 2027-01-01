//! What the host and the VPN extension answer alike, whoever asks.

pub mod asked;
pub mod captures;
pub mod dns;
pub mod exits;
mod find;
pub mod groups;
mod ids;
pub mod kinds;
mod named;
pub mod offered;
pub mod seen;
mod short;
pub mod status;
pub mod tailnet;
mod view;

pub use self::find::has;
pub use self::ids::as_text;
pub use self::named::{named, AMBIGUOUS_NAME};
pub use self::short::{in_all, short, shorten};
pub use self::view::{Mask, View};

/// How many are listed unless told.
pub const LISTED: usize = 100;
