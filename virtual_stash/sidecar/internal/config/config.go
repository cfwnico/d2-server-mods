package config

import (
	"errors"
	"fmt"
	"net"
	"os"
	"strconv"
	"strings"
)

const (
	DefaultListenAddr   = ":7420"
	DefaultHealthAddr   = ":7421"
	DefaultHistoryKeep  = 10
	MaxHistoryKeep      = 1000
	DefaultMaxPoolConns = 16
	MinPoolConns        = 1
	MaxPoolConns        = 256
)

const (
	EnvListenAddr   = "VS_LISTEN_ADDR"
	EnvHealthAddr   = "VS_HEALTH_ADDR"
	EnvAuthToken    = "VS_AUTH_TOKEN"
	EnvDatabaseURL  = "VS_DATABASE_URL"
	EnvHistoryKeep  = "VS_HISTORY_KEEP"
	EnvMaxPoolConns = "VS_MAX_POOL_CONNS"
)

// Config holds runtime settings loaded from environment variables.
type Config struct {
	ListenAddr   string
	HealthAddr   string
	AuthToken    string
	DatabaseURL  string
	HistoryKeep  int
	MaxPoolConns int32
}

// LoadFromEnv loads and validates sidecar configuration from process environment variables.
func LoadFromEnv() (Config, error) {
	cfg := Config{
		ListenAddr:   envOrDefault(EnvListenAddr, DefaultListenAddr),
		HealthAddr:   envOrDefault(EnvHealthAddr, DefaultHealthAddr),
		AuthToken:    os.Getenv(EnvAuthToken),
		DatabaseURL:  strings.TrimSpace(os.Getenv(EnvDatabaseURL)),
		HistoryKeep:  DefaultHistoryKeep,
		MaxPoolConns: DefaultMaxPoolConns,
	}

	if cfg.AuthToken == "" {
		return Config{}, errors.New(EnvAuthToken + " must be set and non-empty")
	}
	if cfg.DatabaseURL == "" {
		return Config{}, errors.New(EnvDatabaseURL + " must be set and non-empty")
	}

	historyKeep, err := parseEnvInt(EnvHistoryKeep, DefaultHistoryKeep, 0, MaxHistoryKeep)
	if err != nil {
		return Config{}, err
	}
	cfg.HistoryKeep = historyKeep

	maxPoolConns, err := parseEnvInt(EnvMaxPoolConns, DefaultMaxPoolConns, MinPoolConns, MaxPoolConns)
	if err != nil {
		return Config{}, err
	}
	cfg.MaxPoolConns = int32(maxPoolConns)

	return cfg, nil
}

// HealthCheckURL constructs the local HTTP health endpoint URL from VS_HEALTH_ADDR.
func HealthCheckURL(healthAddr string) string {
	addr := strings.TrimSpace(healthAddr)
	if addr == "" {
		addr = DefaultHealthAddr
	}
	host, port, err := net.SplitHostPort(addr)
	if err != nil {
		return "http://127.0.0.1:7421/healthz"
	}
	if host == "" || host == "0.0.0.0" || host == "::" {
		host = "127.0.0.1"
	}
	return fmt.Sprintf("http://%s/healthz", net.JoinHostPort(host, port))
}

func envOrDefault(key, fallback string) string {
	v := strings.TrimSpace(os.Getenv(key))
	if v == "" {
		return fallback
	}
	return v
}

func parseEnvInt(key string, fallback, minVal, maxVal int) (int, error) {
	raw := strings.TrimSpace(os.Getenv(key))
	if raw == "" {
		return fallback, nil
	}
	parsed, err := strconv.Atoi(raw)
	if err != nil {
		return 0, fmt.Errorf("%s must be a valid integer: %w", key, err)
	}
	if parsed < minVal || parsed > maxVal {
		return 0, fmt.Errorf("%s=%d out of allowed range [%d, %d]", key, parsed, minVal, maxVal)
	}
	return parsed, nil
}
