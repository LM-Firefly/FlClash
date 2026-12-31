use super::HotKeyModifier;

const ORDER: [HotKeyModifier; 6] = [
    HotKeyModifier::Fn,
    HotKeyModifier::CapsLock,
    HotKeyModifier::Control,
    HotKeyModifier::Alt,
    HotKeyModifier::Shift,
    HotKeyModifier::Meta,
];

/// As the app's `ShortcutLabels` writes it.
pub fn label(modifiers: &[HotKeyModifier], usage: u32) -> String {
    let held = ORDER.iter().filter(|modifier| modifiers.contains(modifier));
    let mut parts: Vec<String> = held
        .map(|modifier| modifier_label(*modifier).into())
        .collect();
    parts.push(key_label(usage));
    parts.join(if cfg!(target_os = "macos") { "" } else { "+" })
}

fn modifier_label(modifier: HotKeyModifier) -> &'static str {
    if cfg!(target_os = "macos") {
        return match modifier {
            HotKeyModifier::Control => "⌃",
            HotKeyModifier::Alt => "⌥",
            HotKeyModifier::Shift => "⇧",
            HotKeyModifier::Meta => "⌘",
            HotKeyModifier::CapsLock => "⇪",
            HotKeyModifier::Fn => "fn",
        };
    }
    match modifier {
        HotKeyModifier::Control => "Ctrl",
        HotKeyModifier::Alt => "Alt",
        HotKeyModifier::Shift => "Shift",
        HotKeyModifier::Meta if cfg!(windows) => "Win",
        HotKeyModifier::Meta => "Super",
        HotKeyModifier::CapsLock => "Caps Lock",
        HotKeyModifier::Fn => "Fn",
    }
}

fn key_label(usage: u32) -> String {
    let own = cfg!(target_os = "macos").then(|| mac_label(usage));
    if let Some(named) = own.flatten().or_else(|| named(usage)) {
        return named.into();
    }
    match usage {
        0x0007_0004..=0x0007_001d => {
            let letters = 'A'..='Z';
            let letter = letters.into_iter().nth((usage - 0x0007_0004) as usize);
            letter.into_iter().collect()
        }
        0x0007_001e..=0x0007_0026 => (usage - 0x0007_001d).to_string(),
        0x0007_0027 => "0".into(),
        0x0007_003a..=0x0007_0045 => format!("F{}", usage - 0x0007_0039),
        0x0007_0068..=0x0007_0073 => format!("F{}", usage - 0x0007_005b),
        0x0007_0059..=0x0007_0061 => format!("Num {}", usage - 0x0007_0058),
        0x0007_0062 => "Num 0".into(),
        _ => format!("0x{usage:x}"),
    }
}

fn mac_label(usage: u32) -> Option<&'static str> {
    Some(match usage {
        0x0007_0028 => "↩",
        0x0007_0058 => "⌤",
        0x0007_0029 => "⎋",
        0x0007_002a => "⌫",
        0x0007_004c => "⌦",
        0x0007_002b => "⇥",
        0x0007_0039 => "⇪",
        0x0007_004a => "↖",
        0x0007_004d => "↘",
        0x0007_004b => "⇞",
        0x0007_004e => "⇟",
        _ => return None,
    })
}

fn named(usage: u32) -> Option<&'static str> {
    Some(match usage {
        0x0007_0028 | 0x0007_0058 => "Enter",
        0x0007_0029 => "Esc",
        0x0007_002a => "Backspace",
        0x0007_004c => "Del",
        0x0007_0049 => "Ins",
        0x0007_002b => "Tab",
        0x0007_002c => "Space",
        0x0007_0039 => "Caps Lock",
        0x0007_004a => "Home",
        0x0007_004d => "End",
        0x0007_004b => "PgUp",
        0x0007_004e => "PgDn",
        0x0007_0046 => "PrtSc",
        0x0007_0047 => "ScrLk",
        0x0007_0048 => "Pause",
        0x0007_0053 => "NumLk",
        0x0007_0065 => "Menu",
        0x0007_0052 => "↑",
        0x0007_0051 => "↓",
        0x0007_0050 => "←",
        0x0007_004f => "→",
        0x0007_0064 => "Intl Backslash",
        0x0007_0085 => "Numpad Comma",
        0x0007_0087 => "Intl Ro",
        0x0007_0089 => "Intl Yen",
        0x0007_002d => "-",
        0x0007_002e => "=",
        0x0007_002f => "[",
        0x0007_0030 => "]",
        0x0007_0031 => "\\",
        0x0007_0033 => ";",
        0x0007_0034 => "'",
        0x0007_0035 => "`",
        0x0007_0036 => ",",
        0x0007_0037 => ".",
        0x0007_0038 => "/",
        0x0007_0054 => "Num /",
        0x0007_0055 => "Num *",
        0x0007_0056 => "Num -",
        0x0007_0057 => "Num +",
        0x0007_0063 => "Num .",
        0x0007_0067 => "Num =",
        0x000c_00cd => "Play/Pause",
        0x000c_00b7 => "Stop",
        0x000c_00b5 => "Next Track",
        0x000c_00b6 => "Previous Track",
        0x0007_007f => "Mute",
        0x0007_0080 => "Volume Up",
        0x0007_0081 => "Volume Down",
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use serde_json::Value as Json;

    use super::*;

    /// `test/common/keyboard_test.dart` reads the same samples.
    #[test]
    fn a_shortcut_reads_as_in_the_app() {
        let samples = include_str!("../../../tests/shortcuts.json");
        let samples: Vec<(Vec<HotKeyModifier>, u32, Json)> = serde_json::from_str(samples).unwrap();
        for (modifiers, key, texts) in samples {
            let expected = &texts[std::env::consts::OS];
            assert_eq!(label(&modifiers, key), *expected, "{key:#x}");
        }
    }
}
