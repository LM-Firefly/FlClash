pub fn url_protocol_key(scheme: &str) -> String {
    format!(r"Software\Classes\{scheme}")
}

pub const URL_COMMAND_KEY: &str = r"shell\open\command";
pub const URL_PROTOCOL_VALUE: &str = "URL Protocol";

pub fn url_command(executable: &str) -> String {
    format!(r#""{executable}" "%1""#)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn writes_the_url_protocol_keys_the_older_builds_wrote() {
        assert_eq!(url_protocol_key("flclash"), r"Software\Classes\flclash");
        assert_eq!(
            url_command(r"C:\Program Files\FlClash\FlClash.exe"),
            r#""C:\Program Files\FlClash\FlClash.exe" "%1""#,
        );
    }
}
