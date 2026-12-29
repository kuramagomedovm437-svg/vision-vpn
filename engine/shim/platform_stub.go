//go:build !android && !ios

package main

import (
	"github.com/sagernet/sing-box/adapter"
)

// The desktop engine runs as a separate process (cmd/vpnengine) and never
// loads this shim, so no platform integration is needed here.
func newPlatformInterface(fd int) adapter.PlatformInterface { return nil }
