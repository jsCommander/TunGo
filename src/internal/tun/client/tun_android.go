package client

import (
	"errors"
	"net/netip"
	config "tungo/internal/config/client"
	"tungo/internal/tun"
)

type TUN struct{}

func New(*config.Configuration) (*TUN, error) {
	return nil, errors.New("Android requires VpnService TUN factory")
}
func (*TUN) Open(netip.Addr) (tun.Device, error) {
	return nil, errors.New("Android requires VpnService TUN")
}
func (*TUN) Close() error { return nil }
