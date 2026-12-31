//! A StatusNotifierItem over D-Bus, without GTK. KDE and most panels show it
//! natively; GNOME needs the AppIndicator extension, as it did for the
//! libappindicator item this replaced.

use super::{emit, icons};
use crate::desktop::tray::{TrayContent, TrayItem, TrayItemKind, TraySignalKind, TrayStatus};
use ksni::menu::{CheckmarkItem, MenuItem, StandardItem, SubMenu};
use ksni::{Category, Handle, Icon, ToolTip, TrayMethods};
use png::{Decoder, DecodingError};
use std::io::Cursor;
use std::sync::OnceLock;
use std::time::Duration;
use tokio::sync::mpsc::{self, UnboundedReceiver, UnboundedSender};

const RETRY_INTERVAL: Duration = Duration::from_secs(2);

enum Command {
    Show(Item),
    Hide,
}

static COMMANDS: OnceLock<Option<UnboundedSender<Command>>> = OnceLock::new();

pub fn show(content: TrayContent) -> Result<(), String> {
    let pixmap = pixmap(content.image.status)?;
    let item = Item { content, pixmap };
    let commands = commands().ok_or("the tray thread did not start")?;
    commands
        .send(Command::Show(item))
        .map_err(|_| "the tray thread has stopped")?;
    Ok(())
}

pub fn set_title(_title: String) {}

pub fn hide() {
    if let Some(commands) = COMMANDS.get().and_then(Option::as_ref) {
        let _ = commands.send(Command::Hide);
    }
}

pub fn open_menu() {}

fn commands() -> Option<&'static UnboundedSender<Command>> {
    COMMANDS
        .get_or_init(|| {
            let runtime = tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
                .ok()?;
            let (commands, inbox) = mpsc::unbounded_channel();
            std::thread::Builder::new()
                .name("tray".into())
                .spawn(move || runtime.block_on(serve(inbox)))
                .ok()?;
            Some(commands)
        })
        .as_ref()
}

// `show` answered before a spawn can fail (no bus or watcher yet at sign-in).
async fn serve(mut inbox: UnboundedReceiver<Command>) {
    let mut shown: Option<Handle<Item>> = None;
    let mut unshown: Option<Item> = None;
    loop {
        let next = match unshown.take() {
            Some(wanted) => tokio::select! {
                command = inbox.recv() => command,
                () = tokio::time::sleep(RETRY_INTERVAL) => Some(Command::Show(wanted)),
            },
            None => inbox.recv().await,
        };
        let Some(mut command) = next else {
            return;
        };
        while let Ok(newer) = inbox.try_recv() {
            command = newer;
        }
        match command {
            Command::Show(wanted) => {
                let mut pending = Some(wanted);
                if let Some(handle) = &shown {
                    handle
                        .update(|item| {
                            if let Some(wanted) = pending.take() {
                                *item = wanted;
                            }
                        })
                        .await;
                }
                if let Some(wanted) = pending {
                    match wanted.clone().assume_sni_available(true).spawn().await {
                        Ok(handle) => shown = Some(handle),
                        Err(_) => unshown = Some(wanted),
                    }
                }
            }
            Command::Hide => {
                if let Some(handle) = shown.take() {
                    handle.shutdown().await;
                }
            }
        }
    }
}

#[derive(Clone)]
struct Item {
    content: TrayContent,
    pixmap: Vec<Icon>,
}

impl ksni::Tray for Item {
    fn id(&self) -> String {
        self.content.id.clone()
    }

    fn activate(&mut self, _x: i32, _y: i32) {
        emit(TraySignalKind::IconActivated, 0);
    }

    fn secondary_activate(&mut self, _x: i32, _y: i32) {
        emit(TraySignalKind::IconActivated, 0);
    }

    fn category(&self) -> Category {
        Category::ApplicationStatus
    }

    fn title(&self) -> String {
        self.content.tool_tip.clone()
    }

    fn icon_pixmap(&self) -> Vec<Icon> {
        self.pixmap.clone()
    }

    fn tool_tip(&self) -> ToolTip {
        ToolTip {
            title: self.content.tool_tip.clone(),
            ..ToolTip::default()
        }
    }

    fn menu(&self) -> Vec<MenuItem<Self>> {
        menu_items(&self.content.menu)
    }
}

fn menu_items(items: &[TrayItem]) -> Vec<MenuItem<Item>> {
    items
        .iter()
        .map(|item| match item.kind {
            TrayItemKind::Separator => MenuItem::Separator,
            TrayItemKind::Action => StandardItem {
                label: menu_label(item),
                activate: select(item.id),
                ..StandardItem::default()
            }
            .into(),
            TrayItemKind::Checkbox => CheckmarkItem {
                label: menu_label(item),
                checked: item.checked,
                activate: select(item.id),
                ..CheckmarkItem::default()
            }
            .into(),
            TrayItemKind::Submenu => SubMenu {
                label: menu_label(item),
                submenu: menu_items(&item.items),
                ..SubMenu::default()
            }
            .into(),
        })
        .collect()
}

fn select(id: u32) -> Box<dyn Fn(&mut Item) + Send> {
    Box::new(move |_| emit(TraySignalKind::ItemSelected, id))
}

// dbusmenu has no column for free text, and reads an underscore as the
// mnemonic marker.
fn menu_label(item: &TrayItem) -> String {
    let label = item.label.replace('_', "__");
    match item.detail.as_deref() {
        Some(detail) if !detail.is_empty() => format!("{label}  ({})", detail.replace('_', "__")),
        _ => label,
    }
}

fn pixmap(status: TrayStatus) -> Result<Vec<Icon>, String> {
    let icons = icons::colored(status).into_iter().map(decode);
    let icons: Result<_, DecodingError> = icons.collect();
    icons.map_err(|error| format!("a tray icon did not decode: {error}"))
}

fn decode(png: &[u8]) -> Result<Icon, DecodingError> {
    let mut reader = Decoder::new(Cursor::new(png)).read_info()?;
    let size = reader.output_buffer_size();
    let mut data = vec![0; size.ok_or(DecodingError::LimitsExceeded)?];
    let frame = reader.next_frame(&mut data)?;
    // The icons are RGBA, and SNI wants ARGB32 in network byte order.
    for pixel in data.as_chunks_mut::<4>().0 {
        pixel.rotate_right(1);
    }
    Ok(Icon {
        width: frame.width as i32,
        height: frame.height as i32,
        data,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn item(label: &str, detail: Option<&str>) -> TrayItem {
        TrayItem {
            id: 1024,
            kind: TrayItemKind::Action,
            label: label.into(),
            detail: detail.map(Into::into),
            checked: false,
            items: Vec::new(),
        }
    }

    #[test]
    fn every_icon_is_a_pixmap_at_each_scale() {
        for status in [
            TrayStatus::Stopped,
            TrayStatus::Running,
            TrayStatus::Tun,
            TrayStatus::Developer,
        ] {
            let icons = pixmap(status).unwrap();
            let sizes: Vec<_> = icons.iter().map(|icon| (icon.width, icon.height)).collect();
            assert_eq!(sizes, [(18, 18), (36, 36), (54, 54), (72, 72)]);
            for icon in icons {
                assert_eq!(icon.data.len() as i32, icon.width * icon.height * 4);
                assert_eq!(icon.data[0], 0);
                let (pixels, _) = icon.data.as_chunks::<4>();
                assert!(pixels.iter().any(|[alpha, ..]| *alpha == u8::MAX));
            }
        }
    }

    #[test]
    fn a_detail_follows_the_label_in_parentheses() {
        assert_eq!(menu_label(&item("Show", Some("Ctrl+S"))), "Show  (Ctrl+S)");
        assert_eq!(menu_label(&item("Show", Some(""))), "Show");
    }

    #[test]
    fn underscores_stay_literal() {
        assert_eq!(menu_label(&item("HK_01", Some("1_2"))), "HK__01  (1__2)");
    }
}
