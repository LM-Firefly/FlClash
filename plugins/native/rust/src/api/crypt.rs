use std::fs;

use concord_config::ConfigError;
use concord_config::crypt::decrypt_config;
use concord_config::share_link::decode_subscription_bytes;
use flutter_rust_bridge::frb;

#[derive(Debug, Clone)]
pub struct CryptError {
    pub message: String,
}

impl From<ConfigError> for CryptError {
    fn from(error: ConfigError) -> Self {
        Self {
            message: error.message().into_owned(),
        }
    }
}

fn io_error(error: std::io::Error) -> CryptError {
    CryptError {
        message: error.to_string(),
    }
}

/// The plaintext of the config at `path`, decrypted when it is age armor.
#[frb]
pub fn decrypt_profile(path: String, secret_key: String) -> Result<String, CryptError> {
    let data = fs::read(&path).map_err(io_error)?;
    let plain = decrypt_config(&data, &[&secret_key])?;
    String::from_utf8(plain.into_owned()).map_err(|err| CryptError {
        message: err.to_string(),
    })
}

/// The proxies of the subscription file at `path` as a JSON list.
#[frb]
pub fn decode_subscription(path: String) -> Result<String, CryptError> {
    let data = fs::read(&path).map_err(io_error)?;
    let proxies = decode_subscription_bytes(&data)?;
    serde_json::to_string(&proxies).map_err(|err| CryptError {
        message: err.to_string(),
    })
}

#[cfg(test)]
#[allow(
    deprecated,
    reason = "the core rejects post-quantum keys, so the fixture must be X25519"
)]
mod tests {
    use super::*;
    use age::secrecy::ExposeSecret;
    use age::x25519;

    fn file_in(dir: &tempfile::TempDir, name: &str, text: &str) -> String {
        let path = dir.path().join(name);
        fs::write(&path, text).unwrap();
        path.to_str().unwrap().to_string()
    }

    #[test]
    fn decrypts_an_armored_config_and_passes_a_plain_file_through() {
        let dir = tempfile::tempdir().unwrap();
        let identity = x25519::Identity::generate();
        let armored = age::encrypt_and_armor(&identity.to_public(), b"proxies: []\n").unwrap();
        let encrypted = file_in(&dir, "age.yaml", &armored);

        let plain = decrypt_profile(
            encrypted,
            identity.to_string().expose_secret().to_string(),
        )
        .unwrap();

        assert_eq!(plain, "proxies: []\n");

        let plain_path = file_in(&dir, "plain.yaml", "mode: rule\n");
        assert_eq!(decrypt_profile(plain_path, String::new()).unwrap(), "mode: rule\n");
    }

    #[test]
    fn a_key_that_does_not_open_the_file_reports_the_decrypt_failure() {
        let dir = tempfile::tempdir().unwrap();
        let identity = x25519::Identity::generate();
        let other = x25519::Identity::generate();
        let armored = age::encrypt_and_armor(&identity.to_public(), b"proxies: []\n").unwrap();
        let encrypted = file_in(&dir, "age.yaml", &armored);

        let err = decrypt_profile(
            encrypted,
            other.to_string().expose_secret().to_string(),
        )
        .unwrap_err();

        assert!(!err.message.is_empty());
    }

    #[test]
    fn decodes_a_subscription_file_into_a_json_proxy_list() {
        let dir = tempfile::tempdir().unwrap();
        let path = file_in(
            &dir,
            "sub.txt",
            "ss://aes-256-gcm:p%40ss%3Aword@a.example:8388\n",
        );

        let json = decode_subscription(path).unwrap();

        let proxies: Vec<serde_json::Value> = serde_json::from_str(&json).unwrap();
        assert_eq!(proxies.len(), 1);
        assert_eq!(proxies[0]["type"], "ss");
        assert_eq!(proxies[0]["server"], "a.example");
    }

    #[test]
    fn a_file_that_is_not_a_subscription_reports_the_decode_failure() {
        let dir = tempfile::tempdir().unwrap();
        let path = file_in(&dir, "profile.yaml", "proxies: []\n");

        let err = decode_subscription(path).unwrap_err();

        assert!(!err.message.is_empty());
    }
}
