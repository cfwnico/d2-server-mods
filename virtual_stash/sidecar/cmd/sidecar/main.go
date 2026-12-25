package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/config"
	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/server"
	"github.com/cfwnico/d2-server-mods/virtual_stash/sidecar/internal/store"
)

const (
	startupDBTimeout      = 15 * time.Second
	shutdownTimeout       = 10 * time.Second
	httpReadHeaderTimeout = 3 * time.Second
	healthCheckTimeout    = 2 * time.Second
)

func main() {
	healthcheck := flag.Bool("healthcheck", false, "probe local /healthz endpoint and exit")
	flag.Parse()

	if *healthcheck {
		if err := runHealthcheck(); err != nil {
			fmt.Fprintf(os.Stderr, "healthcheck failed: %v\n", err)
			os.Exit(1)
		}
		os.Exit(0)
	}

	logger := slog.New(slog.NewTextHandler(os.Stdout, &slog.HandlerOptions{Level: slog.LevelInfo}))
	if err := run(logger); err != nil {
		logger.Error("sidecar exited with error", "err", err)
		os.Exit(1)
	}
}

func runHealthcheck() error {
	url := config.HealthCheckURL(os.Getenv(config.EnvHealthAddr))
	client := &http.Client{Timeout: healthCheckTimeout}
	resp, err := client.Get(url)
	if err != nil {
		return err
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("unexpected status %d from %s", resp.StatusCode, url)
	}
	return nil
}

func run(logger *slog.Logger) error {
	cfg, err := config.LoadFromEnv()
	if err != nil {
		return fmt.Errorf("load config: %w", err)
	}

	initCtx, initCancel := context.WithTimeout(context.Background(), startupDBTimeout)
	defer initCancel()

	st, err := store.New(initCtx, cfg.DatabaseURL, cfg.MaxPoolConns, cfg.HistoryKeep)
	if err != nil {
		return fmt.Errorf("init store: %w", err)
	}
	defer st.Close()

	if err := st.Migrate(initCtx); err != nil {
		return fmt.Errorf("migrate schema: %w", err)
	}

	tcpLn, err := net.Listen("tcp", cfg.ListenAddr)
	if err != nil {
		return fmt.Errorf("listen tcp %s: %w", cfg.ListenAddr, err)
	}

	tcpSrv := server.NewTCPServer(st, cfg.AuthToken, logger)
	httpSrv := &http.Server{
		Addr:              cfg.HealthAddr,
		Handler:           server.NewHealthHandler(st, logger),
		ReadHeaderTimeout: httpReadHeaderTimeout,
	}

	errCh := make(chan error, 2)
	go func() {
		logger.Info("TCP binary sidecar listening", "addr", tcpLn.Addr().String(), "history_keep", cfg.HistoryKeep, "max_pool_conns", cfg.MaxPoolConns)
		if err := tcpSrv.Serve(tcpLn); err != nil {
			errCh <- fmt.Errorf("tcp server: %w", err)
		}
	}()
	go func() {
		logger.Info("HTTP health server listening", "addr", cfg.HealthAddr)
		if err := httpSrv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errCh <- fmt.Errorf("health server: %w", err)
		}
	}()

	sigCtx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	var runErr error
	select {
	case <-sigCtx.Done():
		logger.Info("shutdown signal received")
	case runErr = <-errCh:
	}

	shutCtx, shutCancel := context.WithTimeout(context.Background(), shutdownTimeout)
	defer shutCancel()

	if err := tcpSrv.Shutdown(shutCtx); err != nil {
		logger.Warn("tcp shutdown error", "err", err)
	}
	if err := httpSrv.Shutdown(shutCtx); err != nil {
		logger.Warn("health server shutdown error", "err", err)
	}

	return runErr
}
