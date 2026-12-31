//! What the MCP servers of Android and of the VPN extension have alike.

mod ended;
#[cfg(feature = "errand")]
pub mod errand;
pub mod handed;
#[cfg(feature = "serve")]
mod http;
#[cfg(feature = "serve")]
mod listen;
pub mod live;
#[cfg(feature = "serve")]
mod protocol;
pub mod stored;
pub mod tools;

#[cfg(feature = "serve")]
use std::{future::Future, net::IpAddr};

#[cfg(feature = "serve")]
use serde_json::Value as Json;

pub use self::ended::{Ended, Failed};
#[cfg(feature = "serve")]
pub use self::http::converse;
#[cfg(feature = "serve")]
pub use self::listen::{listen, At, Fault};

#[cfg(feature = "serve")]
pub type Said = Result<Vec<String>, String>;

#[cfg(feature = "serve")]
pub struct Client {
    /// Told by itself, and empty where it does not.
    pub name: String,
    pub ip: IpAddr,
    /// With which it was let in, whatever the token is by now.
    pub token: String,
}

#[cfg(feature = "serve")]
pub trait Assistant: Clone {
    const INSTRUCTIONS: &'static str;
    const LARGEST_BODY: usize;

    fn token(&self) -> String;
    fn version(&self) -> String;
    fn listed(&self) -> Vec<Json>;
    fn call(&self, name: &str, given: &Json, client: Client) -> impl Future<Output = Option<Said>>;
    fn turned_away(&self, ip: IpAddr);
    /// Of the connection, whether or not its client waited for the answer.
    fn ended(&self) -> impl Future<Output = ()>;
}
