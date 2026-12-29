use thiserror::Error;

#[derive(Debug, Error)]
pub enum EngineError {
    #[error("engine library not found (build libvpnengine.so / vpnengine.exe and place it next to the binary)")]
    NotLinked,
    #[error("config contains a NUL byte")]
    Config,
    #[error("engine start failed, code {0}")]
    Start(i32),
    #[error("engine stop failed, code {0}")]
    Stop(i32),
    #[error("failed to spawn engine process: {0}")]
    Spawn(String),
    #[error("engine exited during startup: {0}")]
    Boot(String),
    #[error("engine process is not running")]
    NotRunning,
}

#[cfg(all(feature = "engine-ffi", not(target_os = "ios")))]
mod ffi {
    use std::ffi::CString;
    use std::os::raw::{c_char, c_int};
    use std::sync::OnceLock;

    use libloading::{Library, Symbol};

    use super::EngineError;

    type StartFn = unsafe extern "C" fn(*const c_char) -> c_int;
    type StopFn = unsafe extern "C" fn() -> c_int;
    type SetFdFn = unsafe extern "C" fn(c_int) -> c_int;
    type LogsFn = unsafe extern "C" fn(*mut c_char, c_int) -> c_int;

    static LIB: OnceLock<Option<Library>> = OnceLock::new();

    fn lib() -> Option<&'static Library> {
        LIB.get_or_init(|| unsafe { Library::new(libloading::library_filename("vpnengine")).ok() })
            .as_ref()
    }

    fn symbol<T>(lib: &'static Library, name: &[u8]) -> Result<Symbol<'static, T>, EngineError> {
        unsafe { lib.get(name) }.map_err(|_| EngineError::NotLinked)
    }

    pub fn set_fd(fd: i32) -> Result<(), EngineError> {
        let lib = lib().ok_or(EngineError::NotLinked)?;
        let set_fd: Symbol<'_, SetFdFn> = symbol(lib, b"vpn_engine_set_fd\0")?;
        match unsafe { set_fd(fd) } {
            0 => Ok(()),
            code => Err(EngineError::Start(code)),
        }
    }

    pub fn start(config_json: &str) -> Result<(), EngineError> {
        let lib = lib().ok_or(EngineError::NotLinked)?;
        let cfg = CString::new(config_json).map_err(|_| EngineError::Config)?;
        let start: Symbol<'_, StartFn> = symbol(lib, b"vpn_engine_start\0")?;
        match unsafe { start(cfg.as_ptr()) } {
            0 => Ok(()),
            code => Err(EngineError::Start(code)),
        }
    }

    pub fn stop() -> Result<(), EngineError> {
        let lib = lib().ok_or(EngineError::NotLinked)?;
        let stop: Symbol<'_, StopFn> = symbol(lib, b"vpn_engine_stop\0")?;
        match unsafe { stop() } {
            0 => Ok(()),
            code => Err(EngineError::Stop(code)),
        }
    }

    pub fn logs() -> String {
        let Some(lib) = lib() else {
            return String::new();
        };
        let Ok(get_logs) = (unsafe { lib.get::<LogsFn>(b"vpn_engine_logs\0") }) else {
            return String::new();
        };
        let mut buf = vec![0u8; 64 * 1024];
        let n = unsafe { get_logs(buf.as_mut_ptr().cast::<c_char>(), buf.len() as c_int) };
        if n <= 0 {
            return String::new();
        }
        buf.truncate(n as usize);
        String::from_utf8_lossy(&buf).into_owned()
    }
}

// iOS links the Go c-archive (libvpnengine.a) into the app binary instead of
// dlopen'ing a separate library, so the engine entry points are resolved by
// the static linker. The Network Extension process calls the same C symbols
// directly from Swift.
#[cfg(all(feature = "engine-ffi", target_os = "ios"))]
mod ffi {
    use std::ffi::CString;
    use std::os::raw::{c_char, c_int};

    use super::EngineError;

    extern "C" {
        fn vpn_engine_set_fd(fd: c_int) -> c_int;
        fn vpn_engine_start(config: *const c_char) -> c_int;
        fn vpn_engine_stop() -> c_int;
        fn vpn_engine_logs(out: *mut c_char, size: c_int) -> c_int;
    }

    pub fn set_fd(fd: i32) -> Result<(), EngineError> {
        match unsafe { vpn_engine_set_fd(fd) } {
            0 => Ok(()),
            code => Err(EngineError::Start(code)),
        }
    }

    pub fn start(config_json: &str) -> Result<(), EngineError> {
        let cfg = CString::new(config_json).map_err(|_| EngineError::Config)?;
        match unsafe { vpn_engine_start(cfg.as_ptr()) } {
            0 => Ok(()),
            code => Err(EngineError::Start(code)),
        }
    }

    pub fn stop() -> Result<(), EngineError> {
        match unsafe { vpn_engine_stop() } {
            0 => Ok(()),
            code => Err(EngineError::Stop(code)),
        }
    }

    pub fn logs() -> String {
        let mut buf = vec![0u8; 64 * 1024];
        let n = unsafe { vpn_engine_logs(buf.as_mut_ptr().cast::<c_char>(), buf.len() as c_int) };
        if n <= 0 {
            return String::new();
        }
        buf.truncate(n as usize);
        String::from_utf8_lossy(&buf).into_owned()
    }
}

#[cfg(feature = "engine-process")]
mod process {
    use std::fs;
    use std::path::PathBuf;
    use std::process::{Child, Command, Stdio};
    use std::sync::Mutex;
    use std::time::{Duration, Instant};

    use super::EngineError;

    static CHILD: Mutex<Option<Child>> = Mutex::new(None);
    static CONFIG: Mutex<Option<PathBuf>> = Mutex::new(None);

    fn binary_path() -> PathBuf {
        if let Ok(custom) = std::env::var("VPN_ENGINE_BIN") {
            return PathBuf::from(custom);
        }
        let name = if cfg!(windows) {
            "vpnengine.exe"
        } else {
            "vpnengine"
        };
        match std::env::current_exe() {
            Ok(exe) => exe.with_file_name(name),
            Err(_) => PathBuf::from(name),
        }
    }

    fn config_path() -> PathBuf {
        std::env::temp_dir().join(format!("vpnengine-{}.json", std::process::id()))
    }

    /// Engine stderr goes here; the UI can read it for diagnostics.
    pub fn log_path() -> PathBuf {
        std::env::temp_dir().join("vpnengine.log")
    }

    fn tail(path: &PathBuf, lines: usize) -> String {
        let text = fs::read_to_string(path).unwrap_or_default();
        let all: Vec<&str> = text.lines().filter(|l| !l.trim().is_empty()).collect();
        all[all.len().saturating_sub(lines)..].join("\n")
    }

    pub fn start(config_json: &str) -> Result<(), EngineError> {
        stop().ok();

        let path = config_path();
        fs::write(&path, config_json)
            .map_err(|e| EngineError::Spawn(format!("write config: {e}")))?;

        let log = log_path();
        let stderr = fs::File::create(&log)
            .map_err(|e| EngineError::Spawn(format!("create log: {e}")))?;

        let mut cmd = Command::new(binary_path());
        cmd.arg("run")
            .arg("-c")
            .arg(&path)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::from(stderr));
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            const CREATE_NO_WINDOW: u32 = 0x0800_0000;
            cmd.creation_flags(CREATE_NO_WINDOW);
        }

        let mut child = cmd
            .spawn()
            .map_err(|e| EngineError::Spawn(format!("{}: {e}", binary_path().display())))?;

        // A sing-box binary that rejects the config exits within a few hundred
        // milliseconds. Catch it here instead of reporting a healthy tunnel.
        let deadline = Instant::now() + Duration::from_millis(1200);
        while Instant::now() < deadline {
            match child.try_wait() {
                Ok(Some(status)) => {
                    let detail = tail(&log, 6);
                    return Err(EngineError::Boot(format!(
                        "exit status {status}; {}",
                        if detail.is_empty() {
                            "no log output".to_string()
                        } else {
                            detail
                        }
                    )));
                }
                Ok(None) => std::thread::sleep(Duration::from_millis(100)),
                Err(e) => {
                    return Err(EngineError::Spawn(format!("wait engine: {e}")));
                }
            }
        }

        *CHILD.lock().unwrap() = Some(child);
        *CONFIG.lock().unwrap() = Some(path);
        Ok(())
    }

    pub fn stop() -> Result<(), EngineError> {
        let child = CHILD.lock().unwrap().take();
        if let Some(mut child) = child {
            let _ = child.kill();
            let _ = child.wait();
        }
        if let Some(path) = CONFIG.lock().unwrap().take() {
            let _ = fs::remove_file(path);
        }
        Ok(())
    }

    pub fn alive() -> bool {
        let mut guard = CHILD.lock().unwrap();
        match guard.as_mut() {
            Some(child) => matches!(child.try_wait(), Ok(None)),
            None => false,
        }
    }
}

pub fn start(config_json: &str) -> Result<(), EngineError> {
    #[cfg(feature = "engine-ffi")]
    {
        return match ffi::start(config_json) {
            Err(EngineError::NotLinked) => start_process(config_json),
            other => other,
        };
    }
    #[cfg(not(feature = "engine-ffi"))]
    {
        start_process(config_json)
    }
}

pub fn stop() -> Result<(), EngineError> {
    #[cfg(feature = "engine-ffi")]
    {
        return match ffi::stop() {
            Err(EngineError::NotLinked) => stop_process(),
            other => other,
        };
    }
    #[cfg(not(feature = "engine-ffi"))]
    {
        stop_process()
    }
}

/// Android: hand the VpnService tun fd to the Go engine before `start`.
pub fn set_fd(fd: i32) -> Result<(), EngineError> {
    #[cfg(feature = "engine-ffi")]
    {
        return match ffi::set_fd(fd) {
            Err(EngineError::NotLinked) => Ok(()),
            other => other,
        };
    }
    #[cfg(not(feature = "engine-ffi"))]
    {
        let _ = fd;
        Ok(())
    }
}

/// Desktop and Android diagnostics: tail of the engine log.
pub fn log_tail(lines: usize) -> String {
    #[cfg(feature = "engine-ffi")]
    {
        let text = ffi::logs();
        if !text.trim().is_empty() {
            let all: Vec<&str> = text.lines().filter(|l| !l.trim().is_empty()).collect();
            return all[all.len().saturating_sub(lines)..].join("\n");
        }
    }
    #[cfg(feature = "engine-process")]
    {
        let path = process::log_path();
        let text = std::fs::read_to_string(path).unwrap_or_default();
        let all: Vec<&str> = text.lines().filter(|l| !l.trim().is_empty()).collect();
        return all[all.len().saturating_sub(lines)..].join("\n");
    }
    #[cfg(not(any(feature = "engine-ffi", feature = "engine-process")))]
    {
        let _ = lines;
        String::new()
    }
}

#[cfg(feature = "engine-process")]
fn start_process(config_json: &str) -> Result<(), EngineError> {
    process::start(config_json)
}

#[cfg(all(not(feature = "engine-process"), not(feature = "engine-ffi")))]
fn start_process(_config_json: &str) -> Result<(), EngineError> {
    Err(EngineError::NotLinked)
}

#[cfg(feature = "engine-process")]
fn stop_process() -> Result<(), EngineError> {
    process::stop()
}

#[cfg(all(not(feature = "engine-process"), not(feature = "engine-ffi")))]
fn stop_process() -> Result<(), EngineError> {
    Err(EngineError::NotLinked)
}
