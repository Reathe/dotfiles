//! Tray icon while the Windows VM (Omarchy's, see ../windows-vm.nix) runs. Clicking it, or "Open
//! Windows", connects over RDP; "Stop Windows" shuts it down, with a notification while it does.
//! Closing the RDP window leaves the VM running. The icon follows the container's Docker events and is
//! removed while it is stopped: DMS's tray still shows Passive items.

use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::sync::mpsc::{self, Sender};
use std::thread;

use ksni::blocking::{Handle, TrayMethods};
use ksni::menu::StandardItem;
use notify_rust::{Notification, Timeout};

const CONTAINER: &str = "omarchy-windows";
const VM: &str = "/home/raf/.local/share/chezmoi/.tests/windows.nu";
const ICON: &str = "/run/current-system/sw/share/icons/Papirus/48x48/apps/distributor-logo-windows.svg"; // Papirus is installed (raf-user.nix) but is not the active theme

enum Event {
    Running(bool),
    StopEnded,
}

struct WindowsTray {
    stopping: bool,
    events: Sender<Event>,
}

// `nu windows.nu <command>`; its output goes to this service's journal.
fn vm(command: &str) -> bool {
    Command::new("nu")
        .arg(VM)
        .arg(command)
        .status()
        .is_ok_and(|s| s.success())
}

impl WindowsTray {
    fn open(&self) {
        thread::spawn(|| vm("open"));
    }

    fn stop(&mut self) {
        self.stopping = true;
        let events = self.events.clone();
        thread::spawn(move || {
            let mut note = Notification::new()
                .summary("Stopping Windows…")
                .body("Windows is shutting down, this can take up to 2 minutes.")
                .icon(ICON)
                .timeout(Timeout::Never)
                .show()
                .ok();
            let stopped = vm("stop");
            if let Some(note) = note.as_mut() {
                if stopped {
                    note.summary("Windows stopped").body("");
                } else {
                    note.summary("Stopping Windows failed")
                        .body("See journalctl --user -u windows-vm-tray");
                }
                note.timeout(Timeout::Default);
                let _ = note.update();
            }
            let _ = events.send(Event::StopEnded);
        });
    }
}

impl ksni::Tray for WindowsTray {
    fn id(&self) -> String {
        "windows-vm-tray".into()
    }

    fn title(&self) -> String {
        "Windows".into()
    }

    fn icon_name(&self) -> String {
        ICON.into()
    }

    fn tool_tip(&self) -> ksni::ToolTip {
        let title = if self.stopping {
            "Windows is stopping"
        } else {
            "Windows is running"
        };
        ksni::ToolTip {
            title: title.into(),
            ..Default::default()
        }
    }

    fn activate(&mut self, _x: i32, _y: i32) {
        if !self.stopping {
            self.open();
        }
    }

    fn menu(&self) -> Vec<ksni::MenuItem<Self>> {
        let stop = if self.stopping {
            "Stopping Windows…"
        } else {
            "Stop Windows"
        };
        vec![
            StandardItem {
                label: "Open Windows".into(),
                enabled: !self.stopping,
                activate: Box::new(|tray: &mut Self| tray.open()),
                ..Default::default()
            }
            .into(),
            StandardItem {
                label: stop.into(),
                enabled: !self.stopping,
                activate: Box::new(|tray: &mut Self| tray.stop()),
                ..Default::default()
            }
            .into(),
        ]
    }
}

fn main() {
    let (events, received) = mpsc::channel();

    // Subscribe before reading the current state, so a start in between is not missed.
    let filter = format!("container={CONTAINER}");
    let mut docker = Command::new("docker")
        .args([
            "events",
            "--filter",
            &filter,
            "--filter",
            "event=start",
            "--filter",
            "event=die",
        ])
        .args(["--format", "{{.Action}}"])
        .stdout(Stdio::piped())
        .spawn()
        .expect("cannot run docker events");
    let stdout = docker.stdout.take().expect("piped stdout");
    let watcher = events.clone();
    thread::spawn(move || {
        for action in BufReader::new(stdout).lines().map_while(Result::ok) {
            let _ = watcher.send(Event::Running(action == "start"));
        }
        // The event stream ended (dockerd restarted): let systemd start over.
        let _ = docker.wait();
        std::process::exit(1);
    });
    let state = Command::new("docker")
        .args(["inspect", "-f", "{{.State.Running}}", CONTAINER])
        .output();
    let running = state.is_ok_and(|out| out.stdout.trim_ascii() == b"true");
    events.send(Event::Running(running)).expect("own channel");

    let mut tray: Option<Handle<WindowsTray>> = None;
    for event in received {
        match event {
            Event::Running(true) if tray.is_none() => {
                let item = WindowsTray {
                    stopping: false,
                    events: events.clone(),
                };
                // DMS's tray may not be up yet at login: wait for it rather than fail.
                tray = Some(
                    item.assume_sni_available(true)
                        .spawn()
                        .expect("cannot show the tray icon"),
                );
            }
            Event::Running(false) => {
                if let Some(tray) = tray.take() {
                    tray.shutdown().wait();
                }
            }
            Event::StopEnded => {
                if let Some(tray) = &tray {
                    tray.update(|tray| tray.stopping = false);
                }
            }
            Event::Running(true) => {}
        }
    }
}
