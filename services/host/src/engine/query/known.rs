//! What is true now, whatever was visited.

use std::collections::BTreeMap;
use std::sync::Arc;

use concord_proto::types::RuleList;
use concord_proto::ApiError;
use query::asked::Destination;
use query::seen::{ListedRule, Route, Rules};
use query::status::{Failure, Picked, Profile, Status, Switch};
use query::{View, LISTED};
use serde_json::json;

use super::added::added;
use super::{Answer, Asker, Empty, Period, Search, Traffic, Used, UsedBy, UsedOn};
use crate::engine::control::Engine;
use crate::run::status::{now, Applied, RunFailure, Takeover};
use crate::updates::no_core;
use crate::usage::day::local;
use crate::usage::queries::{Days, Order, Ranking};

const HOUR: i64 = 3_600_000;
const LONGEST: u32 = 3660;

impl From<&RunFailure> for Failure {
    fn from(why: &RunFailure) -> Self {
        let code = why.code.as_deref().unwrap_or("unknown");
        let fault = why.fault.as_ref().map(|fault| &fault.message);
        let message = why.message.as_ref().or(fault);
        Failure {
            code: code.to_owned(),
            message: message.map_or(code, String::as_str).to_owned(),
        }
    }
}

impl From<&Takeover> for Switch {
    fn from(takeover: &Takeover) -> Self {
        match takeover {
            Takeover::Off => Switch::Off,
            Takeover::Pending => Switch::Pending,
            Takeover::On => Switch::On,
            Takeover::Failed { .. } => Switch::Failed,
        }
    }
}

/// The first and the last of so many days. Counted from noon, which no change of the clocks
/// moves into another day.
fn within(days: u32) -> (i64, i64) {
    let now = now() as i64;
    let (today, hour) = local(now);
    let days = i64::from(days.clamp(1, LONGEST)) - 1;
    let (first, _) = local(now + (12 - hour - 24 * days) * HOUR);
    (first, today)
}

fn iso(day: i64) -> String {
    let (year, month, day) = (day / 10_000, day / 100 % 100, day % 100);
    format!("{year:04}-{month:02}-{day:02}")
}

impl Engine {
    pub(in crate::engine) async fn status(self: &Arc<Self>, _: Asker, _: Empty) -> Answer<Status> {
        let (settings, _) = self.sources.shown()?;
        let mode = settings.patch().text("mode");
        let profiles = self.profiles(View::Whole).await?;
        let current = profiles.iter().find(|profile| profile.current);
        let node = async {
            let core = self.sources.relay.caller().filter(|_| mode != "direct")?;
            let (_, listing) = self.listing(&core).await.ok()?;
            let group = *listing.shown(mode).first()?;
            let name = listing.selected(group).to_owned();
            let group = group.name.clone();
            (!name.is_empty()).then_some(Picked { group, name })
        };
        let node = node.await;
        let run = self.core.run();
        let look = || (run.is_settled(), run.listening().mark().0);
        let before = look();
        let status = run.shown().status();
        let settled = before.0 && !status.applying && look() == before;
        let run = status;
        let tun_error = match &run.tun {
            Takeover::Failed { why } => Some(why.into()),
            _ => None,
        };
        let tun = match &run.tun {
            // That the Core may have one, which a stop leaves as it is.
            Takeover::On if !run.running => Switch::Off,
            tun => tun.into(),
        };
        let refused = run.not_started.or(run.not_applied);
        let refused = refused.as_ref().map(Failure::from);
        let error = run.stopped_by.as_ref().map(Failure::from).or(refused);
        let has_config = !matches!(run.applied, Applied::Nothing | Applied::Fallback);
        Ok(Status {
            settled: Some(settled),
            running: run.running,
            ready: run.ready && has_config,
            suspended: Some(run.suspended),
            version: self.sources.host.build.clone(),
            started_at: run.started_at,
            profile: current.map(Profile::from),
            mode: mode.to_owned(),
            node,
            tun: Some(tun),
            tun_error: Some(tun_error),
            system_proxy: Some((&run.proxy).into()),
            error,
        })
    }

    pub(in crate::engine) async fn rules(self: &Arc<Self>, by: Asker, of: Search) -> Answer<Rules> {
        let view = by.sees(self)?;
        let core = self.sources.relay.caller().ok_or_else(no_core)?;
        let list = core.call("rule.list", "{}").result::<RuleList>().await?;
        let rules = (0..).zip(list.rules);
        let state = &self.sources.state;
        let mut all_added = state.run(|state| Ok(added(state)?)).await?;
        let rules = rules.map(|(index, rule)| {
            let mut listed = ListedRule::of(index, rule);
            listed.added = all_added.of(&listed);
            view.row(listed)
        });
        let search = of.search.as_deref();
        let mut rules: Vec<_> = rules.filter(|rule| rule.has(search)).collect();
        let total = rules.len();
        rules.truncate(of.limit.unwrap_or(LISTED));
        Ok(Rules { total, rules })
    }

    pub(in crate::engine) async fn route(
        self: &Arc<Self>,
        _: Asker,
        to: Destination,
    ) -> Answer<Route> {
        let core = self.sources.relay.caller().ok_or_else(no_core)?;
        let to = to.place();
        let to = to.map_err(|why| ApiError::rejected_because("invalid_address", why))?;
        let found = core.call("rule.match", &json!(to).to_string());
        Ok(Route::of(to, found.result().await?))
    }

    pub(in crate::engine) async fn traffic(
        self: &Arc<Self>,
        _: Asker,
        of: Period,
    ) -> Answer<Traffic> {
        let (settings, _) = self.sources.shown()?;
        let (from, to) = within(of.days.unwrap_or(1));
        let limit = of.limit.unwrap_or(LISTED);
        let read = self.sources.usage.run(move |usage| {
            let within = None;
            let sums = usage.days(Days { from, to, within })?;
            let ranked = of.by.map(|dimension| {
                usage.ranking(Ranking {
                    dimension,
                    from,
                    to,
                    within: None,
                    terms: vec![],
                    limit: i64::try_from(limit).ok(),
                    order: Order::Total,
                    ascending: false,
                })
            });
            Ok((sums, ranked.transpose()?))
        });
        let (sums, ranked) = read.await?;
        let (mut total, mut direct) = (Used::default(), Used::default());
        let mut days = BTreeMap::<i64, Used>::new();
        for (day, is_direct, upload, download) in sums {
            total.add(upload, download);
            days.entry(day).or_default().add(upload, download);
            if is_direct {
                direct.add(upload, download);
            }
        }
        let days = days.into_iter().map(|(day, used)| UsedOn {
            day: iso(day),
            upload: used.upload,
            download: used.download,
        });
        let ranking = ranked.map(|ranked| {
            let ranked = ranked.into_iter();
            let ranked = ranked.map(|(name, upload, download, _)| UsedBy {
                name,
                upload,
                download,
            });
            ranked.collect()
        });
        Ok(Traffic {
            recorded: settings.records_usage(),
            from: iso(from),
            to: iso(to),
            total,
            direct,
            days: days.collect(),
            ranking,
        })
    }
}

impl Used {
    fn add(&mut self, upload: i64, download: i64) {
        self.upload += upload;
        self.download += download;
    }
}
