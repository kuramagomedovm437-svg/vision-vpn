package main

/*
#include <stdint.h>
*/
import "C"

import (
	"context"
	"encoding/json"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"strings"
	"sync"
	"sync/atomic"
	"time"
	"unsafe"

	singbox "github.com/sagernet/sing-box"
	"github.com/sagernet/sing-box/adapter"
	"github.com/sagernet/sing-box/include"
	"github.com/sagernet/sing-box/log"
	"github.com/sagernet/sing-box/option"
	singjson "github.com/sagernet/sing/common/json"
	"github.com/sagernet/sing/service"
)

const maxLogLines = 500

var (
	logMu    sync.Mutex
	logLines []string
	logSeq   int64
)

// platformLogWriter keeps the tail of the engine log for the in-app
// diagnostics sheet. With a PlatformInterface attached sing-box discards
// stderr logging, so without this the Android log is always empty.
type platformLogWriter struct{}

func (platformLogWriter) WriteMessage(level log.Level, message string) {
	line := fmt.Sprintf("%s %s", log.FormatLevel(level), message)
	logMu.Lock()
	logLines = append(logLines, line)
	if len(logLines) > maxLogLines {
		logLines = logLines[len(logLines)-maxLogLines:]
	}
	logSeq++
	logMu.Unlock()
}

func resetLogs() {
	logMu.Lock()
	logLines = nil
	logSeq = 0
	logMu.Unlock()
}

// androidCachePath finds a writable cache directory for sing-box's cache
// file. Passing PlatformLogWriter (or having a PlatformInterface) makes
// sing-box create the cache file, and its default relative path "cache.db"
// resolves to the read-only root directory on Android.
func androidCachePath() string {
	if runtime.GOOS == "ios" {
		// The Network Extension sandbox has a writable Caches directory in
		// its container; "/" and the process cwd are read-only.
		home := os.Getenv("HOME")
		if home != "" {
			dir := filepath.Join(home, "Library", "Caches", "sing-box")
			if err := os.MkdirAll(dir, 0o700); err == nil {
				return filepath.Join(dir, "cache.db")
			}
		}
		return filepath.Join(os.TempDir(), "sing-box-cache.db")
	}
	cmdline, err := os.ReadFile("/proc/self/cmdline")
	if err != nil || len(cmdline) == 0 {
		return ""
	}
	pkg := string(cmdline)
	if i := strings.IndexByte(pkg, 0); i >= 0 {
		pkg = pkg[:i]
	}
	if i := strings.IndexByte(pkg, ':'); i >= 0 {
		pkg = pkg[:i]
	}
	if pkg == "" {
		return ""
	}
	for _, base := range []string{"/data/user/0/", "/data/data/"} {
		dir := base + pkg + "/cache"
		if err := os.MkdirAll(dir, 0o700); err == nil {
			probe := dir + "/.write-test"
			if err := os.WriteFile(probe, []byte("ok"), 0o600); err == nil {
				_ = os.Remove(probe)
				return dir + "/sing-box-cache.db"
			}
		}
	}
	return ""
}

//export vpn_engine_logs
func vpn_engine_logs(out *C.char, size C.int) C.int {
	if out == nil || size <= 1 {
		return 0
	}
	logMu.Lock()
	text := strings.Join(logLines, "\n")
	logMu.Unlock()
	b := []byte(text)
	dst := unsafe.Slice((*byte)(unsafe.Pointer(out)), int(size))
	if len(b) > len(dst)-1 {
		b = b[len(b)-(len(dst)-1):]
	}
	n := copy(dst[:len(dst)-1], b)
	dst[n] = 0
	return C.int(n)
}

// vpn_engine_log_count returns the total number of log lines emitted since the
// last engine start, so incremental log pumps still see new lines after the
// 500-line ring buffer starts dropping old ones.
//
//export vpn_engine_log_count
func vpn_engine_log_count() C.longlong {
	logMu.Lock()
	n := logSeq
	logMu.Unlock()
	return C.longlong(n)
}

var (
	mu       sync.Mutex
	instance *singbox.Box
	// platformFD is the Android VpnService tun fd (detachFd), or 0.
	platformFD int64
	// Whether the extension's NEVPNProtocol has includeAllNetworks enabled.
	platformIncludeAllNetworks int64
)

//export vpn_engine_set_fd
func vpn_engine_set_fd(fd C.int) C.int {
	atomic.StoreInt64(&platformFD, int64(fd))
	return 0
}

//export vpn_engine_set_include_all_networks
func vpn_engine_set_include_all_networks(enabled C.int) C.int {
	if enabled != 0 {
		atomic.StoreInt64(&platformIncludeAllNetworks, 1)
	} else {
		atomic.StoreInt64(&platformIncludeAllNetworks, 0)
	}
	return 0
}

// prepareConfig resolves domain-based proxy servers through the Android
// system resolver. sing-box would resolve them through the configured DoH
// server, which on some mobile carriers is unreachable directly; the system
// resolver goes through netd and works. Once every proxy server is an IP
// literal, DNS queries can safely be sent through the tunnel as well.
func prepareConfig(raw string) string {
	var cfg map[string]any
	if err := json.Unmarshal([]byte(raw), &cfg); err != nil {
		return raw
	}
	outbounds, _ := cfg["outbounds"].([]any)
	changed := false
	for _, item := range outbounds {
		ob, ok := item.(map[string]any)
		if !ok {
			continue
		}
		typ, _ := ob["type"].(string)
		if typ == "" || typ == "direct" || typ == "block" {
			continue
		}
		server, _ := ob["server"].(string)
		if server == "" || net.ParseIP(server) != nil {
			continue
		}
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		ips, err := net.DefaultResolver.LookupIPAddr(ctx, server)
		cancel()
		if err != nil || len(ips) == 0 {
			platformLogWriter{}.WriteMessage(log.LevelWarn, fmt.Sprintf("resolve server %s failed: %v", server, err))
			continue
		}
		picked := ""
		for _, ip := range ips {
			if v4 := ip.IP.To4(); v4 != nil {
				picked = v4.String()
				break
			}
		}
		if picked == "" {
			picked = ips[0].IP.String()
		}
		ob["server"] = picked
		changed = true
		platformLogWriter{}.WriteMessage(log.LevelInfo, fmt.Sprintf("resolved server %s -> %s", server, picked))
	}
	// On iOS the engine lives inside a PacketTunnel extension. sing-tun's own
	// interface monitor/auto-detect uses routing sockets that are unavailable
	// to Network Extensions and can abort startup; the extension's outbound
	// sockets already bypass its tunnel, so system routing is enough.
	if runtime.GOOS == "ios" {
		if routeCfg, ok := cfg["route"].(map[string]any); ok {
			if auto, _ := routeCfg["auto_detect_interface"].(bool); auto {
				routeCfg["auto_detect_interface"] = false
				changed = true
				platformLogWriter{}.WriteMessage(log.LevelInfo, "ios: auto_detect_interface disabled for packet tunnel")
			}
		}
		// sing-tun rejects the "mixed"/"system" stack when includeAllNetworks
		// is enabled. Match the NEVPNProtocol flag and switch the TUN inbound
		// to gvisor so box.Start() does not abort with ErrIncludeAllNetworks.
		if atomic.LoadInt64(&platformIncludeAllNetworks) != 0 {
			if inbounds, ok := cfg["inbounds"].([]any); ok {
				for _, item := range inbounds {
					inbound, ok := item.(map[string]any)
					if !ok || inbound["type"] != "tun" {
						continue
					}
					stack, _ := inbound["stack"].(string)
					if stack != "gvisor" {
						inbound["stack"] = "gvisor"
						changed = true
						platformLogWriter{}.WriteMessage(log.LevelInfo, fmt.Sprintf("ios: includeAllNetworks enabled; tun stack %q -> gvisor", stack))
					}
				}
			}
		}
	}
	if !changed {
		return raw
	}
	if dnsCfg, ok := cfg["dns"].(map[string]any); ok {
		if servers, ok := dnsCfg["servers"].([]any); ok {
			for _, item := range servers {
				srv, ok := item.(map[string]any)
				if !ok {
					continue
				}
				typ, _ := srv["type"].(string)
				if typ == "" || typ == "fakeip" || typ == "local" || typ == "hosts" || typ == "dhcp" {
					continue
				}
				srv["detour"] = "proxy"
			}
		}
	}
	out, err := json.Marshal(cfg)
	if err != nil {
		return raw
	}
	return string(out)
}

//export vpn_engine_start
func vpn_engine_start(configJSON *C.char) C.int {
	mu.Lock()
	defer mu.Unlock()
	if instance != nil {
		return 1
	}

	ctx := service.ContextWithDefaultRegistry(context.Background())
	ctx = include.Context(ctx)

	resetLogs()
	platformLogWriter{}.WriteMessage(log.LevelInfo, fmt.Sprintf("engine starting, fd=%d", atomic.LoadInt64(&platformFD)))
	prepared := prepareConfig(C.GoString(configJSON))

	var opts option.Options
	if err := singjson.UnmarshalContext(ctx, []byte(prepared), &opts); err != nil {
		platformLogWriter{}.WriteMessage(log.LevelError, fmt.Sprintf("config parse err=%v", err))
		return -2
	}

	if fd := atomic.LoadInt64(&platformFD); fd > 0 {
		ctx = service.ContextWith[adapter.PlatformInterface](ctx, newPlatformInterface(int(fd)))
	}

	// The platform log writer forces sing-box's cache file to be enabled;
	// give it a writable path and persist fake-IP mappings across restarts.
	if opts.Experimental.CacheFile == nil {
		opts.Experimental.CacheFile = &option.CacheFileOptions{}
	}
	if opts.Experimental.CacheFile.Path == "" {
		opts.Experimental.CacheFile.Path = androidCachePath()
	}
	opts.Experimental.CacheFile.Enabled = true
	opts.Experimental.CacheFile.StoreFakeIP = true
	box, err := singbox.New(singbox.Options{
		Context:           ctx,
		Options:           opts,
		PlatformLogWriter: platformLogWriter{},
	})
	if err != nil {
		platformLogWriter{}.WriteMessage(log.LevelError, fmt.Sprintf("singbox.New err=%v", err))
		return -3
	}
	if err := box.Start(); err != nil {
		platformLogWriter{}.WriteMessage(log.LevelError, fmt.Sprintf("box.Start err=%v", err))
		_ = box.Close()
		return -4
	}
	platformLogWriter{}.WriteMessage(log.LevelInfo, "engine started")

	instance = box
	return 0
}

//export vpn_engine_stop
func vpn_engine_stop() C.int {
	mu.Lock()
	defer mu.Unlock()
	if instance == nil {
		return 0
	}
	_ = instance.Close()
	instance = nil
	return 0
}

//export vpn_engine_set_memory_limit
func vpn_engine_set_memory_limit(limit C.longlong) C.int {
	if limit > 0 {
		debug.SetMemoryLimit(int64(limit))
	}
	// Network extensions are killed by jetsam at ~50 MB. Collect sooner so the
	// Go heap stays inside that budget instead of growing to GOGC=100.
	debug.SetGCPercent(35)
	return 0
}

//export vpn_engine_free_memory
func vpn_engine_free_memory() C.int {
	runtime.GC()
	debug.FreeOSMemory()
	return 0
}

func main() {}
