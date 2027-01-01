use concord_proto::ApiError;
use query::{named, View};
use serde::Serialize;

use crate::engine::control::Engine;
use crate::files::{profile_entries, read_text, resolve};
use crate::listed_profiles::{listed, Listed, ProfileKind};

type Answer<T> = Result<T, ApiError>;

#[derive(Serialize)]
pub(crate) struct Content {
    #[serde(serialize_with = "query::as_text")]
    pub id: i64,
    pub name: String,
    pub content: String,
}

fn without_text(name: &str, kind: ProfileKind) -> ApiError {
    let why = match kind {
        ProfileKind::Custom => "is a custom profile, which has no text of its own",
        ProfileKind::Url => "has not been downloaded yet, so update it first",
        ProfileKind::File => "has lost its file",
    };
    ApiError::rejected_because("no_text", format!("\"{name}\" {why}"))
}

pub(crate) fn one<'a>(all: &'a [Listed], given: &str) -> Answer<&'a Listed> {
    let id = |profile: &Listed| Some(profile.id.to_string());
    named("profile", given, all, |profile| &profile.name, id)
}

impl Engine {
    pub(crate) async fn profiles(&self, view: View) -> Answer<Vec<Listed>> {
        let listed = self.sources.state.run(|state| Ok(listed(state)?));
        Ok(view.row(listed.await?))
    }

    /// The current one unless named.
    async fn listed_as(&self, name: Option<&str>, view: View) -> Answer<Listed> {
        let mut all = self.profiles(view).await?;
        let id = match name {
            Some(name) => Some(one(&all, name)?.id),
            None => all
                .iter()
                .find(|profile| profile.current)
                .map(|found| found.id),
        };
        let at = all.iter().position(|profile| Some(profile.id) == id);
        at.map(|at| all.swap_remove(at))
            .ok_or_else(|| ApiError::rejected_because("no_profile", "There is no current profile"))
    }

    pub(crate) async fn profile_named(
        &self,
        name: Option<&str>,
        view: View,
    ) -> Answer<(i64, String)> {
        let found = self.listed_as(name, view).await?;
        Ok((found.id, found.name))
    }

    /// Whole, with its passwords and keys.
    pub(crate) async fn stored_profile(&self, name: Option<String>, view: View) -> Answer<Content> {
        let Listed { id, name, kind, .. } = self.listed_as(name.as_deref(), view).await?;
        let [entry, _] = profile_entries(id);
        let path = resolve(&self.sources.host.home, &entry);
        let content = self.sources.state.run(move |_| Ok(read_text(&path)?));
        let content = content.await?;
        Ok(Content {
            id,
            content: content.ok_or_else(|| without_text(&name, kind))?,
            name,
        })
    }
}
