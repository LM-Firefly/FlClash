use std::path::{Path, PathBuf};
use std::sync::Mutex;

use host::Own;
use serde_json::Value as Json;

static DATA: Mutex<Option<PathBuf>> = Mutex::new(None);

const NEUTRAL_LIGHT: u32 = 0xeeeded;
const NEUTRAL_DARK: u32 = 0x131313;

/// In logical pixels, of a screen with `scale` where that was kept.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Opening {
    pub size: Option<(f64, f64)>,
    pub place: Option<(f64, f64)>,
    #[cfg(windows)]
    pub scale: Option<f64>,
    pub is_maximized: bool,
    pub page: u32,
    #[cfg(windows)]
    pub is_dark: bool,
}

/// Dart's `defaultWindowSize` and `fittedWindowSize`, in the logical pixels of `room`.
pub fn default_size((width, height): (f64, f64)) -> (f64, f64) {
    let fitted = |length: f64, room: f64| length.min(room * 9.0 / 10.0).max(1.0);
    (fitted(1280.0, width), fitted(880.0, height))
}

pub fn keep(data: &Path) {
    *DATA.lock().unwrap() = Some(data.to_owned());
}

pub fn read(system_is_dark: Option<bool>) -> Opening {
    let data = DATA.lock().unwrap().take();
    let settings = data.and_then(|data| Own::of(&data).config());
    of(&settings.unwrap_or_default(), system_is_dark)
}

/// `pageLight` and `pageDark` are written by `ThemeAction.keepPageColors`.
fn of(settings: &Json, system_is_dark: Option<bool>) -> Opening {
    let (theme, window) = (&settings["themeProps"], &settings["windowGeometry"]);
    let is_dark = match theme["themeMode"].as_str() {
        Some("dark") => true,
        Some("light") => false,
        _ => system_is_dark.unwrap_or(false),
    };
    let (kept, usual) = match is_dark {
        true if theme["pureBlack"] == true => (&theme["pageDark"], 0),
        true => (&theme["pageDark"], NEUTRAL_DARK),
        false => (&theme["pageLight"], NEUTRAL_LIGHT),
    };
    let number = |name: &str| window[name].as_f64();
    Opening {
        size: number("width")
            .zip(number("height"))
            .filter(|(width, height)| *width >= 1.0 && *height >= 1.0),
        place: number("left").zip(number("top")),
        #[cfg(windows)]
        scale: number("scale").filter(|scale| *scale > 0.0),
        is_maximized: window["maximized"] == true,
        page: kept
            .as_u64()
            .map_or(usual, |color| color as u32 & 0xff_ffff),
        #[cfg(windows)]
        is_dark,
    }
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    use super::*;

    #[test]
    fn the_page_kept_for_the_theme_goes_before_the_neutral_one() {
        let page = |theme: Json, system| of(&json!({"themeProps": theme}), system).page;
        let kept = |mode: &str| {
            json!({"themeMode": mode, "pureBlack": true,
                   "pageLight": 0xfffa_f0e6u32, "pageDark": 0xff17_1212u32})
        };
        assert_eq!(page(kept("light"), Some(true)), 0xfa_f0e6);
        assert_eq!(page(kept("dark"), Some(false)), 0x17_1212);
        for (system, color) in [
            (Some(true), 0x17_1212),
            (Some(false), 0xfa_f0e6),
            (None, 0xfa_f0e6),
        ] {
            assert_eq!(page(kept("system"), system), color, "{system:?}");
        }
        let bare = |black: bool| json!({"pureBlack": black, "pageLight": null, "pageDark": null});
        assert_eq!(page(bare(false), Some(true)), NEUTRAL_DARK);
        assert_eq!(page(bare(true), Some(true)), 0);
        assert_eq!(page(bare(true), Some(false)), NEUTRAL_LIGHT);
        assert_eq!(of(&Json::Null, None).page, NEUTRAL_LIGHT);
    }

    #[test]
    fn it_opens_as_the_window_was_kept() {
        let kept = |window: Json| of(&json!({"windowGeometry": window}), None);
        let opening = kept(
            json!({"width": 900.0, "height": 700.0, "left": 10.4, "top": -20.0,
                                  "maximized": true}),
        );
        assert_eq!(opening.size, Some((900.0, 700.0)));
        assert_eq!(opening.place, Some((10.4, -20.0)));
        assert!(opening.is_maximized);
        let opening = kept(json!({"width": 0.0, "height": 700.0, "left": 10.0, "top": null}));
        assert_eq!((opening.size, opening.place), (None, None));
        assert!(!opening.is_maximized);
    }
}
