/// Whether `part` is in one of `texts`, in either case. Without one, any will do.
pub fn has<'a>(part: Option<&str>, texts: impl IntoIterator<Item = &'a str>) -> bool {
    let Some(part) = part.map(str::to_lowercase) else {
        return true;
    };
    let mut texts = texts.into_iter();
    texts.any(|text| text.to_lowercase().contains(&part))
}

pub fn destination(address: &str) -> Option<(&str, u16)> {
    let address = address.trim();
    let (usual, rest) = match address.split_once("://") {
        Some(("http" | "ws", rest)) => (80, rest),
        Some((_, rest)) => (443, rest),
        None => (443, address),
    };
    let place = rest.split(['/', '?', '#']).next()?.rsplit('@').next()?;
    let (host, port) = match place.strip_prefix('[') {
        Some(rest) => {
            let (host, port) = rest.split_once(']')?;
            (host, port.strip_prefix(':'))
        }
        None if place.matches(':').count() > 1 => (place, None),
        None => match place.split_once(':') {
            Some((host, port)) => (host, Some(port)),
            None => (place, None),
        },
    };
    let port = port.map_or(Some(usual), |port| port.parse().ok())?;
    (!host.is_empty()).then_some((host, port))
}
