use super::AT_LOGIN;

pub const RUN_KEY: &str = r"Software\Microsoft\Windows\CurrentVersion\Run";
pub const STARTUP_APPROVED_KEY: &str =
    r"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";

pub const STARTUP_APPROVED_ENABLED: [u8; 12] = [2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

pub fn run_value(executable: &str) -> String {
    format!("\"{executable}\" {AT_LOGIN}")
}

/// Task Manager disables a Run entry with an odd first byte.
pub fn startup_approved(value: Option<&[u8]>) -> bool {
    value
        .and_then(|bytes| bytes.first())
        .is_none_or(|first| first % 2 == 0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_untouched_or_even_entry_is_approved() {
        assert!(startup_approved(None));
        assert!(startup_approved(Some(&[])));
        assert!(startup_approved(Some(&STARTUP_APPROVED_ENABLED)));
        assert!(startup_approved(Some(&[6, 1])));
    }

    #[test]
    fn an_odd_first_byte_is_disabled_in_task_manager() {
        assert!(!startup_approved(Some(&[3, 0, 0, 0])));
    }

    #[test]
    fn the_run_value_is_the_quoted_path_started_at_login() {
        assert_eq!(
            run_value(r"C:\Program Files\FlClash\FlClash.exe"),
            r#""C:\Program Files\FlClash\FlClash.exe" --login"#,
        );
    }
}
