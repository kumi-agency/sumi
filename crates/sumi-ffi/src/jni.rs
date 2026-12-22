//! JNI exports for the hand-written Kotlin bindings in
//! `android/sumi-compose/src/main/kotlin/agency/kumi/sumi/ffi`, which call
//! them through `agency.kumi.sumi.ffi.SumiNative`.
//!
//! Strings come in as UTF-8 byte arrays (Kotlin's `encodeToByteArray`), not
//! as `jstring`, whose JNI encoding is modified UTF-8. Values go out as one
//! byte array in the format of [`crate::flat`], which also carries errors
//! and panics, so no function here throws a Java exception itself. A `null`
//! return means a JNI call failed and left its own exception pending, such
//! as an `OutOfMemoryError`.
//!
//! Every function catches panics, so that none unwinds into the JVM.

#![allow(unsafe_code)]

use std::panic::{catch_unwind, AssertUnwindSafe};
use std::ptr;

use jni::objects::{JByteArray, JClass};
use jni::sys::{jboolean, jbyteArray, jint, jlong, JNI_TRUE};
use jni::JNIEnv;

use crate::flat;
use crate::{ParseOptions, StreamParser, SumiError};

/// Option bits, see `SumiNative.flags` in Kotlin and [`crate::options_from_flags`].
fn options(flags: jint) -> Option<ParseOptions> {
    // The bits are the same as an unsigned number.
    crate::options_from_flags(flags as u32)
}

/// Reads a UTF-8 byte array. Kotlin encodes strings itself, replacing lone
/// surrogates, so the bytes are valid UTF-8; invalid bytes would be replaced.
fn string(env: &JNIEnv, bytes: &JByteArray) -> Option<String> {
    let bytes = env.convert_byte_array(bytes).ok()?;
    Some(match String::from_utf8(bytes) {
        Ok(s) => s,
        Err(e) => String::from_utf8_lossy(e.as_bytes()).into_owned(),
    })
}

/// Runs `f` and returns its response as a Java byte array, turning an error
/// or a panic into an error response.
fn respond(env: &JNIEnv, f: impl FnOnce() -> Result<Vec<u8>, SumiError>) -> jbyteArray {
    let buf = flat::respond(f);
    env.byte_array_from_slice(&buf)
        .map_or(ptr::null_mut(), JByteArray::into_raw)
}

/// The parser behind a handle from [`parserNew`](Java_agency_kumi_sumi_ffi_SumiNative_parserNew).
///
/// # Safety
///
/// `handle` must come from `parserNew` and must not have been freed. The
/// Kotlin `StreamParser` counts calls in flight so that it frees the handle
/// only after the last one returns.
unsafe fn parser<'a>(handle: jlong) -> &'a StreamParser {
    assert!(handle != 0, "null StreamParser handle");
    // SAFETY: see above; `StreamParser` is `Sync`, so a shared reference
    // may be used from any thread.
    unsafe { &*(handle as *const StreamParser) }
}

#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_formatVersion(
    _env: JNIEnv,
    _class: JClass,
) -> jint {
    jint::from(flat::FORMAT_VERSION)
}

#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_parse(
    env: JNIEnv,
    _class: JClass,
    markdown: JByteArray,
    flags: jint,
) -> jbyteArray {
    let Some(markdown) = string(&env, &markdown) else {
        return ptr::null_mut();
    };
    respond(&env, || {
        Ok(flat::encode(&crate::parse(markdown, options(flags))))
    })
}

#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_setTaskChecked(
    env: JNIEnv,
    _class: JClass,
    markdown: JByteArray,
    block_id: jlong,
    checked: jboolean,
) -> jbyteArray {
    let Some(markdown) = string(&env, &markdown) else {
        return ptr::null_mut();
    };
    respond(&env, || {
        // A Kotlin `ULong` crosses as the `Long` with the same bits.
        let block_id = block_id as u64;
        let edited = crate::set_task_checked(markdown, block_id, checked == JNI_TRUE);
        Ok(flat::encode(&edited))
    })
}

#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_renderHtml(
    env: JNIEnv,
    _class: JClass,
    markdown: JByteArray,
    title: JByteArray,
    css: JByteArray,
    print: jboolean,
) -> jbyteArray {
    let (Some(markdown), Some(title), Some(css)) = (
        string(&env, &markdown),
        string(&env, &title),
        string(&env, &css),
    ) else {
        return ptr::null_mut();
    };
    respond(&env, || {
        Ok(flat::encode(&crate::render_html(
            markdown,
            title,
            css,
            print == JNI_TRUE,
        )))
    })
}

#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_highlightCode(
    env: JNIEnv,
    _class: JClass,
    code: JByteArray,
    language: JByteArray,
) -> jbyteArray {
    let (Some(code), Some(language)) = (string(&env, &code), string(&env, &language)) else {
        return ptr::null_mut();
    };
    respond(&env, || {
        Ok(flat::encode(&crate::highlight_code(code, language)))
    })
}

#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_mathLayout(
    env: JNIEnv,
    _class: JClass,
    latex: JByteArray,
    display: jboolean,
) -> jbyteArray {
    let Some(latex) = string(&env, &latex) else {
        return ptr::null_mut();
    };
    respond(&env, || {
        Ok(flat::encode(&crate::math_layout(
            latex,
            display == JNI_TRUE,
        )))
    })
}

/// The colors are `0xRRGGBBAA`.
#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_diagramLayout(
    env: JNIEnv,
    _class: JClass,
    source: JByteArray,
    text: jint,
    secondary_text: jint,
    background: jint,
    accent: jint,
    line: jint,
) -> jbyteArray {
    let Some(source) = string(&env, &source) else {
        return ptr::null_mut();
    };
    respond(&env, || {
        // The bits are the same as unsigned numbers.
        let palette = crate::DiagramPalette {
            text: text as u32,
            secondary_text: secondary_text as u32,
            background: background as u32,
            accent: accent as u32,
            line: line as u32,
        };
        Ok(flat::encode(&crate::diagram_layout(source, palette)))
    })
}

#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_highlightLanguages(
    env: JNIEnv,
    _class: JClass,
) -> jbyteArray {
    respond(&env, || Ok(flat::encode(&crate::highlight_languages())))
}

/// Creates a parser and returns its handle, or 0 if creating it panicked.
#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_parserNew(
    _env: JNIEnv,
    _class: JClass,
    flags: jint,
) -> jlong {
    catch_unwind(|| Box::into_raw(Box::new(StreamParser::new(options(flags)))) as jlong)
        .unwrap_or(0)
}

/// Frees a parser.
#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_parserFree(
    _env: JNIEnv,
    _class: JClass,
    handle: jlong,
) {
    if handle == 0 {
        return;
    }
    // SAFETY: `handle` comes from `parserNew`, and the Kotlin side frees it
    // once, after the last call on it has returned.
    let parser = unsafe { Box::from_raw(handle as *mut StreamParser) };
    // Dropping the parser frees memory only; a panic there is ignored.
    let _ = catch_unwind(AssertUnwindSafe(move || drop(parser)));
}

#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_parserPush(
    env: JNIEnv,
    _class: JClass,
    handle: jlong,
    chunk: JByteArray,
) -> jbyteArray {
    let Some(chunk) = string(&env, &chunk) else {
        return ptr::null_mut();
    };
    respond(&env, || {
        // SAFETY: see `parser`.
        let patch = unsafe { parser(handle) }.push_delta(chunk)?;
        Ok(flat::encode(&patch))
    })
}

#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_parserFinish(
    env: JNIEnv,
    _class: JClass,
    handle: jlong,
) -> jbyteArray {
    respond(&env, || {
        // SAFETY: see `parser`.
        let patch = unsafe { parser(handle) }.finish()?;
        Ok(flat::encode(&patch))
    })
}

#[no_mangle]
pub extern "system" fn Java_agency_kumi_sumi_ffi_SumiNative_parserDocument(
    env: JNIEnv,
    _class: JClass,
    handle: jlong,
) -> jbyteArray {
    respond(&env, || {
        // SAFETY: see `parser`.
        let document = unsafe { parser(handle) }.document();
        Ok(flat::encode(&document))
    })
}
