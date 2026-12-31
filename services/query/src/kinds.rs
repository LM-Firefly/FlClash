use concord_common::RuleKind;

/// The type of a rule as a config has it, for the Core names it another way.
pub fn spelled(kind: &str) -> String {
    let known = RuleKind::named(kind);
    known.map_or_else(|| kind.to_uppercase(), |kind| kind.config_name().to_owned())
}

/// What a rule of `kind` matches as a config has it, for the Core names those within another way.
pub fn written(kind: &str, payload: String) -> String {
    match RuleKind::named(kind) {
        Some(kind) => kind.config_payload(payload),
        None => payload,
    }
}

/// Whether the Core, asked for `text`, could miss a rule that [`spelled`] or [`written`] has it in.
pub fn is_respelled(text: &str) -> bool {
    let text = text.to_uppercase();
    let in_a_type = |part: &str| {
        let mut kinds = RuleKind::ALL.iter();
        kinds.any(|kind| kind.config_name().contains(part))
    };
    text.contains(['(', ')'])
        || text
            .split(',')
            .any(|part| part.contains('-') && in_a_type(part))
}
