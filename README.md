# simple-arch

[Lire en français](README.fr.md)

A small desktop environment for **Arch Linux**: the navigation of **Hyprland**, an interface written entirely in **Quickshell**, and everything needed to use a PC every day without going through the terminal. It is designed first for a convertible laptop, and works on a desktop PC too.

> **Work in progress.** It is usable every day, but there are still bugs and some parts may change.

![Desktop](docs/screenshots/desktop.webp)

## Why this project

Hyprland is a pleasure to navigate, but getting a complete desktop out of it often means putting everything together yourself. This is even more true on a convertible PC: an on-screen keyboard, screen rotation and a tablet mode are missing from most Linux desktops.

simple-arch brings all of this together in a single environment, with three goals:

- **easy to install and maintain**: a single script, and updates from the bar;
- **functional before decorative**: what can be automated is;
- **customizable**: complete settings, editable shortcuts and scripts specific to each PC.

Most of the code was written with the help of AI. Development and testing are done on an **ASUS Zenbook Flip OLED (UX363EA)** and many VMs.

## Installation

You need Arch Linux already installed, an internet connection and an account that can use `sudo`.

```sh
curl -fsSL https://raw.githubusercontent.com/BKNadir/simple-arch/main/bootstrap.sh | bash
```

Or from the repository:

```sh
git clone https://github.com/BKNadir/simple-arch.git ~/dotfiles
~/dotfiles/install.sh
```

The script takes care of the rest. Its questions come first; once you have chosen, it asks for the password and goes on by itself until the end:

1. it asks whether you want the **simple-arch login screen** or would rather keep yours;
2. it asks which programs to add (browser, office, chat, games, VPN…); nothing is added unless you choose it, and what is already installed is shown;
3. it installs the driver for the graphics card it detects;
4. it sets up the desktop and the boot animation;
5. it keeps a copy of your previous settings in `~/.dotfiles-backup-…`.

**Restart** when it is done, log in, and the desktop opens. If you kept your own login screen, choose Hyprland in its list. With no login screen at all, log in on the text console and type `start-hyprland`.

To change your mind about the login screen, run `install.sh` again: it asks the question again.

```sh
~/dotfiles/install.sh --apps   # choose other programs later
~/dotfiles/install.sh --gpu    # show the planned drivers without installing anything
```

### Updating

The updates icon in the bar also updates simple-arch itself, straight from this repository. In a terminal:

```sh
simple-arch update
```

- Your settings are kept, and so are the files you changed: if you and the new version changed the same lines, nothing is updated and the file is named.
- New packages and system files are handled too. The password is only asked when they are needed, before anything changes.
- Only what changed is downloaded, and what was used to build a program is removed once it is installed.
- `simple-arch check` says if there is a new version, `simple-arch version` gives yours.

Installed before December 25, 2026? Do it by hand one last time: `cd ~/dotfiles && git pull && ./install.sh --links`.

### On an Arch that already has a desktop

The script was tested in a virtual machine on a plain Arch and on KDE, GNOME, Xfce and Hyprland installations. The previous desktop stays installed and can be chosen when you log in. Good to know:

- the previous login screen (SDDM, GDM, LightDM…) is only replaced if you ask for it, and it stays installed;
- PulseAudio and jack2 are replaced by PipeWire;
- GNOME's screen lock only works with GDM: with GNOME, it is better to keep your login screen;
- the Xfce Wayland session needs `labwc` to be installed.

## What it can do

### The desktop

- A bar made of islands: workspaces, clock, current music, network, sound, battery, application icons that you can drag to reorder or hide.
- Launcher: the applications used most, all the others, and a search that also finds open windows, settings and, if wanted, files. A right click uninstalls an application.
- Clipboard history, screenshots, notifications, screen lock.
- Light, dark or **OLED** (pure black, set per screen, with burn-in protection).
- Animated wallpaper picker, with a wallpaper for each of the six theme colors.
- **Icons on the right of the bar**: each one can be hidden, and dragged into another place. In *Settings → Bar*.
- **Compressed memory** (zram), from 0 to the memory of the PC: apps are not closed when it runs short. In *Settings → Storage*.
- Interface translated into **27 languages**.
- **Weather** in the central island, with an animated icon that follows the sky outside, and the next five days in its menu. City, unit, color or monochrome, animated or not: your choice.
- The **power button** opens a menu instead of switching the PC off at once.
- **Unlocking with the face** on PCs with an infrared camera, or **with a finger**, which can also replace the password of `sudo`. Optional; the password always keeps working.
- Matching login screen, optional at installation, which also opens the other installed desktops.

The central island: calendar, player and weather.

![Central island](docs/screenshots/island.webp)

![Weather icons](docs/screenshots/weather.webp)

The launcher and the clipboard history:

| ![Launcher](docs/screenshots/launcher.webp) | ![Clipboard history](docs/screenshots/clipboard.webp) |
|:---:|:---:|
| *Launcher* | *Clipboard history* |

The wallpaper picker:

![Wallpaper picker](docs/screenshots/wallpaper.webp)

The login screen:

![Login screen](docs/screenshots/greeter.webp)

It opens the other installed desktops too:

![Choice of the session](docs/screenshots/greeter-sessions.webp)

<details>
<summary><b>More of the desktop: notifications, help, power menu, lock screen, startup</b></summary>

| ![Notifications](docs/screenshots/notification.webp) | ![The bell of the bar](docs/screenshots/notification-bell.webp) |
|:---:|:---:|
| *Notifications* | *The bell of the bar* |

They come on the screen you are using, at the place you choose: a corner, or the middle of a side. Those of one application are stacked; push one to the side to close it. The ones you missed wait behind the bell of the bar until the end of the session.

![Every shortcut](docs/screenshots/help.webp)

![Power menu](docs/screenshots/power.webp)

![Lock screen](docs/screenshots/lock.webp)

![Startup](docs/screenshots/boot.webp)

</details>

### Settings

Everything is set in a single window: network and VPN, Bluetooth, printers, screens, sound, power and charge limit, keyboard, mouse, default and startup applications, accounts, storage, accessibility, shortcuts…

![Settings](docs/screenshots/settings-appearance.webp)

<details>
<summary><b>All 29 settings pages</b></summary>

| ![Network and Internet](docs/screenshots/settings-network.webp) | ![Bluetooth](docs/screenshots/settings-bluetooth.webp) |
|:---:|:---:|
| *Network and Internet* | *Bluetooth* |
| ![My Phone](docs/screenshots/settings-phone.webp) | ![Printers](docs/screenshots/settings-printers.webp) |
| *My Phone* | *Printers* |
| ![Appearance](docs/screenshots/settings-appearance.webp) | ![Wallpaper](docs/screenshots/settings-wallpaper.webp) |
| *Appearance* | *Wallpaper* |
| ![Animations](docs/screenshots/settings-animations.webp) | ![Windows](docs/screenshots/settings-windows.webp) |
| *Animations* | *Windows* |
| ![Bar and weather](docs/screenshots/settings-bar.webp) | ![Notifications](docs/screenshots/settings-notifications.webp) |
| *Bar and weather* | *Notifications* |
| ![Sound](docs/screenshots/settings-sound.webp) | ![Screens](docs/screenshots/settings-screens.webp) |
| *Sound* | *Screens* |
| ![Power](docs/screenshots/settings-power.webp) | ![Keyboard](docs/screenshots/settings-keyboard.webp) |
| *Power* | *Keyboard* |
| ![Mouse and touchpad](docs/screenshots/settings-mouse.webp) | ![Tablet](docs/screenshots/settings-tablet.webp) |
| *Mouse and touchpad* | *Tablet* |
| ![Applications](docs/screenshots/settings-applications.webp) | ![Language and region](docs/screenshots/settings-language.webp) |
| *Applications* | *Language and region* |
| ![Date and time](docs/screenshots/settings-date.webp) | ![Accounts](docs/screenshots/settings-accounts.webp) |
| *Date and time* | *Accounts* |
| ![Privacy and security](docs/screenshots/settings-security.webp) | ![Storage](docs/screenshots/settings-storage.webp) |
| *Privacy and security* | *Storage* |
| ![Updates](docs/screenshots/settings-updates.webp) | ![Accessibility](docs/screenshots/settings-accessibility.webp) |
| *Updates* | *Accessibility* |
| ![Shortcuts](docs/screenshots/settings-shortcuts.webp) | ![Custom](docs/screenshots/settings-custom.webp) |
| *Shortcuts* | *Custom* |
| ![System](docs/screenshots/settings-system.webp) | ![Face and fingerprint](docs/screenshots/settings-identity.webp) |
| *System* | *Face and fingerprint* |
| ![Remote access](docs/screenshots/settings-remote.webp) | ![Icons of the bar](docs/screenshots/settings-bar-icons.webp) |
| *Remote access* | *Icons of the bar* |

</details>

Common settings are also in the menus of the bar:

| ![Wi-Fi](docs/screenshots/wifi.webp) | ![Sound](docs/screenshots/sound-menu.webp) |
|:---:|:---:|
| *Wi-Fi* | *Sound* |
| ![System](docs/screenshots/system.webp) | ![Quick settings](docs/screenshots/quick-settings.webp) |
| *System* | *Quick settings* |

### Remote access

**Settings > Remote access** opens the PC to your other machines, and everything is off until you turn it on:

- **SSH**: a terminal on this PC. The keys that open it are listed there, to add or remove, and so are the ones this PC uses.
- **Remote desktop (RDP)**: the screen, with the keyboard, the mouse, the sound and the clipboard, from the client that comes with Windows or from any other. It has its own password, a message says when somebody is connected, and the screen locks when they leave. It uses [hypr-rdp](https://github.com/MuNeNICK/hypr-rdp), a young project built on the PC when you ask for it, which takes several minutes. Keep it to your own network, and go through a VPN from outside.

To go the other way, Remmina (RDP, VNC and SSH) is offered at installation. Once connected, the shortcuts of the desktop go to the other PC; the right Ctrl key gives them back.

### Sound

**Virtual channels** group applications together (media, browser, chat, games…). Each channel has two volumes: what you hear, and what others hear in the mix, for a stream for example.

A microphone **noise reduction** (Sound menu, under the microphone) removes the noise around you and what the PC plays, for every app that uses the usual microphone. It is off at first.

![Sound channels](docs/screenshots/sound-channels.webp)

### Built-in tools

- **Files**: tabs, two panes, drag and drop, network shares (SMB, NFS, SFTP, FTP, WebDAV) and the phone's storage.
  - **Preview**: one click on a file shows what it holds beside the list: pictures, videos, music, PDF, text and code, Word, Excel, PowerPoint, OpenDocument, e-books, fonts, archives. `F3` hides or shows it.
  - **Archives**: opens zip, 7z, rar, tar.* and others, creates zip, 7z and tar.gz, with a password if wanted.
- **Calculator** with functions, variables and graphs.
- **Task manager**.
- **Updates** from the bar: simple-arch itself, pacman, AUR, Flatpak and Snap, with the reason when a package fails.

![Files](docs/screenshots/files.webp)

![Calculator](docs/screenshots/calculator.webp)

![Graph](docs/screenshots/graph.webp)

![Task manager](docs/screenshots/tasks.webp)

### Face and fingerprint

The page only appears on a PC that has an infrared camera or a supported fingerprint reader. Nothing is on until you add a face or a finger, and the password always keeps working.

- **Face**: for the lock screen only. The window guides you, with the picture of the camera, and asks for your password first. No picture is kept, only numbers that stay on the PC. After five unknown faces, only the password is left.
- **Finger**: for the lock screen, and for `sudo` in the terminal if you turn it on. After ten seconds or two wrong fingers, `sudo` asks for the password.

![Face and fingerprint](docs/screenshots/settings-identity.webp)

> The face is convenient, not safer than a password: a well printed photo or someone who looks like you may be accepted.

### Tablet and convertible

- Automatic switch to tablet mode when the screen is folded, with a larger interface.
- Full **on-screen keyboard**, with Ctrl, Alt, Super, AltGr and the arrow keys.
- Automatic rotation of the screen, touch and stylus, with an assistant that learns how your PC folds and turns.
- The PC's own keyboard and touchpad are turned off while the screen is folded.
- **Lid closed with another screen**: the laptop's screen and the rotation turn off, and you have five seconds to click or press a key and go on. Otherwise the PC locks and goes to sleep. When it is kept awake, it only locks. Settings → Power changes that time, or turns the question off: the PC then stays on.

![On-screen keyboard](docs/screenshots/keyboard.webp)

![Portrait](docs/screenshots/portrait.webp)

The assistant asks you to fold and turn the PC, and learns its sensors from it:

<details>
<summary><b>The calibration, step by step</b></summary>

| ![1. Start](docs/screenshots/calibration-1.webp) | ![2. Fold the screen](docs/screenshots/calibration-2.webp) | ![3. Hold it in landscape](docs/screenshots/calibration-3.webp) |
|:---:|:---:|:---:|
| *1. Start* | *2. Fold the screen* | *3. Hold it in landscape* |
| ![4. Turn it](docs/screenshots/calibration-4.webp) | ![5. Check the direction](docs/screenshots/calibration-5.webp) | ![6. Turn it over](docs/screenshots/calibration-6.webp) |
| *4. Turn it* | *5. Check the direction* | *6. Turn it over* |
| ![7. Try it](docs/screenshots/calibration-7.webp) | ![8. Unfold](docs/screenshots/calibration-8.webp) | ![9. Done](docs/screenshots/calibration-9.webp) |
| *7. Try it* | *8. Unfold* | *9. Done* |

</details>

### My Phone

Links an Android phone to the desktop, in the manner of Link to Windows: notifications, messages, calls, contacts, photos, the phone's apps and screen, file sending, clipboard, music, and a hotspot you can turn on from the PC. While its music is heard on the PC, both share one volume: changing one changes the other.

|    ![Home](docs/screenshots/my-phone.webp)     | ![Messages](docs/screenshots/my-phone-messages.webp) | ![Notifications](docs/screenshots/my-phone-notifications.webp) |
| :--------------------------------------------: | :--------------------------------------------------: | :------------------------------------------------------------: |
|                     *Home*                     |                      *Messages*                      |                        *Notifications*                         |
| ![Calls](docs/screenshots/my-phone-calls.webp) |   ![Photos](docs/screenshots/my-phone-photos.webp)   |          ![Apps](docs/screenshots/my-phone-apps.webp)          |
|                    *Calls*                     |                       *Photos*                       |                             *Apps*                             |

It needs the "Link to Windows" app on the phone and a Microsoft account. This part is written in Rust, in `my-phone/`. It has been tried with few phones so far. This project is not affiliated with Microsoft.

### The Custom area

Every PC has its quirks. A Lua file dropped in `~/.config/hypr/custom/` adds a feature, which can be turned on or off in *Settings → Custom*. These files stay on your PC and are never sent to the repository.

For example: turning on a touchpad's illuminated number pad.

## Useful shortcuts

| Keys | Action |
|---|---|
| `Super + H` | Help: every shortcut |
| `Super + Enter` | Terminal |
| `Super + D` | Launcher |
| `Super + E` | Files |
| `Super + M` | Music player: opens the default one, or shows / hides those in the background |
| `Super + C` | Calculator |
| `Super + V` | Clipboard history |
| `Super + I` | Settings |
| `Super + W` | Wallpaper |
| `Super + Q` | Close the window |
| `Super + Shift + S` | Capture an area |
| `Super + L` | Lock |
| `Super + Ctrl + K` | Next keyboard layout |
| `Super + Ctrl + Q` | Power menu |
| `Ctrl + Shift + Esc` | Task manager |

They can be changed in *Settings → Shortcuts*.

Several keyboards can be set up in *Settings → Keyboard*, from the list or by pressing a few keys to recognise them. The shortcuts keep their place on all of them (the number row stays the workspaces on AZERTY as on QWERTY), only the letters follow the layout, and the help shows the right keys.

## Known limits

- Arch Linux only.
- Tested on little hardware: NVIDIA cards and other convertible PCs have not been tried yet.
- Face unlocking has been tried on one PC only, and fingerprints only with a simulated reader.
- The installer does not recognize a Snap program that is already installed.

## Contributing

All help is welcome, with or without AI: bug reports, fixes, translations, ideas. Open an [issue](https://github.com/BKNadir/simple-arch/issues) or a pull request.

Just say which PC you have and how you tested your change.

## Thanks

- [Hyprland](https://hypr.land) and [Quickshell](https://quickshell.org), without which none of this would exist.
- [qs-wallpaper-picker](https://github.com/magetsu002/qs-wallpaper-picker) by magetsu002, whose look inspired the wallpaper picker.
- [Open-Meteo](https://open-meteo.com), which provides the weather data.
- [OpenCV](https://opencv.org) and its [models](https://github.com/opencv/opencv_zoo), which recognize the face, and [fprintd](https://fprint.freedesktop.org), which reads the fingers.
