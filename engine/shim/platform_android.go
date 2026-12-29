//go:build android

package main

import (
	"context"
	"net/netip"

	"github.com/sagernet/sing-box/adapter"
	"github.com/sagernet/sing-box/option"
	"github.com/sagernet/sing-tun"
	"github.com/sagernet/sing/common/logger"
)

// androidPlatform hands the VpnService-owned tun fd to sing-box. sing-box 1.14
// no longer ships the libbox platform package: the fd travels through the
// regular adapter.PlatformInterface hook instead.
type androidPlatform struct {
	fd int
}

func newPlatformInterface(fd int) adapter.PlatformInterface {
	return &androidPlatform{fd: fd}
}

func (p *androidPlatform) Initialize(networkManager adapter.NetworkManager) error {
	return nil
}

// Sockets stay unbound: Android routes them through the system default
// network. The app's own sockets are excluded from the VPN in VlessVpnService
// (addDisallowedApplication), so they do not loop back into tun0.
func (p *androidPlatform) UsePlatformAutoDetectInterfaceControl() bool { return false }

func (p *androidPlatform) AutoDetectInterfaceControl(fd int) error { return nil }

func (p *androidPlatform) UsePlatformInterface() bool { return true }

func (p *androidPlatform) OpenInterface(options *tun.Options, platformOptions option.TunPlatformOptions) (tun.Tun, error) {
	options.FileDescriptor = p.fd
	return tun.New(*options)
}

func (p *androidPlatform) ProcessPlatformOptions(options option.TunPlatformOptions) error {
	return nil
}

func (p *androidPlatform) UsePlatformDefaultInterfaceMonitor() bool { return false }

func (p *androidPlatform) CreateDefaultInterfaceMonitor(logger logger.Logger) tun.DefaultInterfaceMonitor {
	return nil
}

func (p *androidPlatform) UsePlatformNetworkInterfaces() bool { return false }

func (p *androidPlatform) NetworkInterfaces() ([]adapter.NetworkInterface, error) {
	return nil, nil
}

func (p *androidPlatform) UnderNetworkExtension() bool { return false }

func (p *androidPlatform) UnderAppStore() bool { return false }

func (p *androidPlatform) NetworkExtensionIncludeAllNetworks() bool { return false }

func (p *androidPlatform) ClearDNSCache() {}

func (p *androidPlatform) RequestPermissionForWIFIState() error { return nil }

func (p *androidPlatform) ReadWIFIState(ctx context.Context) adapter.WIFIState {
	return adapter.WIFIState{}
}

func (p *androidPlatform) UsePlatformConnectionOwnerFinder() bool { return false }

func (p *androidPlatform) FindConnectionOwner(request *adapter.FindConnectionOwnerRequest) (*adapter.ConnectionOwner, error) {
	return nil, nil
}

func (p *androidPlatform) UsePlatformWIFIMonitor() bool { return false }

func (p *androidPlatform) UsePlatformNotification() bool { return false }

func (p *androidPlatform) SendNotification(notification *adapter.Notification) error { return nil }

func (p *androidPlatform) CancelNotification(identifier string, typeID int32) error { return nil }

func (p *androidPlatform) MyInterfaceAddress() []netip.Addr { return nil }

func (p *androidPlatform) UsePlatformNeighborResolver() bool { return false }

func (p *androidPlatform) StartNeighborMonitor(listener adapter.NeighborUpdateListener) error {
	return nil
}

func (p *androidPlatform) CloseNeighborMonitor(listener adapter.NeighborUpdateListener) error {
	return nil
}

func (p *androidPlatform) UsePlatformShell() bool { return false }

func (p *androidPlatform) CheckPlatformShell() error { return nil }

func (p *androidPlatform) OpenShellSession(user *adapter.PlatformUser, command string, env []string, term string, rows int32, cols int32) (adapter.ShellSession, error) {
	return nil, nil
}

func (p *androidPlatform) LookupUser(username string) (*adapter.PlatformUser, error) {
	return nil, nil
}

func (p *androidPlatform) LookupSFTPServer() (string, error) { return "", nil }

func (p *androidPlatform) ReadSystemSSHHostKey() ([]byte, error) { return nil, nil }

func (p *androidPlatform) TailscaleHostname() string { return "" }

func (p *androidPlatform) UsePlatformBridge() bool { return false }

func (p *androidPlatform) CreateBridge(options adapter.BridgeOptions) (adapter.BridgeSession, error) {
	return nil, nil
}
