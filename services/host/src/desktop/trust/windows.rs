use concord_proto::ApiError;

use super::{failed, Ca, Trust, TrustCheck};
use crate::desktop::platform::{Platform, RootStep};

pub(super) async fn check<P: Platform>(platform: &P, ca: &Ca) -> Result<TrustCheck, ApiError> {
    let trust = match holds(platform, ca).await? {
        true => Trust::Ready,
        false => Trust::NotInstalled,
    };
    Ok(trust.into())
}

pub(super) async fn holds<P: Platform>(platform: &P, ca: &Ca) -> Result<bool, ApiError> {
    let found = platform.root_store(RootStep::Find, ca.der.to_vec()).await;
    found.map_err(|error| ApiError::internal(format!("the root store: {error}")))
}

/// Has the system ask the user, who may refuse.
pub(super) async fn install<P: Platform>(platform: &P, ca: &Ca) -> Option<ApiError> {
    let added = platform.root_store(RootStep::Add, ca.der.to_vec()).await;
    let error = added.err()?;
    platform.log(&format!("add the CA to the root store: {error}"));
    Some(failed(error.to_string()))
}

pub(super) async fn remove<P: Platform>(platform: &P, ca: &Ca) {
    let removed = platform.root_store(RootStep::Remove, ca.der.to_vec()).await;
    if let Err(error) = removed {
        platform.log(&format!("remove the CA from the root store: {error}"));
    }
}
