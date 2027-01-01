use serde::Serializer;

/// Ids go out as text: they have more digits than a number in JSON is sure to keep.
pub fn as_text<S: Serializer>(id: &i64, to: S) -> Result<S::Ok, S::Error> {
    to.collect_str(id)
}
