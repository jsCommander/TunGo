package client

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"encoding/pem"
	"errors"
	"io"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"sync/atomic"
	"testing"
	"time"

	clientconfig "tungo/internal/config/client"
	"tungo/internal/config/settings"
)

func privateCATestCertificate(t *testing.T, ip string, expired bool) (tls.Certificate, string) {
	t.Helper()
	caKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	ca := &x509.Certificate{
		SerialNumber: big.NewInt(1), IsCA: true, BasicConstraintsValid: true,
		KeyUsage: x509.KeyUsageCertSign, NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(time.Hour),
	}
	caDER, err := x509.CreateCertificate(rand.Reader, ca, ca, &caKey.PublicKey, caKey)
	if err != nil {
		t.Fatal(err)
	}
	ca, err = x509.ParseCertificate(caDER)
	if err != nil {
		t.Fatal(err)
	}
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	leaf := &x509.Certificate{
		SerialNumber: big.NewInt(2), IPAddresses: []net.IP{net.ParseIP(ip)},
		KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(time.Hour),
	}
	if expired {
		leaf.NotAfter = time.Now().Add(-time.Minute)
	}
	der, err := x509.CreateCertificate(rand.Reader, leaf, ca, &key.PublicKey, caKey)
	if err != nil {
		t.Fatal(err)
	}
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}, string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: caDER}))
}

func TestConnectWSSPrivateCA(t *testing.T) {
	for _, name := range []string{"trusted_ip", "missing_ca", "wrong_ca", "wrong_ip", "expired"} {
		t.Run(name, func(t *testing.T) {
			ctx, cancel := context.WithTimeout(t.Context(), 3*time.Second)
			defer cancel()
			ip := "127.0.0.1"
			if name == "wrong_ip" {
				ip = "127.0.0.2"
			}
			certificate, ca := privateCATestCertificate(t, ip, name == "expired")
			origin := httptest.NewUnstartedServer(nil)
			port := origin.Listener.Addr().(*net.TCPAddr).Port
			conf, handshake := connectionTestHandshake(t, connectionTestSettings("127.0.0.1", port, settings.WSS))
			conf.WSSettings.DialTimeout = settings.HumanReadableDuration(2 * time.Second)
			conf.WSSRootCA = ca
			if name == "missing_ca" {
				conf.WSSRootCA = ""
			} else if name == "wrong_ca" {
				_, conf.WSSRootCA = privateCATestCertificate(t, ip, false)
			}
			hellos := make(chan string, 1)
			origin.TLS = &tls.Config{
				Certificates: []tls.Certificate{certificate},
				GetConfigForClient: func(hello *tls.ClientHelloInfo) (*tls.Config, error) {
					hellos <- hello.ServerName
					return nil, nil
				},
			}
			origin.Config.Handler = connectionTestWSHandler(t, ctx, func(conn net.Conn) { connectionTestEcho(t, handshake, conn) })
			origin.StartTLS()
			t.Cleanup(origin.Close)
			proxyTestTransport(t, nil, nil)
			client := connectionTestClient(t, conf) // Exercises profile decode and persistence as well.
			conn, _, _, err := client.connect(ctx)
			if sni := <-hellos; sni != "" {
				t.Fatalf("IP connection sent SNI %q", sni)
			}
			if name != "trusted_ip" {
				if conn != nil {
					_ = conn.Close()
					t.Fatal("accepted an untrusted, mismatched or expired certificate")
				}
				var stage *ConnectionError
				if !errors.As(err, &stage) || stage.Stage != StageTLS {
					t.Fatalf("error = %v, want TLS rejection", err)
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			defer conn.Close()
			payload := []byte("IP-only WSS with authenticated VPN handshake")
			if _, err := conn.Write(payload); err != nil {
				t.Fatal(err)
			}
			got := make([]byte, len(payload))
			if _, err := io.ReadFull(conn, got); err != nil || !bytes.Equal(got, payload) {
				t.Fatal("VPN transport echo failed", err)
			}
		})
	}
}

func TestWSSPrivateCARejectsRedirect(t *testing.T) {
	ctx, cancel := context.WithTimeout(t.Context(), 3*time.Second)
	defer cancel()
	var redirected atomic.Bool
	target := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { redirected.Store(true) }))
	defer target.Close()
	cert, ca := privateCATestCertificate(t, "127.0.0.1", false)
	origin := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, target.URL+"/ws", http.StatusFound)
	}))
	origin.TLS = &tls.Config{Certificates: []tls.Certificate{cert}}
	origin.StartTLS()
	defer origin.Close()
	roots, err := (clientconfig.Configuration{Protocol: settings.WSS, WSSRootCA: ca}).WSSRootCAs()
	if err != nil {
		t.Fatal(err)
	}
	proxyTestTransport(t, nil, nil)
	conn, err := dialWS(ctx, ctx, "wss", origin.Listener.Addr().String(), "", roots)
	if conn != nil {
		_ = conn.Close()
		t.Fatal("private-CA connection followed a redirect")
	}
	if err == nil || redirected.Load() {
		t.Fatal("redirect escaped the authenticated endpoint", err)
	}
}

func TestWSSPrivateCAKeepsHTTPSProxyTrustSeparate(t *testing.T) {
	for _, trusted := range []bool{true, false} {
		t.Run(strconv.FormatBool(trusted), func(t *testing.T) {
			testWSSPrivateCAProxyTrust(t, trusted)
		})
	}
}

func testWSSPrivateCAProxyTrust(t *testing.T, trusted bool) {
	ctx, cancel := context.WithTimeout(t.Context(), 3*time.Second)
	defer cancel()
	originCert, ca := privateCATestCertificate(t, "127.0.0.1", false)
	origin := httptest.NewUnstartedServer(connectionTestWSHandler(t, ctx, func(conn net.Conn) {}))
	origin.TLS = &tls.Config{Certificates: []tls.Certificate{originCert}}
	origin.StartTLS()
	defer origin.Close()
	roots, err := (clientconfig.Configuration{Protocol: settings.WSS, WSSRootCA: ca}).WSSRootCAs()
	if err != nil {
		t.Fatal(err)
	}
	proxyCert, proxyRoot := proxyTestCertificate(t, "localhost")
	proxyHost := "localhost"
	if !trusted {
		// Even a proxy signed by this profile's CA must not gain system trust.
		proxyCert = originCert
		proxyHost = "127.0.0.1"
	}
	proxy := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		proxyTestRelay(t, ctx, w, origin.Listener.Addr().String())
	}))
	proxy.TLS = &tls.Config{Certificates: []tls.Certificate{proxyCert}}
	proxy.StartTLS()
	defer proxy.Close()
	proxyURL := &url.URL{Scheme: "https", Host: net.JoinHostPort(proxyHost, strconv.Itoa(proxy.Listener.Addr().(*net.TCPAddr).Port))}
	proxyRoots := x509.NewCertPool()
	proxyRoots.AddCert(proxyRoot)
	proxyTestTransport(t, proxyURL, proxyRoots)
	conn, err := dialWS(ctx, ctx, "wss", origin.Listener.Addr().String(), "", roots)
	if !trusted {
		if conn != nil {
			_ = conn.Close()
			t.Fatal("profile CA was used to authenticate an HTTPS proxy")
		}
		var authorityError x509.UnknownAuthorityError
		if !errors.As(err, &authorityError) {
			t.Fatalf("error = %v, want unknown proxy authority", err)
		}
		return
	}
	if err != nil {
		t.Fatal("profile CA replaced HTTPS proxy trust", err)
	}
	_ = conn.Close()
}
