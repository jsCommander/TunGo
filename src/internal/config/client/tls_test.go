package client

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"encoding/json"
	"encoding/pem"
	"math/big"
	"strings"
	"testing"
	"time"

	"tungo/internal/config/settings"
)

func tlsTestCA(t *testing.T, isCA bool) string {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	cert := &x509.Certificate{
		SerialNumber: big.NewInt(1), NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(time.Hour),
		IsCA: isCA, BasicConstraintsValid: true, KeyUsage: x509.KeyUsageCertSign,
	}
	der, err := x509.CreateCertificate(rand.Reader, cert, cert, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	return string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}))
}

func TestDecodeWSSRootCA(t *testing.T) {
	ca := tlsTestCA(t, true)
	for _, tc := range []struct {
		name, bundle string
		protocol     settings.Protocol
		valid        bool
	}{
		{"system_trust", "", settings.WSS, true},
		{"private_ca", ca, settings.WSS, true},
		{"ca_rotation_bundle", ca + tlsTestCA(t, true), settings.WSS, true},
		{"whitespace", "  \n", settings.WSS, false},
		{"not_pem", "private-input-do-not-echo", settings.WSS, false},
		{"invalid_der", "-----BEGIN CERTIFICATE-----\nYmFk\n-----END CERTIFICATE-----", settings.WSS, false},
		{"leaf_is_not_ca", tlsTestCA(t, false), settings.WSS, false},
		{"trailing_garbage", ca + "private-input-do-not-echo", settings.WSS, false},
		{"leading_garbage", "private-input-do-not-echo\n" + ca, settings.WSS, false},
		{"private_key", ca + "-----BEGIN PRIVATE KEY-----\nprivate-input-do-not-echo", settings.WSS, false},
		{"too_large", strings.Repeat(ca, 200), settings.WSS, false},
		{"wrong_transport", ca, settings.WS, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			conf := validClientConfiguration(t)
			conf.WSSettings = conf.UDPSettings
			conf.Protocol = tc.protocol
			conf.WSSRootCA = tc.bundle
			raw, err := json.Marshal(conf)
			if err != nil {
				t.Fatal(err)
			}
			decoded, err := Decode(raw)
			if (err == nil) != tc.valid {
				t.Fatalf("valid = %v, error = %v", tc.valid, err)
			}
			if err != nil {
				if strings.Contains(err.Error(), "private-input-do-not-echo") {
					t.Fatal("validation error exposed input")
				}
				return
			}
			if decoded.WSSRootCA != tc.bundle {
				t.Fatal("decoding lost the profile trust anchor")
			}
			pool, err := decoded.WSSRootCAs()
			if err != nil || (pool == nil) != (tc.bundle == "") {
				t.Fatal("unexpected trust mode", err)
			}
		})
	}
}
