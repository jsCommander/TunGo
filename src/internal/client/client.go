package client

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/netip"
	"sync/atomic"
	"time"

	"tungo/internal/client/resume"
	"tungo/internal/client/tcp"
	"tungo/internal/client/udp"
	clientconfig "tungo/internal/config/client"
	"tungo/internal/config/settings"
	"tungo/internal/trafficstats"
	"tungo/internal/tun"
	clienttun "tungo/internal/tun/client"
)

var (
	ErrInvalidConfiguration = errors.New("invalid configuration")
	ErrCleanupFailed        = errors.New("tunnel cleanup failed")
	// ErrTunSetupFailed marks a platform failure that requires user intervention.
	ErrTunSetupFailed = errors.New("tunnel setup failed")
)

type tunManager interface {
	Open(serverAddr netip.Addr) (tun.Device, error)
	Close() error
}

type TunManager = tunManager
type TunFactory func(*clientconfig.Configuration) (TunManager, error)

type clientRekey interface {
	MaybeBuildRekeyInit(time.Time, []byte) ([]byte, bool, error)
	HandleRekeyAck(uint16, []byte) (bool, error)
	ObservePeerEpoch(uint16)
	ActivateSendEpoch(uint16)
}

// Client establishes a tunnel, forwards packets and cleans up before returning.
type Client struct {
	configurations *clientconfig.Configurations
	tunManager     tunManager
	tunFactory     TunFactory
	resumeProbes   bool
	ready          atomic.Bool
}

// New creates a client using the system configuration files.
// Each session loads the active configuration and initializes its own TUN.
func New(configurations *clientconfig.Configurations) (*Client, error) {
	slog.Info("starting client")
	return &Client{
		configurations: configurations,
	}, nil
}

func (c *Client) Ready() bool {
	return c.ready.Load()
}

func (c *Client) SetTunFactory(factory TunFactory) { c.tunFactory = factory }

func (c *Client) SetResumeProbes(enabled bool) { c.resumeProbes = enabled }

// Run returns the first failure. Explicit cancellation is a clean stop.
func (c *Client) Run(parent context.Context) error {
	if parent.Err() != nil {
		return nil
	}
	ctx, cancel := context.WithCancel(parent)
	defer cancel()
	err := c.runTunnel(ctx)
	if errors.Is(err, ErrCleanupFailed) {
		return err
	}
	if parent.Err() != nil {
		return nil
	}
	if err != nil {
		slog.Warn("VPN session failed", "err", err)
	}
	return err
}

func (c *Client) runTunnel(
	ctx context.Context,
) (runErr error) {
	configuration, err := c.configurations.Active()
	if err != nil {
		return fmt.Errorf("%w: %w", ErrInvalidConfiguration, err)
	}
	activeSettings, err := configuration.ActiveSettings()
	if err != nil {
		return fmt.Errorf("%w: %w", ErrInvalidConfiguration, err)
	}
	if c.tunManager != nil {
		if err := c.tunManager.Close(); err != nil {
			slog.Warn("failed to clean stale tunnel state", "err", err)
		}
	}
	// clienttun.New reverts stale dns settings which can prevent client from connecting
	if c.tunFactory != nil {
		c.tunManager, err = c.tunFactory(configuration)
	} else {
		c.tunManager, err = clienttun.New(configuration)
	}
	if err != nil {
		return err
	}
	defer func() {
		if err := c.tunManager.Close(); err != nil {
			slog.Warn("failed to clean stale tunnel state", "err", err)
			runErr = errors.Join(runErr, ErrCleanupFailed, err)
		} else {
			c.tunManager = nil
		}
	}()
	connection, err := c.connect(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = connection.Close() }()
	serverAddr, err := connection.RemoteAddr()
	if err != nil {
		return err
	}
	tun, err := c.tunManager.Open(serverAddr)
	if err != nil {
		return errors.Join(ErrTunSetupFailed, err)
	}
	tun = trafficstats.NewMeteredTUN(tun)
	allowed := allowedSources(activeSettings)
	defer c.ready.Store(false)
	var probes <-chan struct{}
	if c.resumeProbes {
		probes = resume.Watch(ctx)
	}
	switch {
	case connection.udpConn != nil:
		tunnel := udp.New(
			ctx,
			connection.udpConn,
			tun,
			connection.crypto,
			connection.rekey,
			allowed,
			activeSettings.MTU,
			probes,
		)
		c.ready.Store(true)
		slog.Info("tunneling traffic via TUN device")
		return tunnel.Run()
	case connection.tcpConn != nil:
		tunnel := tcp.New(
			ctx,
			connection.tcpConn,
			tun,
			connection.crypto,
			connection.rekey,
			allowed,
			activeSettings.MTU,
			probes,
		)
		c.ready.Store(true)
		slog.Info("tunneling traffic via TUN device")
		return tunnel.Run()
	default:
		return fmt.Errorf("connect returned invalid transport")
	}
}

func allowedSources(s settings.Settings) map[netip.Addr]struct{} {
	allowed := make(map[netip.Addr]struct{}, 2)
	if s.IPv4.IsValid() {
		allowed[s.IPv4.Unmap()] = struct{}{}
	}
	if s.IPv6.IsValid() {
		allowed[s.IPv6.Unmap()] = struct{}{}
	}
	return allowed
}
