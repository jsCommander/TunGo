package client

import (
	"bytes"
	"crypto/x509"
	"encoding/pem"
	"errors"

	"tungo/internal/config/settings"
)

// WSSRootCAs returns nil for normal system trust, or a profile-local trust pool.
// Only public CA certificates are accepted; malformed or mixed bundles fail closed.
func (c Configuration) WSSRootCAs() (*x509.CertPool, error) {
	if c.WSSRootCA == "" {
		return nil, nil
	}
	if c.Protocol != settings.WSS {
		return nil, errors.New("WSSRootCA requires the WSS transport")
	}
	if len(c.WSSRootCA) > 64*1024 {
		return nil, errors.New("WSSRootCA exceeds 64 KiB")
	}
	pool := x509.NewCertPool()
	rest := bytes.TrimSpace([]byte(c.WSSRootCA))
	count := 0
	for len(rest) > 0 {
		if !bytes.HasPrefix(rest, []byte("-----BEGIN CERTIFICATE-----")) {
			return nil, errors.New("WSSRootCA must contain only PEM CA certificates")
		}
		block, remaining := pem.Decode(rest)
		if block == nil || block.Type != "CERTIFICATE" || len(block.Headers) != 0 {
			return nil, errors.New("invalid WSSRootCA PEM certificate")
		}
		cert, err := x509.ParseCertificate(block.Bytes)
		if err != nil || !cert.IsCA || !cert.BasicConstraintsValid || cert.KeyUsage&x509.KeyUsageCertSign == 0 {
			return nil, errors.New("WSSRootCA contains an invalid CA certificate")
		}
		pool.AddCert(cert)
		count++
		rest = bytes.TrimSpace(remaining)
	}
	if count == 0 {
		return nil, errors.New("WSSRootCA contains no CA certificates")
	}
	return pool, nil
}
