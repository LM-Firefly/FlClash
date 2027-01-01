use serde_json::{json, Value as Json};

use crate::{in_all, short};

const CHANGED: &str = "The permission has just changed. Ask again.";

/// What whoever asks may see of what holds links.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum View {
    Whole,
    Masked,
}

pub trait Mask {
    fn masked(self) -> Self;
}

impl Mask for String {
    fn masked(self) -> Self {
        short(&self)
    }
}

impl<T: Mask> Mask for Option<T> {
    fn masked(self) -> Self {
        self.map(T::masked)
    }
}

impl<T: Mask> Mask for Vec<T> {
    fn masked(self) -> Self {
        self.into_iter().map(T::masked).collect()
    }
}

impl View {
    /// Before a search, a count or a name sees it, or what is hidden could be guessed at.
    pub fn row<T: Mask>(self, row: T) -> T {
        match self {
            View::Whole => row,
            View::Masked => row.masked(),
        }
    }

    /// All that a tool says, which is JSON and then a long text of its own. `self` is what it was
    /// made for and `now` what holds as it is given, for the user may have taken it back since.
    pub fn said(
        self,
        now: View,
        reads: bool,
        said: Result<Vec<String>, String>,
    ) -> Result<Vec<String>, String> {
        let is_taken_back = self == View::Whole && now == View::Masked;
        if self == View::Whole && !is_taken_back {
            return said;
        }
        if is_taken_back && reads {
            return Err(CHANGED.into());
        }
        let mut texts = said.map_err(|why| short(&why))?;
        if let Some(first) = texts.first_mut() {
            *first = match serde_json::from_str(first) {
                Ok(told) if is_taken_back => outcome(told).to_string(),
                Ok(told) => in_all(told).to_string(),
                Err(_) => short(first),
            };
        }
        if is_taken_back {
            texts.truncate(1);
        }
        Ok(texts)
    }
}

fn outcome(mut told: Json) -> Json {
    if told["saved"].is_null() {
        return in_all(told);
    }
    let mut kept = json!({});
    for name in ["saved", "in_effect", "why_not"] {
        if let Some(value) = told.get_mut(name) {
            kept[name] = value.take();
        }
    }
    in_all(kept)
}
