//! The system's video and sound decoders, looked up when first needed: the phone's other features
//! must not stop working the day a library changes its version.
#![allow(unsafe_code, non_snake_case)]

use std::ffi::{CStr, c_char, c_int, c_void};
use std::ptr::{null, null_mut};

use libloading::Library;

use crate::Outcome;

/// The start of the library's packet.
#[repr(C)]
struct Packet {
    buffer: *mut c_void,
    shown: i64,
    decoded: i64,
    data: *mut u8,
    size: c_int,
}

/// The start of the library's picture.
#[repr(C)]
struct Picture {
    data: [*mut u8; 8],
    strides: [c_int; 8],
    extended: *mut *mut u8,
    width: c_int,
    height: c_int,
    samples: c_int,
    format: c_int,
}

type Any = *mut c_void;
const FAST_BILINEAR: c_int = 1;
const BT709: c_int = 1;

fn library(names: &[&str]) -> Outcome<Library> {
    for name in names {
        // SAFETY: the libraries of the system have no unsound initialiser.
        if let Ok(library) = unsafe { Library::new(*name) } {
            return Ok(library);
        }
    }
    Err(format!("{} is not installed", names[0]).into())
}

/// Defines a set of functions of a library.
macro_rules! functions {
    ($set:ident { $($name:ident: fn($($argument:ty),*) $(-> $result:ty)?;)* }) => {
        struct $set {
            $($name: unsafe extern "C" fn($($argument),*) $(-> $result)?,)*
            _library: Library,
        }

        impl $set {
            fn load(names: &[&str]) -> Outcome<Self> {
                let library = library(names)?;
                // SAFETY: the types are those of the library's headers; the library lives as long as they do.
                unsafe {
                    Ok(Self { $($name: *library.get(stringify!($name).as_bytes())?,)* _library: library })
                }
            }
        }
    };
}

functions!(Codec {
    avcodec_find_decoder_by_name: fn(*const c_char) -> *const c_void;
    avcodec_alloc_context3: fn(*const c_void) -> Any;
    avcodec_open2: fn(Any, *const c_void, *mut Any) -> c_int;
    avcodec_send_packet: fn(Any, *const Packet) -> c_int;
    avcodec_receive_frame: fn(Any, *mut Picture) -> c_int;
    avcodec_free_context: fn(*mut Any);
    av_packet_alloc: fn() -> *mut Packet;
    av_new_packet: fn(*mut Packet, c_int) -> c_int;
    av_packet_unref: fn(*mut Packet);
    av_packet_free: fn(*mut *mut Packet);
});

functions!(Util {
    av_frame_alloc: fn() -> *mut Picture;
    av_frame_free: fn(*mut *mut Picture);
    av_opt_set: fn(Any, *const c_char, *const c_char, c_int) -> c_int;
    av_get_pix_fmt: fn(*const c_char) -> c_int;
    av_log_set_level: fn(c_int);
});

functions!(Scale {
    sws_getCachedContext: fn(Any, c_int, c_int, c_int, c_int, c_int, c_int, c_int, Any, Any, *const f64) -> Any;
    sws_setColorspaceDetails: fn(Any, *const c_int, c_int, *const c_int, c_int, c_int, c_int, c_int) -> c_int;
    sws_getCoefficients: fn(c_int) -> *const c_int;
    sws_scale: fn(Any, *const *const u8, *const c_int, c_int, c_int, *const *mut u8, *const c_int) -> c_int;
    sws_freeContext: fn(Any);
});

/// Whether this holds a picture, and not only the settings of the ones to come: phones may send
/// those alone, ahead of the first picture.
fn has_picture(data: &[u8], hevc: bool) -> bool {
    data.windows(4).filter(|bytes| bytes[..3] == [0, 0, 1]).any(|bytes| {
        if hevc { (bytes[3] >> 1) & 0x3f < 32 } else { matches!(bytes[3] & 0x1f, 1..=5) }
    })
}

pub struct Video {
    hevc: bool,
    codec: Codec,
    util: Util,
    scale: Scale,
    context: Any,
    packet: *mut Packet,
    picture: *mut Picture,
    scaler: Any,
    output: c_int,
}

impl Video {
    pub fn new(name: &CStr) -> Outcome<Self> {
        let codec = Codec::load(&["libavcodec.so", "libavcodec.so.63", "libavcodec.so.62", "libavcodec.so.61"])?;
        let util = Util::load(&["libavutil.so", "libavutil.so.61", "libavutil.so.60", "libavutil.so.59"])?;
        let scale = Scale::load(&["libswscale.so", "libswscale.so.10", "libswscale.so.9", "libswscale.so.8"])?;
        // SAFETY: every pointer comes from the library and is checked before use.
        unsafe {
            const QUIET: c_int = -8;
            (util.av_log_set_level)(QUIET);
            let decoder = (codec.avcodec_find_decoder_by_name)(name.as_ptr());
            if decoder.is_null() {
                return Err("this computer cannot decode the phone's picture".into());
            }
            let context = (codec.avcodec_alloc_context3)(decoder);
            let (packet, picture) = ((codec.av_packet_alloc)(), (util.av_frame_alloc)());
            let output = (util.av_get_pix_fmt)(c"bgr0".as_ptr());
            // From here on dropping it frees everything.
            let video = Self { hevc: name == c"hevc", codec, util, scale, context, packet, picture, scaler: null_mut(), output };
            if context.is_null() || packet.is_null() || picture.is_null() || output < 0 {
                return Err("the decoder did not start".into());
            }
            // A picture must come out as soon as it is in.
            for (option, value) in [(c"flags", c"low_delay"), (c"thread_type", c"slice"), (c"threads", c"4")] {
                (video.util.av_opt_set)(context, option.as_ptr(), value.as_ptr(), 0);
            }
            if (video.codec.avcodec_open2)(context, decoder, null_mut()) < 0 {
                return Err("the decoder did not start".into());
            }
            Ok(video)
        }
    }

    /// Decodes one picture; `target` gives the memory for one of that size, 4 bytes a point, and
    /// everything is skipped when it gives none. Returns the size when a picture came out.
    pub fn decode(&mut self, data: &[u8], mut target: impl FnMut(u32, u32) -> Option<*mut [u8]>) -> Outcome<Option<(u32, u32)>> {
        // SAFETY: the packet holds `data.len()` bytes once allocated; the target is checked to hold the picture.
        unsafe {
            if (self.codec.av_new_packet)(self.packet, c_int::try_from(data.len())?) < 0 {
                return Err("no memory for the picture".into());
            }
            std::ptr::copy_nonoverlapping(data.as_ptr(), (*self.packet).data, data.len());
            let sent = (self.codec.avcodec_send_packet)(self.context, self.packet);
            (self.codec.av_packet_unref)(self.packet);
            if sent < 0 {
                // The decoder complains about settings alone, but keeps them.
                if !has_picture(data, self.hevc) {
                    return Ok(None);
                }
                return Err("the picture is damaged".into());
            }
            let mut size = None;
            while (self.codec.avcodec_receive_frame)(self.context, self.picture) >= 0 {
                let Picture { data, strides, width, height, format, .. } = &*self.picture;
                let (width, height, format) = (*width, *height, *format);
                let Some(target) = target(width as u32, height as u32) else { continue };
                if target.len() < width as usize * height as usize * 4 {
                    return Err("the picture does not fit".into());
                }
                self.scaler = (self.scale.sws_getCachedContext)(
                    self.scaler, width, height, format, width, height, self.output, FAST_BILINEAR, null_mut(), null_mut(), null(),
                );
                if self.scaler.is_null() {
                    return Err("the picture has unknown colours".into());
                }
                let colours = (self.scale.sws_getCoefficients)(BT709);
                (self.scale.sws_setColorspaceDetails)(self.scaler, colours, 0, colours, 1, 0, 1 << 16, 1 << 16);
                let planes = [target.cast::<u8>(), null_mut(), null_mut(), null_mut()];
                let widths = [width * 4, 0, 0, 0];
                (self.scale.sws_scale)(self.scaler, data.as_ptr().cast(), strides.as_ptr(), 0, height, planes.as_ptr(), widths.as_ptr());
                size = Some((width as u32, height as u32));
            }
            Ok(size)
        }
    }
}

impl Drop for Video {
    fn drop(&mut self) {
        // SAFETY: each was made by the library, and its free functions accept null.
        unsafe {
            (self.codec.avcodec_free_context)(&mut self.context);
            (self.codec.av_packet_free)(&mut self.packet);
            (self.util.av_frame_free)(&mut self.picture);
            (self.scale.sws_freeContext)(self.scaler);
        }
    }
}

functions!(Opus {
    opus_decoder_create: fn(i32, c_int, *mut c_int) -> Any;
    opus_decode: fn(Any, *const u8, i32, *mut i16, c_int, c_int) -> c_int;
    opus_decoder_destroy: fn(Any);
});

pub struct Sound {
    opus: Opus,
    decoder: Any,
    channels: usize,
    samples: Vec<i16>,
}

impl Sound {
    pub fn new(rate: u32, channels: u32) -> Outcome<Self> {
        let opus = Opus::load(&["libopus.so.0", "libopus.so"])?;
        let mut error = 0;
        // SAFETY: `error` outlives the call.
        let decoder = unsafe { (opus.opus_decoder_create)(rate as i32, channels as c_int, &mut error) };
        if decoder.is_null() || error != 0 {
            return Err("the sound decoder did not start".into());
        }
        // The longest packet is 120 ms.
        let samples = vec![0; rate as usize * channels as usize * 120 / 1000];
        Ok(Self { opus, decoder, channels: channels as usize, samples })
    }

    /// The samples of one packet.
    pub fn decode(&mut self, data: &[u8]) -> Outcome<&[i16]> {
        let room = (self.samples.len() / self.channels) as c_int;
        // SAFETY: the decoder writes at most `room` samples a channel.
        let count = unsafe {
            (self.opus.opus_decode)(self.decoder, data.as_ptr(), i32::try_from(data.len())?, self.samples.as_mut_ptr(), room, 0)
        };
        let count = usize::try_from(count).map_err(|_| "the sound is damaged")?;
        Ok(&self.samples[..count * self.channels])
    }
}

// SAFETY: the decoder has no tie to the thread that made it, and only its owner uses it.
unsafe impl Send for Sound {}

impl Drop for Sound {
    fn drop(&mut self) {
        // SAFETY: made by the library and freed once.
        unsafe { (self.opus.opus_decoder_destroy)(self.decoder) }
    }
}

#[cfg(test)]
mod tests {
    use std::process::Command;

    use super::*;

    /// A red picture made by the system's tools comes out red, at once.
    #[test]
    fn a_picture_comes_out_at_once_in_its_colours() {
        let source = "color=c=red:s=64x48:r=1:d=1";
        let picture = Command::new("ffmpeg")
            .args(["-v", "error", "-f", "lavfi", "-i", source, "-vf", "scale=out_color_matrix=bt709,format=yuv420p"])
            .args(["-c:v", "libx264", "-tune", "zerolatency", "-f", "h264", "-"])
            .output();
        let Some(picture) = picture.ok().filter(|output| output.status.success()) else { return };
        let mut video = Video::new(c"h264").unwrap();
        let mut memory = vec![0u8; 64 * 48 * 4];
        let size = video.decode(&picture.stdout, |_, _| Some(&mut memory[..])).unwrap();
        assert_eq!(size, Some((64, 48)));
        let point = &memory[..3];
        assert!(point[0] < 10 && point[1] < 10 && point[2] > 245, "{point:?}");
    }

    /// Some phones send the settings alone first, and wait for them to be taken.
    #[test]
    fn settings_alone_are_kept_for_the_picture_after_them() {
        for (codec, encoder) in [(c"h264", "libx264"), (c"hevc", "libx265")] {
            let picture = Command::new("ffmpeg")
                .args(["-v", "quiet", "-f", "lavfi", "-i", "color=c=red:s=64x64:r=1:d=1", "-pix_fmt", "yuv420p"])
                .args(["-c:v", encoder, "-tune", "zerolatency", "-f", codec.to_str().unwrap(), "-"])
                .output();
            let Some(picture) = picture.ok().filter(|output| output.status.success()) else { continue };
            let data = picture.stdout;
            let hevc = codec == c"hevc";
            let first = (0..data.len() - 3).find(|at| has_picture(&data[*at..*at + 4], hevc)).unwrap();
            let (settings, picture) = data.split_at(first);
            let mut video = Video::new(codec).unwrap();
            assert_eq!(video.decode(settings, |_, _| None).unwrap(), None);
            let mut memory = vec![0u8; 64 * 64 * 4];
            assert_eq!(video.decode(picture, |_, _| Some(&mut memory[..])).unwrap(), Some((64, 64)));
        }
    }

    #[test]
    fn damaged_content_is_an_error_not_a_crash() {
        let mut video = Video::new(c"h264").unwrap();
        for seed in 0..50u8 {
            let junk: Vec<u8> = (0..200u8).map(|n| n.wrapping_mul(seed).rotate_left(3)).collect();
            let _ = video.decode(&[&[0, 0, 0, 1, 0x67][..], &junk].concat(), |_, _| None);
        }
        let mut sound = Sound::new(48_000, 2).unwrap();
        assert!(sound.decode(&[0xff; 3]).is_err());
    }
}
