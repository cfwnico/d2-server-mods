package config

import "testing"

func TestLoadFromEnv(t *testing.T) {
	t.Run("missing required auth token", func(t *testing.T) {
		t.Setenv(EnvAuthToken, "")
		t.Setenv(EnvDatabaseURL, "postgres://u:p@localhost:5432/db")
		if _, err := LoadFromEnv(); err == nil {
			t.Fatalf("expected error when %s missing", EnvAuthToken)
		}
	})

	t.Run("missing required database url", func(t *testing.T) {
		t.Setenv(EnvAuthToken, "tok")
		t.Setenv(EnvDatabaseURL, "")
		if _, err := LoadFromEnv(); err == nil {
			t.Fatalf("expected error when %s missing", EnvDatabaseURL)
		}
	})

	t.Run("defaults applied", func(t *testing.T) {
		t.Setenv(EnvListenAddr, "")
		t.Setenv(EnvHealthAddr, "")
		t.Setenv(EnvAuthToken, "tok")
		t.Setenv(EnvDatabaseURL, "postgres://u:p@localhost:5432/db")
		t.Setenv(EnvHistoryKeep, "")
		t.Setenv(EnvMaxPoolConns, "")

		cfg, err := LoadFromEnv()
		if err != nil {
			t.Fatalf("LoadFromEnv: %v", err)
		}
		if cfg.ListenAddr != DefaultListenAddr ||
			cfg.HealthAddr != DefaultHealthAddr ||
			cfg.HistoryKeep != DefaultHistoryKeep ||
			cfg.MaxPoolConns != DefaultMaxPoolConns {
			t.Fatalf("unexpected defaults: %+v", cfg)
		}
	})

	t.Run("out of range rejected", func(t *testing.T) {
		t.Setenv(EnvAuthToken, "tok")
		t.Setenv(EnvDatabaseURL, "postgres://u:p@localhost:5432/db")
		t.Setenv(EnvHistoryKeep, "-1")
		if _, err := LoadFromEnv(); err == nil {
			t.Fatalf("expected error for negative history keep")
		}

		t.Setenv(EnvHistoryKeep, "10")
		t.Setenv(EnvMaxPoolConns, "0")
		if _, err := LoadFromEnv(); err == nil {
			t.Fatalf("expected error for zero max pool conns")
		}
	})
}

func TestHealthCheckURL(t *testing.T) {
	cases := map[string]string{
		"":               "http://127.0.0.1:7421/healthz",
		":7421":          "http://127.0.0.1:7421/healthz",
		"0.0.0.0:8080":   "http://127.0.0.1:8080/healthz",
		"127.0.0.1:9001": "http://127.0.0.1:9001/healthz",
	}
	for in, want := range cases {
		if got := HealthCheckURL(in); got != want {
			t.Fatalf("HealthCheckURL(%q) = %q, want %q", in, got, want)
		}
	}
}
