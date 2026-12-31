use std::path::{Path, PathBuf};

use objc2_foundation::{
    NSBundle, NSSearchPathDirectory, NSSearchPathDomainMask, NSSearchPathForDirectoriesInDomains,
    NSString,
};
use tokio::process::Command;

const OWN: [&str; 2] = ["com.follow.clash", "com.follow.clash.debug"];

/// As it was found: one that is moved or replaced while it runs reads differently.
#[derive(Clone, Debug)]
pub struct Bundle {
    pub path: PathBuf,
    pub id: &'static str,
}

impl Bundle {
    pub fn around(program: &Path) -> Option<Self> {
        let is_app = |path: &&Path| path.extension().is_some_and(|extension| extension == "app");
        let path = program.ancestors().filter(is_app).last()?;
        let bundle = NSBundle::bundleWithPath(&NSString::from_str(path.to_str()?))?;
        let id = bundle.bundleIdentifier()?.to_string();
        Some(Bundle {
            path: path.into(),
            id: OWN.into_iter().find(|own| *own == id)?,
        })
    }

    pub fn programs(&self) -> PathBuf {
        self.path.join("Contents/MacOS")
    }

    /// By its id once it was moved, where the system finds one of that id.
    pub fn opening(&self) -> Command {
        let mut opening = Command::new("/usr/bin/open");
        match self.path.is_dir() {
            true => opening.arg(&self.path),
            false => opening.args(["-b", self.id]),
        };
        opening
    }

    /// By the rules of `path_provider`.
    pub fn data(&self) -> Option<PathBuf> {
        let all = NSSearchPathForDirectoriesInDomains(
            NSSearchPathDirectory::ApplicationSupportDirectory,
            NSSearchPathDomainMask::UserDomainMask,
            true,
        );
        Some(PathBuf::from(all.firstObject()?.to_string()).join(self.id))
    }
}

#[cfg(test)]
mod tests {
    use std::fs;

    use super::*;

    const HOST: &str = "Contents/Library/LoginItems/FlClashHost.app";

    fn app(at: &Path, id: &str) {
        let plist = format!(
            r#"<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>{id}</string></dict></plist>"#
        );
        fs::create_dir_all(at.join("Contents/MacOS")).unwrap();
        fs::write(at.join("Contents/Info.plist"), plist).unwrap();
    }

    #[test]
    fn a_host_knows_the_app_it_is_in_and_no_other() {
        let home = tempfile::tempdir().unwrap();
        for (id, found) in [
            ("com.follow.clash", true),
            ("com.follow.clash.debug", true),
            ("com.follow.clash.host", false),
            ("org.example", false),
        ] {
            let path = home.path().join(id).join("FlClash.app");
            app(&path, id);
            app(&path.join(HOST), &format!("{id}.host"));
            let bundle = Bundle::around(&path.join(HOST).join("Contents/MacOS/FlClashHost"));
            assert_eq!(bundle.is_some(), found, "{id}");
            if let Some(bundle) = bundle {
                assert_eq!((bundle.id, &bundle.path), (id, &path));
                assert!(bundle.data().unwrap().ends_with(id));
            }
        }
        assert!(Bundle::around(&home.path().join("FlClashHost")).is_none());
    }
}
