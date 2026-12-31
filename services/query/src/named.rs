use concord_proto::types::Issue;
use concord_proto::{ApiError, ErrorData};

/// Its issues are the candidates, each with its name, and the id of a profile as the path.
pub const AMBIGUOUS_NAME: &str = "ambiguous_name";

/// The one that `given` names whole, by its id, or by a part no other has.
pub fn named<'a, T>(
    entity: &str,
    given: &str,
    all: &'a [T],
    name: impl Fn(&T) -> &str,
    id: impl Fn(&T) -> Option<String>,
) -> Result<&'a T, ApiError> {
    let part = given.trim().to_lowercase();
    let fits: [&dyn Fn(&T) -> bool; 3] = [
        &|one| name(one) == given,
        &|one| id(one).as_deref() == Some(given),
        &|one| !part.is_empty() && name(one).to_lowercase().contains(&part),
    ];
    for fits in fits {
        let found: Vec<_> = all.iter().filter(|one| fits(one)).collect();
        match found[..] {
            [] => {}
            [one] => return Ok(one),
            _ => {
                let issues = found.iter().map(|one| Issue {
                    path: id(one),
                    ..Issue::message(name(one))
                });
                return Err(ambiguous(entity, given, issues.collect()));
            }
        }
    }
    Err(ApiError::not_found(entity, given))
}

fn ambiguous(entity: &str, given: &str, issues: Vec<Issue>) -> ApiError {
    let listed = issues.iter().map(|issue| match &issue.path {
        Some(id) => format!("{} ({id})", issue.message),
        None => issue.message.clone(),
    });
    let listed = listed.collect::<Vec<_>>().join(", ");
    let count = issues.len();
    let message = format!("\"{given}\" fits {count} of the {entity} names: {listed}");
    let data = ErrorData::Rejected {
        issues,
        fell_back: None,
        reason: Some(AMBIGUOUS_NAME.into()),
        status: None,
    };
    ApiError::new(data, message)
}
