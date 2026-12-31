use rusqlite::types::Value;
use rusqlite::{params_from_iter, Row};
use serde::Deserialize;

use super::Usage;
use crate::queries::Empty;
use crate::Result;

/// Concord's `CORE_NAME`, the app of the connections the Core opens itself.
const CORE: &str = "concord";

#[derive(Clone, Copy, Deserialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "UsageDimension")
)]
#[serde(rename_all = "lowercase")]
pub(crate) enum Dimension {
    App,
    Domain,
    Host,
    Node,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "UsageItem"))]
pub(crate) struct Item {
    dimension: Dimension,
    name: String,
}

#[derive(Clone, Copy, Default, Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "UsageOrder"))]
#[serde(rename_all = "lowercase")]
pub(crate) enum Order {
    #[default]
    Total,
    Proxy,
    Direct,
    Up,
    Down,
    Name,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Day {
    day: i64,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Days {
    pub from: i64,
    pub to: i64,
    /// Only what passed through it.
    pub within: Option<Item>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Names {
    dimension: Dimension,
    from: i64,
    to: i64,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Ranking {
    pub dimension: Dimension,
    pub from: i64,
    pub to: i64,
    pub within: Option<Item>,
    /// A name kept holds every one, ASCII case aside.
    #[serde(default)]
    pub terms: Vec<String>,
    pub limit: Option<i64>,
    #[serde(default)]
    pub order: Order,
    #[serde(default)]
    pub ascending: bool,
}

/// An hour or a day, whether it went direct, and the bytes up and down.
type Sum = (i64, bool, i64, i64);

/// A name, the bytes up and down, and those of both that went direct.
type Rank = (String, i64, i64, i64);

impl Usage {
    pub fn recorded(&mut self, _: Empty) -> Result<bool> {
        let sql = "SELECT EXISTS (SELECT 1 FROM usage_hours)";
        Ok(self.conn()?.query_row(sql, [], |row| row.get(0))?)
    }

    pub fn hours(&mut self, of: Day) -> Result<Vec<Sum>> {
        let sql = "SELECT hour, direct, SUM(up), SUM(down) FROM usage_hours
             WHERE day = ? GROUP BY hour, direct";
        self.rows(sql, vec![of.day.into()])
    }

    pub fn days(&mut self, of: Days) -> Result<Vec<Sum>> {
        let mut values = vec![of.from.into(), of.to.into()];
        let (table, within) = match of.within {
            None => ("usage_hours", String::new()),
            Some(item) => {
                values.push(item.name.into());
                let name = self.name_of(item.dimension);
                ("usage_records", format!("AND {name} = ?"))
            }
        };
        let sql = format!(
            "SELECT day, direct, SUM(up), SUM(down) FROM {table}
             WHERE day BETWEEN ? AND ? {within} GROUP BY day, direct"
        );
        self.rows(&sql, values)
    }

    pub fn name_count(&mut self, of: Names) -> Result<i64> {
        let name = self.name_of(of.dimension);
        let sql =
            format!("SELECT COUNT(DISTINCT {name}) FROM usage_records WHERE day BETWEEN ? AND ?");
        let mut query = self.conn()?.prepare(&sql)?;
        Ok(query.query_row([of.from, of.to], |row| row.get(0))?)
    }

    pub fn ranking(&mut self, of: Ranking) -> Result<Vec<Rank>> {
        let name = self.name_of(of.dimension);
        let mut values: Vec<Value> = vec![of.from.into(), of.to.into()];
        let mut sql = format!(
            "SELECT {name}, SUM(up), SUM(down), SUM((up + down) * direct)
             FROM usage_records WHERE day BETWEEN ? AND ?"
        );
        if let Some(item) = of.within {
            sql += &format!(" AND {} = ?", self.name_of(item.dimension));
            values.push(item.name.into());
        }
        for term in of.terms {
            sql += &format!(r" AND {name} LIKE ? ESCAPE '\'");
            values.push(format!("%{}%", literal(&term)).into());
        }
        let by = match of.order {
            Order::Total => "SUM(up + down)".into(),
            Order::Proxy => "SUM((up + down) * (1 - direct))".into(),
            Order::Direct => "SUM((up + down) * direct)".into(),
            Order::Up => "SUM(up)".into(),
            Order::Down => "SUM(down)".into(),
            Order::Name => format!("{name} COLLATE NOCASE"),
        };
        let way = if of.ascending { "ASC" } else { "DESC" };
        sql += &format!(" GROUP BY {name} ORDER BY {name} = '', {by} {way}, {name} LIMIT ?");
        values.push(of.limit.unwrap_or(-1).into());
        self.rows(&sql, values)
    }

    pub(super) fn rows<T>(&mut self, sql: &str, values: Vec<Value>) -> Result<Vec<T>>
    where
        T: for<'a> TryFrom<&'a Row<'a>, Error = rusqlite::Error>,
    {
        let mut query = self.conn()?.prepare(sql)?;
        let rows = query.query_map(params_from_iter(values), |row| T::try_from(row))?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// Written into the SQL, so that it is the same expression wherever it
    /// stands in one.
    fn name_of(&self, dimension: Dimension) -> String {
        match (dimension, &self.own_app) {
            (Dimension::App, Some(own)) => {
                let own = own.replace('\'', "''");
                format!("CASE app WHEN '{CORE}' THEN '{own}' ELSE app END")
            }
            (Dimension::App, None) => "app".into(),
            (Dimension::Domain, _) => "domain".into(),
            (Dimension::Host, _) => "host".into(),
            (Dimension::Node, _) => "node".into(),
        }
    }
}

fn literal(term: &str) -> String {
    let mut literal = String::with_capacity(term.len());
    for char in term.chars() {
        if ['\\', '%', '_'].contains(&char) {
            literal.push('\\');
        }
        literal.push(char);
    }
    literal
}
