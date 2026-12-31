//! What the Core's resolver answered.

use concord_proto::types::{DnsQueryParams, DnsQueryResult};
use serde::Serialize;

#[derive(Serialize)]
pub struct Answered {
    pub rcode: String,
    pub answers: Vec<Record>,
}

#[derive(Serialize)]
pub struct Record {
    pub name: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub ttl: u32,
    pub data: String,
}

/// The Core knows the types of record only in capitals.
pub fn asked(name: String, kind: Option<String>) -> DnsQueryParams {
    DnsQueryParams {
        name,
        qtype: kind.map(|kind| kind.trim().to_uppercase()),
    }
}

impl Answered {
    pub fn of(result: DnsQueryResult) -> Self {
        let answers = result.answers.into_iter().map(|record| Record {
            name: record.name,
            kind: record.type_name,
            ttl: record.ttl,
            data: record.data,
        });
        Answered {
            rcode: result.rcode_name,
            answers: answers.collect(),
        }
    }
}
