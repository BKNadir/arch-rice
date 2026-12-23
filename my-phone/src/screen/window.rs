//! A window of this computer that shows an app of the phone, or its whole screen.

use std::os::fd::{AsFd, OwnedFd};
use std::sync::Arc;
use std::sync::mpsc::{Receiver, Sender, channel};
use std::time::{Duration, Instant};

use rustix::event::{EventfdFlags, PollFd, PollFlags, Timespec, eventfd, poll};
use rustix::fs::{MemfdFlags, ftruncate, memfd_create};
use serde_json::Value as Json;
use wayland_client::globals::{GlobalList, GlobalListContents, registry_queue_init};
use wayland_client::protocol::{
    wl_buffer, wl_compositor, wl_keyboard, wl_output, wl_pointer, wl_region, wl_registry, wl_seat, wl_shm, wl_shm_pool,
    wl_subcompositor, wl_subsurface, wl_surface, wl_touch,
};
use wayland_client::{Connection, Dispatch, QueueHandle, WEnum, delegate_noop};
use wayland_protocols::wp::cursor_shape::v1::client::{wp_cursor_shape_device_v1, wp_cursor_shape_manager_v1};
use wayland_protocols::wp::viewporter::client::{wp_viewport, wp_viewporter};
use wayland_protocols::xdg::decoration::zv1::client::{zxdg_decoration_manager_v1, zxdg_toplevel_decoration_v1};
use wayland_protocols::xdg::shell::client::{xdg_surface, xdg_toplevel, xdg_wm_base};

use crate::Outcome;
use crate::direct::{Kind, trace};
use crate::screen::decode::Video;
use crate::screen::input::{Input, LEFT, MIDDLE, RIGHT, button, usb_key};
use crate::screen::picture::Picture;

/// How this desktop knows the windows.
const APP: &str = "my-phone";
/// The height of a new window, bar included.
const HEIGHT: i32 = 860;
/// The strip of the phone's buttons, and how sharp it is drawn.
const BAR: i32 = 36;
const BUTTON: i32 = 84;
const SHARP: i32 = 3;
const BUTTONS: [u8; 3] = [button::RECENT, button::HOME, button::BACK];
/// The least time between two moves of the pointer: the phone's screen is no faster.
const PACE: Duration = Duration::from_millis(8);
/// Pictures the desktop may hold at once.
const CANVASES: usize = 4;

/// Sends content to the phone on one of its channels.
pub type Post = Arc<dyn Fn(u32, Vec<u8>) -> Outcome + Send + Sync>;

/// What a window is told.
pub enum News {
    Channel(Kind, u32),
    Picture(Vec<u8>),
    Input(Vec<u8>),
    /// A message about the window and what it says.
    Said(String, Json),
    /// Leaves the app on the phone's screen.
    Home,
    /// Puts the phone's pointer in the middle.
    Middle,
    Close,
}

/// The way to a window.
pub struct Handle {
    news: Sender<News>,
    wake: Arc<OwnedFd>,
}

impl Handle {
    pub fn tell(&self, news: News) {
        let _ = self.news.send(news);
        let _ = rustix::io::write(&*self.wake, &1u64.to_ne_bytes());
    }
}

/// Opens a window that shows itself with its first picture; `closed` is called when it is gone.
pub fn open(title: String, post: Post, closed: impl FnOnce(Outcome) + Send + 'static) -> Outcome<Handle> {
    let (sender, news) = channel();
    let wake = Arc::new(eventfd(0, EventfdFlags::NONBLOCK | EventfdFlags::CLOEXEC)?);
    let handle = Handle { news: sender, wake: wake.clone() };
    std::thread::spawn(move || closed(run(&title, post, &news, &wake)));
    Ok(handle)
}

/// Memory shared with the desktop, holding one picture.
struct Canvas {
    memory: memmap2::MmapMut,
    buffer: wl_buffer::WlBuffer,
    size: (u32, u32),
    /// The desktop is reading it.
    read: bool,
}

impl Canvas {
    #[allow(unsafe_code)]
    fn new(desk: &Desk, size: (u32, u32), format: wl_shm::Format) -> Outcome<Self> {
        let bytes = size.0 as usize * size.1 as usize * 4;
        let file = memfd_create("my-phone", MemfdFlags::CLOEXEC)?;
        ftruncate(&file, bytes as u64)?;
        // SAFETY: the file is this window's own, and never made smaller.
        let memory = unsafe { memmap2::MmapMut::map_mut(&file)? };
        let pool = desk.shm.create_pool(file.as_fd(), i32::try_from(bytes)?, &desk.queue, ());
        let (width, height) = (size.0 as i32, size.1 as i32);
        let buffer = pool.create_buffer(0, width, height, width * 4, format, &desk.queue, ());
        pool.destroy();
        Ok(Self { memory, buffer, size, read: false })
    }
}

impl Drop for Canvas {
    fn drop(&mut self) {
        self.buffer.destroy();
    }
}

/// A part of the window with its own content.
struct Layer {
    surface: wl_surface::WlSurface,
    place: wl_subsurface::WlSubsurface,
    view: wp_viewport::WpViewport,
}

struct Desk {
    queue: QueueHandle<Desk>,
    shm: wl_shm::WlShm,
    surface: wl_surface::WlSurface,
    view: wp_viewport::WpViewport,
    canvases: Vec<Canvas>,
    picture_layer: Layer,
    bar_layer: Layer,
    background: Option<Canvas>,
    bar: Option<Canvas>,
    shapes: Option<wp_cursor_shape_manager_v1::WpCursorShapeManagerV1>,
    pointer: Option<wl_pointer::WlPointer>,
    keyboard: Option<wl_keyboard::WlKeyboard>,
    touch: Option<wl_touch::WlTouch>,

    configured: bool,
    /// The size the desktop asked for, 0 when it does not mind.
    asked: (i32, i32),
    size: (i32, i32),
    closed: bool,
    mapped: bool,
    /// Something must be put in its place again.
    moved: bool,
    /// The size of the pictures, and where they are in the window: across, down, width, height.
    shown: Option<(u32, u32)>,
    area: [i32; 4],

    /// The phone's screen: its size upright, its turn in quarters, and whether it shows its own buttons.
    phone: Option<(u32, u32)>,
    turn: i64,
    own_buttons: bool,

    post: Post,
    picture_channel: Option<u32>,
    input_channel: Option<u32>,
    picture: Picture,
    input: Input,
    place: (f64, f64),
    last_move: Option<Instant>,
    /// The wheel's fine movement since the last frame, its notches when the mouse has them, and
    /// what was too little to tell.
    rolled: [f64; 2],
    notches: [i32; 2],
    rest: [f64; 2],
    /// The button of the strip being held.
    pressed: Option<u8>,
    /// The desktop's number of each finger, and where the finger is.
    fingers: Vec<Option<(i32, (i32, i32))>>,
}

/// The largest place of the picture's shape in a room.
fn fit((width, height): (u32, u32), room: (i32, i32)) -> [i32; 4] {
    let (width, height) = (f64::from(width.max(1)), f64::from(height.max(1)));
    let scale = (f64::from(room.0) / width).min(f64::from(room.1) / height);
    let size = [(width * scale).round() as i32, (height * scale).round() as i32].map(|side| side.max(1));
    [(room.0 - size[0]) / 2, (room.1 - size[1]) / 2, size[0], size[1]]
}

/// The three buttons, white on nothing: the list of apps, home, back.
fn draw_buttons(memory: &mut [u8]) {
    let (width, height) = (BUTTON * SHARP, BAR * SHARP);
    let radius = f64::from(7 * SHARP);
    for (index, point) in memory.chunks_exact_mut(4).enumerate() {
        let row = width * BUTTONS.len() as i32;
        let (x, y) = (index as i32 % row, index as i32 / row);
        let (across, down) = (f64::from(x % width - width / 2) + 0.5, f64::from(y - height / 2) + 0.5);
        // How far the point is outside each outline.
        let outline = match x / width {
            0 => across.abs().max(down.abs()) - radius * 0.86,
            1 => across.hypot(down) - radius,
            // A triangle that points to the left.
            _ => (down.abs() * 0.866 - across * 0.5 - radius * 0.5).max(across - radius * 0.5),
        };
        let light = (f64::from(SHARP) * 0.8 + 0.5 - outline.abs()).clamp(0.0, 1.0) * 0.8;
        point.fill((light * 255.0) as u8);
    }
}

impl Desk {
    /// The size of the phone's screen as it is held now.
    fn held(&self) -> Option<(u32, u32)> {
        self.phone.map(|(width, height)| if self.turn % 2 == 1 { (height, width) } else { (width, height) })
    }

    /// Whether the phone is held sideways while its pictures still come upright.
    fn is_turned(&self) -> bool {
        let (Some(held), Some(shown)) = (self.held(), self.shown) else { return false };
        self.turn % 2 == 1 && (held.0 > held.1) != (shown.0 > shown.1)
    }

    fn picture_size(&self) -> Option<(u32, u32)> {
        let size = self.shown?;
        Some(if self.is_turned() { (size.1, size.0) } else { size })
    }

    fn bar_height(&self) -> i32 {
        if self.own_buttons { 0 } else { BAR }
    }

    /// Puts everything in its place, once there is something to show.
    fn arrange(&mut self) -> Outcome {
        let Some(picture) = self.picture_size().filter(|_| self.configured) else { return Ok(()) };
        let bar = self.bar_height();
        if self.size.0 <= 0 || self.size.1 <= 0 {
            let height = if picture.0 > picture.1 { HEIGHT * 6 / 10 } else { HEIGHT } - bar;
            let width = (f64::from(height) * f64::from(picture.0) / f64::from(picture.1)).round() as i32;
            self.size = (width, height + bar);
        }
        let (width, height) = self.size;
        self.area = fit(picture, (width, (height - bar).max(1)));
        let [left, top, shown_width, shown_height] = self.area;
        let layer = &self.picture_layer;
        layer.place.set_position(left, top);
        layer.view.set_destination(shown_width, shown_height);
        layer.surface.set_buffer_transform(match (self.is_turned(), self.turn) {
            (false, _) => wl_output::Transform::Normal,
            (true, 1) => wl_output::Transform::_270,
            (true, _) => wl_output::Transform::_90,
        });
        layer.surface.commit();

        if self.bar.is_none() {
            let size = ((BUTTON * SHARP) as u32 * BUTTONS.len() as u32, (BAR * SHARP) as u32);
            let mut bar = Canvas::new(self, size, wl_shm::Format::Argb8888)?;
            draw_buttons(&mut bar.memory);
            self.bar = Some(bar);
        }
        let bar_width = BUTTON * BUTTONS.len() as i32;
        let layer = &self.bar_layer;
        layer.place.set_position((width - bar_width) / 2, height - BAR);
        layer.view.set_destination(bar_width, BAR);
        layer.surface.attach(self.bar.as_ref().filter(|_| bar > 0).map(|bar| &bar.buffer), 0, 0);
        layer.surface.damage_buffer(0, 0, i32::MAX, i32::MAX);
        layer.surface.commit();

        if self.background.is_none() {
            self.background = Some(Canvas::new(self, (1, 1), wl_shm::Format::Xrgb8888)?);
        }
        self.view.set_destination(width, height);
        self.surface.attach(self.background.as_ref().map(|background| &background.buffer), 0, 0);
        self.surface.damage_buffer(0, 0, i32::MAX, i32::MAX);
        self.surface.commit();
        self.mapped = true;
        self.moved = false;
        Ok(())
    }

    /// A canvas of that size nobody reads.
    fn free_canvas(&mut self, size: (u32, u32)) -> Outcome<Option<usize>> {
        if self.canvases.first().is_some_and(|canvas| canvas.size != size) {
            self.canvases.clear();
        }
        if let Some(free) = self.canvases.iter().position(|canvas| !canvas.read) {
            return Ok(Some(free));
        }
        if self.canvases.len() >= CANVASES {
            return Ok(None);
        }
        let canvas = Canvas::new(self, size, wl_shm::Format::Xrgb8888)?;
        self.canvases.push(canvas);
        Ok(Some(self.canvases.len() - 1))
    }

    fn show(&mut self, index: usize) -> Outcome {
        let canvas = &mut self.canvases[index];
        canvas.read = true;
        let resized = self.shown.replace(canvas.size) != Some(canvas.size);
        self.picture_layer.surface.attach(Some(&canvas.buffer), 0, 0);
        self.picture_layer.surface.damage_buffer(0, 0, i32::MAX, i32::MAX);
        if resized || self.moved || !self.mapped {
            // This also shows the picture.
            return self.arrange();
        }
        self.picture_layer.surface.commit();
        Ok(())
    }

    fn send_changes(&mut self) {
        if let Some(channel) = self.input_channel
            && let Some(changes) = self.input.changes()
        {
            let _ = (self.post)(channel, changes);
        }
    }

    /// A place of the window on the phone's screen; nothing outside of it, unless `anyway`.
    fn on_phone(&self, (x, y): (f64, f64), anyway: bool) -> Option<(i32, i32)> {
        let (width, height) = self.held().or(self.input.size).or(self.picture_size())?;
        let [left, top, shown_width, shown_height] = self.area.map(f64::from);
        let (across, down) = ((x - left) / shown_width, (y - top) / shown_height);
        let inside = (0.0..1.0).contains(&across) && (0.0..1.0).contains(&down);
        let place = |part: f64, size: u32| (part.clamp(0.0, 1.0) * f64::from(size)).min(f64::from(size) - 1.0) as i32;
        (inside || anyway).then(|| (place(across, width), place(down, height)))
    }

    /// The phone's button at a place of the window.
    fn bar_button(&self, (x, y): (f64, f64)) -> Option<u8> {
        let left = f64::from((self.size.0 - BUTTON * BUTTONS.len() as i32) / 2);
        let index = ((x - left) / f64::from(BUTTON)).floor();
        let inside = y >= f64::from(self.size.1 - self.bar_height()) && (0.0..BUTTONS.len() as f64).contains(&index);
        inside.then(|| BUTTONS[index as usize])
    }

    fn click(&mut self, code: u32, held: bool) {
        /// The mouse's button for going back.
        const SIDE: u32 = 0x113;
        let button = match code {
            0x110 => LEFT,
            0x111 => RIGHT,
            0x112 => MIDDLE,
            SIDE => {
                self.input.hands.key(button::BACK, held);
                return self.send_changes();
            }
            _ => return,
        };
        if !held && let Some(key) = self.pressed.take() {
            self.input.hands.key(key, false);
            return self.send_changes();
        }
        if held && let Some(key) = self.bar_button(self.place) {
            self.pressed = Some(key);
            self.input.hands.key(key, true);
            return self.send_changes();
        }
        let Some((x, y)) = self.on_phone(self.place, !held) else { return };
        self.input.hands.point(x, y);
        // The place first: a press where the pointer was would hit something else.
        self.send_changes();
        self.input.hands.button(button, held);
        self.send_changes();
    }

    /// The wheel, in 120ths of a notch.
    fn wheel(&mut self) {
        /// How far a touchpad goes for one notch.
        const NOTCH: f64 = 15.0;
        let mut turns = std::mem::take(&mut self.notches);
        let rolled = std::mem::take(&mut self.rolled);
        if turns == [0, 0] {
            for side in 0..2 {
                self.rest[side] += rolled[side] / NOTCH * 120.0;
                turns[side] = self.rest[side].trunc() as i32;
                self.rest[side] = self.rest[side].fract();
            }
        }
        if turns != [0, 0]
            && let Some((x, y)) = self.on_phone(self.place, false)
        {
            self.input.hands.point(x, y);
            // The desktop counts downwards, the phone upwards.
            self.input.hands.wheel(turns[0], -turns[1]);
            self.send_changes();
        }
    }

    fn finger_down(&mut self, id: i32, place: (f64, f64)) {
        if let Some(key) = self.bar_button(place) {
            for held in [true, false] {
                self.input.hands.key(key, held);
                self.send_changes();
            }
            return;
        }
        let Some((x, y)) = self.on_phone(place, false) else { return };
        let free = self.fingers.iter().position(Option::is_none).unwrap_or(self.fingers.len());
        self.fingers.resize(self.fingers.len().max(free + 1), None);
        self.fingers[free] = Some((id, (x, y)));
        self.input.hands.finger(free as u8, x, y, true);
        self.send_changes();
    }

    /// A finger moved, or left when `place` is nothing.
    fn finger_moved(&mut self, id: i32, place: Option<(f64, f64)>) {
        let Some(finger) = self.fingers.iter().position(|finger| finger.is_some_and(|(known, _)| known == id)) else { return };
        let now = place.and_then(|place| self.on_phone(place, true));
        let Some((_, last)) = self.fingers[finger] else { return };
        let (x, y) = now.unwrap_or(last);
        self.fingers[finger] = now.map(|now| (id, now));
        self.input.hands.finger(finger as u8, x, y, now.is_some());
        self.send_changes();
    }

    fn said(&mut self, target: &str, body: &Json) {
        let number = |name: &str| body[name].as_i64().or_else(|| body[name].as_str()?.parse().ok());
        let size = |name| number(name).and_then(|side| u32::try_from(side).ok()).filter(|side| *side > 0);
        match target {
            "/mirror/phone/deviceResolutionChanged" => {
                if let (Some(width), Some(height)) = (size("width"), size("height")) {
                    self.phone = Some((width, height));
                }
            }
            "/mirror/phone/orientationChanged" => self.turn = number("orientationInfo").unwrap_or(0).rem_euclid(4),
            "/mirror/phone/navigationMode" => self.own_buttons = number("NavigationMode").unwrap_or(0) != 0,
            _ => return,
        }
        self.moved = true;
    }

    /// Takes what the phone sent for this window.
    fn hear(&mut self, item: News) -> Outcome {
        match item {
            News::Channel(Kind::Picture, channel) => self.picture_channel = Some(channel),
            News::Channel(Kind::Input, channel) => self.input_channel = Some(channel),
            News::Channel(..) => {}
            News::Picture(content) => self.picture.receive(&content, Instant::now())?,
            News::Input(content) => {
                if let (Some(reply), Some(channel)) = (self.input.receive(&content)?, self.input_channel) {
                    (self.post)(channel, reply)?;
                }
            }
            News::Said(target, body) => self.said(&target, &body),
            News::Home => {
                for held in [true, false] {
                    self.input.hands.key(button::HOME, held);
                    self.send_changes();
                }
            }
            News::Middle => {
                if let Some((width, height)) = self.held().or(self.input.size).or(self.picture_size()) {
                    self.input.hands.point(width as i32 / 2, height as i32 / 2);
                    self.send_changes();
                }
            }
            News::Close => self.closed = true,
        }
        Ok(())
    }

    fn send_replies(&mut self) -> Outcome {
        let Some(channel) = self.picture_channel else { return Ok(()) };
        self.picture.replies().into_iter().try_for_each(|reply| (self.post)(channel, reply))
    }
}

fn run(title: &str, post: Post, news: &Receiver<News>, wake: &OwnedFd) -> Outcome {
    /// A picture may be waiting for the ones before it.
    const NAP: Timespec = Timespec { tv_sec: 0, tv_nsec: 20_000_000 };
    let connection = Connection::connect_to_env()?;
    let (globals, mut events) = registry_queue_init::<Desk>(&connection)?;
    let mut desk = Desk::new(title, post, &globals, &events.handle())?;
    let mut decoder: Option<(u32, Video)> = None;
    let start = Instant::now();
    let mut pictures = 0u32;
    // For the trace: pictures shown, those the desktop had no room for, and the time decoding took.
    let (mut shown, mut skipped, mut decoding, mut slowest) = (0u32, 0u32, Duration::ZERO, Duration::ZERO);
    let mut second = start;
    while !desk.closed {
        if second.elapsed() >= Duration::from_secs(1) {
            let tally = desk.picture.tally.take();
            trace(|| format!("transfer: smooth? shown {shown}, skipped {skipped}, decoding {decoding:?}, slowest {slowest:?}, {tally:?}"));
            (shown, skipped, decoding, slowest) = Default::default();
            second = Instant::now();
        }
        events.dispatch_pending(&mut desk)?;
        for item in news.try_iter() {
            desk.hear(item)?;
        }
        while let Some(shot) = desk.picture.next(Instant::now()) {
            let codec = desk.picture.format.map_or(0, |format| format.codec);
            if decoder.as_ref().is_none_or(|(known, _)| *known != codec) {
                decoder = Some((codec, Video::new(if codec == 0 { c"h264" } else { c"hevc" })?));
            }
            let Some((_, video)) = &mut decoder else { continue };
            let mut free = None;
            let before = Instant::now();
            // Pictures often come several at once: only the newest is worth showing.
            let newest = !desk.picture.is_ready();
            let decoded = video.decode(&shot.data, |width, height| {
                if !newest {
                    return None;
                }
                free = desk.free_canvas((width, height)).ok().flatten();
                Some(&raw mut desk.canvases[free?].memory[..])
            });
            decoding += before.elapsed();
            slowest = slowest.max(before.elapsed());
            match (decoded, free) {
                (Ok(Some(size)), Some(index)) => {
                    shown += 1;
                    desk.show(index)?;
                    pictures += 1;
                    if pictures == 1 {
                        trace(|| format!("transfer: first picture {size:?} after {:?}", start.elapsed()));
                    }
                    desk.picture.shown(shot.number, start.elapsed());
                }
                // The desktop has enough to show, or the picture comes later.
                (Ok(_), _) => {
                    skipped += 1;
                    desk.picture.shown(shot.number, start.elapsed());
                }
                (Err(e), _) => {
                    trace(|| format!("dropped: picture {}: {e}", shot.number));
                    desk.picture.start_over();
                }
            }
        }
        if desk.moved && desk.mapped {
            desk.arrange()?;
        }
        desk.send_replies()?;
        connection.flush()?;
        let Some(reading) = events.prepare_read() else { continue };
        let mut sources = [
            PollFd::from_borrowed_fd(reading.connection_fd(), PollFlags::IN),
            PollFd::from_borrowed_fd(wake.as_fd(), PollFlags::IN),
        ];
        match poll(&mut sources, Some(&NAP)) {
            Ok(_) | Err(rustix::io::Errno::INTR) => {}
            Err(e) => return Err(e.into()),
        }
        if sources[0].revents().is_empty() {
            drop(reading);
        } else {
            reading.read()?;
        }
        let _ = rustix::io::read(wake, &mut [0u8; 8]);
    }
    trace(|| format!("transfer: window over after {pictures} pictures in {:?}", start.elapsed()));
    desk.input.hands.release();
    desk.send_changes();
    desk.picture.stop();
    desk.send_replies()
}

impl Desk {
    fn new(title: &str, post: Post, globals: &GlobalList, queue: &QueueHandle<Self>) -> Outcome<Self> {
        let compositor: wl_compositor::WlCompositor = globals.bind(queue, 4..=6, ())?;
        let parts: wl_subcompositor::WlSubcompositor = globals.bind(queue, 1..=1, ())?;
        let views: wp_viewporter::WpViewporter = globals.bind(queue, 1..=1, ())?;
        let base: xdg_wm_base::XdgWmBase = globals.bind(queue, 1..=6, ())?;
        let _: wl_seat::WlSeat = globals.bind(queue, 5..=8, ())?;
        let surface = compositor.create_surface(queue, ());
        let toplevel = base.get_xdg_surface(&surface, queue, ()).get_toplevel(queue, ());
        toplevel.set_app_id(APP.into());
        toplevel.set_title(title.into());
        toplevel.set_min_size(160, 160);
        if let Ok(decorations) = globals.bind::<zxdg_decoration_manager_v1::ZxdgDecorationManagerV1, _, _>(queue, 1..=1, ()) {
            let decoration = decorations.get_toplevel_decoration(&toplevel, queue, ());
            decoration.set_mode(zxdg_toplevel_decoration_v1::Mode::ServerSide);
        }
        let layer = || {
            let part = compositor.create_surface(queue, ());
            let place = parts.get_subsurface(&part, &surface, queue, ());
            place.set_desync();
            // The window itself gets the pointer everywhere.
            let nothing = compositor.create_region(queue, ());
            part.set_input_region(Some(&nothing));
            nothing.destroy();
            Layer { view: views.get_viewport(&part, queue, ()), surface: part, place }
        };
        let (picture_layer, bar_layer) = (layer(), layer());
        let view = views.get_viewport(&surface, queue, ());
        surface.commit();
        Ok(Self {
            queue: queue.clone(),
            shm: globals.bind(queue, 1..=1, ())?,
            surface,
            view,
            canvases: Vec::new(),
            picture_layer,
            bar_layer,
            background: None,
            bar: None,
            shapes: globals.bind(queue, 1..=1, ()).ok(),
            pointer: None,
            keyboard: None,
            touch: None,
            configured: false,
            asked: (0, 0),
            size: (0, 0),
            closed: false,
            mapped: false,
            moved: false,
            shown: None,
            area: [0, 0, 1, 1],
            phone: None,
            turn: 0,
            own_buttons: false,
            post,
            picture_channel: None,
            input_channel: None,
            picture: Picture::default(),
            input: Input::new(),
            place: (0.0, 0.0),
            last_move: None,
            rolled: [0.0; 2],
            notches: [0; 2],
            rest: [0.0; 2],
            pressed: None,
            fingers: Vec::new(),
        })
    }
}

/// Says what a window does with one kind of the desktop's events.
macro_rules! hears {
    ($object:ty, $event:ty, |$desk:ident, $from:ident, $what:ident, $queue:ident| $body:block) => {
        impl Dispatch<$object, ()> for Desk {
            fn event($desk: &mut Self, $from: &$object, $what: $event, (): &(), _: &Connection, $queue: &QueueHandle<Self>) $body
        }
    };
}

hears!(xdg_wm_base::XdgWmBase, xdg_wm_base::Event, |_desk, base, event, _queue| {
    if let xdg_wm_base::Event::Ping { serial } = event {
        base.pong(serial);
    }
});

hears!(xdg_surface::XdgSurface, xdg_surface::Event, |desk, window, event, _queue| {
    if let xdg_surface::Event::Configure { serial } = event {
        window.ack_configure(serial);
        desk.configured = true;
        if desk.asked.0 > 0 && desk.asked.1 > 0 {
            desk.size = desk.asked;
        }
        desk.moved = true;
    }
});

hears!(xdg_toplevel::XdgToplevel, xdg_toplevel::Event, |desk, _window, event, _queue| {
    match event {
        xdg_toplevel::Event::Configure { width, height, .. } => desk.asked = (width, height),
        xdg_toplevel::Event::Close => desk.closed = true,
        _ => {}
    }
});

hears!(wl_buffer::WlBuffer, wl_buffer::Event, |desk, buffer, event, _queue| {
    if let wl_buffer::Event::Release = event
        && let Some(canvas) = desk.canvases.iter_mut().find(|canvas| canvas.buffer == *buffer)
    {
        canvas.read = false;
    }
});

hears!(wl_seat::WlSeat, wl_seat::Event, |desk, seat, event, queue| {
    let wl_seat::Event::Capabilities { capabilities: WEnum::Value(devices) } = event else { return };
    if devices.contains(wl_seat::Capability::Pointer) && desk.pointer.is_none() {
        desk.pointer = Some(seat.get_pointer(queue, ()));
    }
    if devices.contains(wl_seat::Capability::Keyboard) && desk.keyboard.is_none() {
        desk.keyboard = Some(seat.get_keyboard(queue, ()));
    }
    if devices.contains(wl_seat::Capability::Touch) && desk.touch.is_none() {
        desk.touch = Some(seat.get_touch(queue, ()));
    }
});

hears!(wl_pointer::WlPointer, wl_pointer::Event, |desk, pointer, event, queue| {
    match event {
        wl_pointer::Event::Enter { serial, surface_x, surface_y, .. } => {
            desk.place = (surface_x, surface_y);
            if let Some(shapes) = &desk.shapes {
                let device = shapes.get_pointer(pointer, queue, ());
                device.set_shape(serial, wp_cursor_shape_device_v1::Shape::Default);
                device.destroy();
            }
        }
        wl_pointer::Event::Motion { surface_x, surface_y, .. } => {
            desk.place = (surface_x, surface_y);
            let now = Instant::now();
            if desk.last_move.is_some_and(|last| now - last < PACE) || desk.pressed.is_some() {
                return;
            }
            if let Some((x, y)) = desk.on_phone(desk.place, false) {
                desk.last_move = Some(now);
                desk.input.hands.point(x, y);
                desk.send_changes();
            }
        }
        wl_pointer::Event::Button { button, state, .. } => {
            desk.click(button, state == WEnum::Value(wl_pointer::ButtonState::Pressed));
        }
        wl_pointer::Event::Axis { axis: WEnum::Value(axis), value, .. } => {
            desk.rolled[usize::from(axis == wl_pointer::Axis::VerticalScroll)] += value;
        }
        wl_pointer::Event::AxisValue120 { axis: WEnum::Value(axis), value120 } => {
            desk.notches[usize::from(axis == wl_pointer::Axis::VerticalScroll)] += value120;
        }
        wl_pointer::Event::Frame => desk.wheel(),
        _ => {}
    }
});

hears!(wl_keyboard::WlKeyboard, wl_keyboard::Event, |desk, _keyboard, event, _queue| {
    match event {
        // The phone repeats a held key by itself.
        wl_keyboard::Event::Key { key, state: WEnum::Value(state @ (wl_keyboard::KeyState::Pressed | wl_keyboard::KeyState::Released)), .. } => {
            if let Some(key) = usb_key(key) {
                desk.input.hands.key(key, state == wl_keyboard::KeyState::Pressed);
                desk.send_changes();
            }
        }
        wl_keyboard::Event::Leave { .. } => {
            desk.input.hands.release();
            desk.send_changes();
        }
        _ => {}
    }
});

hears!(wl_touch::WlTouch, wl_touch::Event, |desk, _touch, event, _queue| {
    match event {
        wl_touch::Event::Down { id, x, y, .. } => desk.finger_down(id, (x, y)),
        wl_touch::Event::Motion { id, x, y, .. } => desk.finger_moved(id, Some((x, y))),
        wl_touch::Event::Up { id, .. } => desk.finger_moved(id, None),
        wl_touch::Event::Cancel => {
            desk.fingers.clear();
            desk.input.hands.release();
            desk.send_changes();
        }
        _ => {}
    }
});

impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for Desk {
    fn event(
        _: &mut Self,
        _: &wl_registry::WlRegistry,
        _: wl_registry::Event,
        _: &GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

delegate_noop!(Desk: wl_compositor::WlCompositor);
delegate_noop!(Desk: wl_subcompositor::WlSubcompositor);
delegate_noop!(Desk: wl_subsurface::WlSubsurface);
delegate_noop!(Desk: wl_region::WlRegion);
delegate_noop!(Desk: wl_shm_pool::WlShmPool);
delegate_noop!(Desk: wp_viewporter::WpViewporter);
delegate_noop!(Desk: wp_viewport::WpViewport);
delegate_noop!(Desk: wp_cursor_shape_manager_v1::WpCursorShapeManagerV1);
delegate_noop!(Desk: wp_cursor_shape_device_v1::WpCursorShapeDeviceV1);
delegate_noop!(Desk: zxdg_decoration_manager_v1::ZxdgDecorationManagerV1);
delegate_noop!(Desk: ignore wl_shm::WlShm);
delegate_noop!(Desk: ignore wl_surface::WlSurface);
delegate_noop!(Desk: ignore zxdg_toplevel_decoration_v1::ZxdgToplevelDecorationV1);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_picture_keeps_its_shape() {
        assert_eq!(fit((1080, 2400), (540, 2000)), [0, 400, 540, 1200]);
        assert_eq!(fit((1000, 1000), (300, 100)), [100, 0, 100, 100]);
    }

    /// Opens a real window for a few seconds: run it by hand, on a desktop.
    #[test]
    #[ignore = "opens a window"]
    fn a_window_shows_a_moving_picture() {
        const RATE: usize = 60;
        let video = std::process::Command::new("ffmpeg")
            .args(["-v", "error", "-f", "lavfi", "-i", "testsrc2=s=1080x2400:r=60:d=8", "-pix_fmt", "yuv420p", "-c:v", "libx264"])
            .args(["-preset", "ultrafast", "-tune", "zerolatency", "-x264-params", "aud=1", "-f", "h264", "-"])
            .output()
            .unwrap()
            .stdout;
        let mark = [0, 0, 0, 1, 9];
        let starts: Vec<usize> = (0..video.len() - 5).filter(|at| video[*at..*at + 5] == mark).collect();
        assert_eq!(starts.len(), RATE * 8);
        let numbers = |values: &[u32]| values.iter().flat_map(|value| value.to_le_bytes()).collect::<Vec<u8>>();
        let packet = |kind: u32, body: Vec<u8>| [numbers(&[kind, 0, body.len() as u32]), body].concat();

        let (told, heard) = channel();
        let post: Post = Arc::new(move |channel, content| Ok(told.send((channel, Instant::now(), content))?));
        let (gone, over) = channel();
        let handle = open("My Phone".into(), post, move |result| gone.send(result.map_err(|e| e.to_string())).unwrap()).unwrap();
        handle.tell(News::Channel(Kind::Picture, 1));
        handle.tell(News::Channel(Kind::Input, 2));
        handle.tell(News::Input(crate::direct::frame(5, &[&numbers(&[3, 9, 1080, 2400, 10, 0])])));
        handle.tell(News::Picture(packet(1, numbers(&[6, 1080, 2400, 60, 0, 0, 1, 60, 1080, 2400, 0]))));
        let first = loop {
            let (channel, _, content) = heard.recv_timeout(Duration::from_secs(5)).unwrap();
            if channel == 1 && content[..4] == [2, 0, 0, 0] {
                break u32::from_le_bytes(content[12..16].try_into().unwrap());
            }
        };
        let start = Instant::now();
        let mut sent = Vec::new();
        for (index, at) in starts.iter().enumerate() {
            let end = starts.get(index + 1).copied().unwrap_or(video.len());
            let pieces: Vec<&[u8]> = video[*at..end].chunks(1200).collect();
            for (piece, data) in pieces.iter().enumerate() {
                let mut body = numbers(&[if index == 0 { 2 } else { 0 }, first + index as u32, 0, 0, 0, (end - at) as u32]);
                body.extend(numbers(&[pieces.len() as u32, piece as u32 * 1200, 0, data.len() as u32]));
                body.extend_from_slice(data);
                handle.tell(News::Picture(packet(4, body)));
            }
            sent.push(Instant::now());
            std::thread::sleep((start + Duration::from_secs(1) * (index as u32 + 1) / RATE as u32).saturating_duration_since(Instant::now()));
        }
        handle.tell(News::Close);
        assert_eq!(over.recv_timeout(Duration::from_secs(5)).unwrap(), Ok(()));
        let mut delays = Vec::new();
        for (channel, when, content) in heard.try_iter() {
            if channel == 1 && content[12..16] == numbers(&[0x81]) {
                let number = u32::from_le_bytes(content[16..20].try_into().unwrap());
                delays.push(when - sent[(number - first) as usize]);
            }
        }
        delays.sort_unstable();
        println!("{} pictures of {}, shown after {:?}, at worst {:?}", delays.len(), starts.len(), delays[delays.len() / 2], delays.last());
        assert!(delays.len() > starts.len() * 9 / 10);
    }

    #[test]
    fn the_buttons_are_drawn_in_their_places() {
        let width = (BUTTON * SHARP) as usize;
        let row = width * BUTTONS.len() * 4;
        let mut memory = vec![0u8; row * (BAR * SHARP) as usize];
        draw_buttons(&mut memory);
        for button in 0..BUTTONS.len() {
            let lit = memory.chunks(row).flat_map(|line| line[button * width * 4..][..width * 4].iter());
            assert!(lit.filter(|byte| **byte > 100).count() > 200, "button {button}");
        }
        // Nothing touches the edges.
        assert!(memory[..row].iter().chain(&memory[memory.len() - row..]).all(|byte| *byte == 0));
    }
}
