//go:build ios

package main

import (
	"context"
	"net/netip"
	"sync/atomic"

	"github.com/sagernet/sing-box/adapter"
	"github.com/sagernet/sing-box/option"
	"github.com/sagernet/sing-tun"
	"github.com/sagernet/sing/common/logger"
)

// iosPlatform hands the NEPacketTunnelProvider tun fd to sing-box.
type iosPlatform struct {
	fd                 int
	includeAllNetworks bool
}

func newPlatformInterface(fd int) adapter.PlatformInterface {
	return &iosPlatform{
		fd:                 fd,
		includeAllNetworks: atomic.LoadInt64(&platformIncludeAllNetworks) != 0,
	}
}

func (p *iosPlatform) Initialize(networkManager adapter.NetworkManager) error {
	return nil
}

// Sockets stay unbound: Android routes them through the system default
// network. The app's own sockets are excluded from the VPN in VlessVpnService
// (addDisallowedApplication), so they do not loop back into tun0.
func (p *iosPlatform) UsePlatformAutoDetectInterfaceControl() bool { return false }

func (p *iosPlatform) AutoDetectInterfaceControl(fd int) error { return nil }

func (p *iosPlatform) UsePlatformInterface() bool { return true }

func (p *iosPlatform) OpenInterface(options *tun.Options, platformOptions option.TunPlatformOptions) (tun.Tun, error) {
	options.FileDescriptor = p.fd
	return tun.New(*options)
}

func (p *iosPlatform) ProcessPlatformOptions(options option.TunPlatformOptions) error {
	return nil
}

func (p *iosPlatform) UsePlatformDefaultInterfaceMonitor() bool { return false }

func (p *iosPlatform) CreateDefaultInterfaceMonitor(logger logger.Logger) tun.DefaultInterfaceMonitor {
	return nil
}

func (p *iosPlatform) UsePlatformNetworkInterfaces() bool { return false }

func (p *iosPlatform) NetworkInterfaces() ([]adapter.NetworkInterface, error) {
	return nil, nil
}

func (p *iosPlatform) UnderNetworkExtension() bool { return true }

func (p *iosPlatform) UnderAppStore() bool { return false }

func (p *iosPlatform) NetworkExtensionIncludeAllNetworks() bool { return p.includeAllNetworks }

func (p *iosPlatform) ClearDNSCache() {}

func (p *iosPlatform) RequestPermissionForWIFIState() error { return nil }

func (p *iosPlatform) ReadWIFIState(ctx context.Context) adapter.WIFIState {
	return adapter.WIFIState{}
}

func (p *iosPlatform) UsePlatformConnectionOwnerFinder() bool { return false }

func (p *iosPlatform) FindConnectionOwner(request *adapter.FindConnectionOwnerRequest) (*adapter.ConnectionOwner, error) {
	return nil, nil
}

func (p *iosPlatform) UsePlatformWIFIMonitor() bool { return false }

func (p *iosPlatform) UsePlatformNotification() bool { return false }

func (p *iosPlatform) SendNotification(notification *adapter.Notification) error { return nil }

func (p *iosPlatform) CancelNotification(identifier string, typeID int32) error { return nil }

func (p *iosPlatform) MyInterfaceAddress() []netip.Addr { return nil }

func (p *iosPlatform) UsePlatformNeighborResolver() bool { return false }

func (p *iosPlatform) StartNeighborMonitor(listener adapter.NeighborUpdateListener) error {
	return nil
}

func (p *iosPlatform) CloseNeighborMonitor(listener adapter.NeighborUpdateListener) error {
	return nil
}

func (p *iosPlatform) UsePlatformShell() bool { return false }

func (p *iosPlatform) CheckPlatformShell() error { return nil }

func (p *iosPlatform) OpenShellSession(user *adapter.PlatformUser, command string, env []string, term string, rows int32, cols int32) (adapter.ShellSession, error) {
	return nil, nil
}

func (p *iosPlatform) LookupUser(username string) (*adapter.PlatformUser, error) {
	return nil, nil
}

func (p *iosPlatform) LookupSFTPServer() (string, error) { return "", nil }

func (p *iosPlatform) ReadSystemSSHHostKey() ([]byte, error) { return nil, nil }

func (p *iosPlatform) TailscaleHostname() string { return "" }

func (p *iosPlatform) UsePlatformBridge() bool { return false }

func (p *iosPlatform) CreateBridge(options adapter.BridgeOptions) (adapter.BridgeSession, error) {
	return nil, nil
}
