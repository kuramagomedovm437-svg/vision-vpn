//! JNI entry points used by `VlessVpnService.kt` on Android.
//! Symbol names must match the Kotlin class/package:
//! `dev.example.vpn.VlessVpnService` with `@JvmStatic external fun`.

use jni::objects::{JClass, JString};
use jni::sys::{jint, jstring};
use jni::JNIEnv;

fn to_string(env: &mut JNIEnv<'_>, s: JString<'_>) -> Option<String> {
    env.get_string(&s).ok().map(String::from)
}

#[no_mangle]
pub extern "system" fn Java_dev_example_vpn_VlessVpnService_nativeSetTunFd(
    _env: JNIEnv<'_>,
    _class: JClass<'_>,
    fd: jint,
) {
    crate::api::set_tun_fd(fd);
}

/// Returns null on success, otherwise the error message as a Java string.
#[no_mangle]
pub extern "system" fn Java_dev_example_vpn_VlessVpnService_nativeStart(
    mut env: JNIEnv<'_>,
    _class: JClass<'_>,
    config: JString<'_>,
) -> jstring {
    let Some(config) = to_string(&mut env, config) else {
        return std::ptr::null_mut();
    };
    match crate::api::start_vpn(config) {
        Ok(()) => std::ptr::null_mut(),
        Err(message) => env
            .new_string(message)
            .map(|s| s.into_raw())
            .unwrap_or(std::ptr::null_mut()),
    }
}

#[no_mangle]
pub extern "system" fn Java_dev_example_vpn_VlessVpnService_nativeStop(
    _env: JNIEnv<'_>,
    _class: JClass<'_>,
) {
    let _ = crate::api::stop_vpn();
}
