use std::marker::PhantomData;

use serde::Serialize;
use serde_json::json;

#[cfg(test)]
pub(crate) use spec::{CommandSpec, SchemaOf, StreamSpec, TopicSpec};

/// Writes `find`, and for the interface that is written for the app `specs`.
/// Without an answer a command is one that `tell` takes, else one for `ask`.
macro_rules! commands {
    ($($(#[$on:meta])? $name:literal: $params:ty $(=> $answer:ty)? = $act:expr;)*) => {
        pub(super) fn find(name: &str) -> Option<crate::engine::control::Command> {
            Some(match name {
                $($(#[$on])? $name => crate::api::commands!(@act $params, $($answer,)? $act),)*
                _ => return None,
            })
        }

        #[cfg(test)]
        pub(crate) fn specs() -> Vec<crate::api::CommandSpec> {
            vec![$(crate::api::CommandSpec {
                name: $name,
                params: |all| all.subschema_for::<$params>(),
                answer: |all| all.subschema_for::<crate::api::commands!(@answer $($answer)?)>(),
            }),*]
        }
    };
    (@act $params:ty, $answer:ty, $act:expr) => {
        crate::engine::control::ask::<$params, $answer, _>($act)
    };
    (@act $params:ty, $act:expr) => {
        crate::engine::control::tell::<$params>($act)
    };
    (@answer $answer:ty) => { $answer };
    (@answer) => { () };
}
pub(crate) use commands;

pub(crate) struct Topic<T> {
    name: &'static str,
    of: PhantomData<fn(&T)>,
}

impl<T: Serialize> Topic<T> {
    pub const fn new(name: &'static str) -> Self {
        let of = PhantomData;
        Topic { name, of }
    }

    pub fn showing(&self, value: &T) -> (&'static str, String) {
        (self.name, json!(value).to_string())
    }
}

/// The client hears `S` once, then an `E` each time.
pub(crate) struct Stream<S, E> {
    pub name: &'static str,
    of: PhantomData<fn() -> (S, E)>,
}

impl<S: Serialize, E: Serialize> Stream<S, E> {
    pub const fn new(name: &'static str) -> Self {
        let of = PhantomData;
        Stream { name, of }
    }

    pub fn snapshot(&self, value: &S) -> Vec<u8> {
        serde_json::to_vec(value).expect("a snapshot has text keys")
    }

    pub fn event(&self, value: &E) -> Vec<u8> {
        serde_json::to_vec(value).expect("an event has text keys")
    }
}

#[cfg(test)]
mod spec {
    use schemars::{JsonSchema, Schema, SchemaGenerator};
    use serde::Serialize;
    use serde_json::{json, Value as Json};

    pub(crate) type SchemaOf = fn(&mut SchemaGenerator) -> Schema;

    #[derive(Clone)]
    pub(crate) struct CommandSpec {
        pub name: &'static str,
        pub params: SchemaOf,
        pub answer: SchemaOf,
    }

    #[derive(Clone)]
    pub(crate) struct TopicSpec {
        pub name: &'static str,
        pub value: SchemaOf,
        pub initial: Option<Json>,
    }

    /// Without a snapshot that is `()`.
    #[derive(Clone)]
    pub(crate) struct StreamSpec {
        pub name: &'static str,
        pub snapshot: SchemaOf,
        pub event: SchemaOf,
    }

    impl<T: Default + JsonSchema + Serialize> super::Topic<T> {
        pub fn spec(&self) -> TopicSpec {
            TopicSpec {
                name: self.name,
                value: |all| all.subschema_for::<T>(),
                initial: Some(json!(T::default())),
            }
        }
    }

    impl<S: JsonSchema, E: JsonSchema> super::Stream<S, E> {
        pub fn spec(&self) -> StreamSpec {
            StreamSpec {
                name: self.name,
                snapshot: |all| all.subschema_for::<S>(),
                event: |all| all.subschema_for::<E>(),
            }
        }
    }
}
