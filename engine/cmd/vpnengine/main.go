// Standalone sing-box engine process.
//
// The Rust control plane writes the config JSON to a temp file, spawns this
// binary (`vpnengine run -c <file>`) and kills it on disconnect. Using a
// separate process keeps the VPN engine out of the Flutter/Rust address space
// and avoids needing a C toolchain on Windows.
//
// sing-box 1.12+ requires the option registries when parsing a config (DNS
// server types are resolved through the context), so this file builds the
// context from the `include` package instead of plain json.Unmarshal.
package main

import (
	"context"
	"flag"
	"fmt"
	"os"
	"os/signal"
	"syscall"

	singbox "github.com/sagernet/sing-box"
	"github.com/sagernet/sing-box/include"
	"github.com/sagernet/sing-box/option"
	singjson "github.com/sagernet/sing/common/json"
	"github.com/sagernet/sing/service"
)

func fatal(format string, args ...any) {
	fmt.Fprintf(os.Stderr, format+"\n", args...)
	os.Exit(1)
}

func main() {
	configPath := flag.String("c", "", "path to sing-box config JSON")
	check := flag.Bool("check", false, "validate the config and exit")
	// Allow the documented `vpnengine run -c file` form: the Go flag package
	// stops at the first non-flag argument.
	args := os.Args[1:]
	if len(args) > 0 && args[0] == "run" {
		args = args[1:]
	}
	flag.CommandLine.Parse(args)

	if *configPath == "" {
		fatal("usage: vpnengine run -c <config.json>")
	}

	data, err := os.ReadFile(*configPath)
	if err != nil {
		fatal("read config: %v", err)
	}

	ctx := service.ContextWithDefaultRegistry(context.Background())
	ctx = include.Context(ctx)

	var opts option.Options
	if err := singjson.UnmarshalContext(ctx, data, &opts); err != nil {
		fatal("parse config: %v", err)
	}

	if *check {
		fmt.Println("config ok")
		return
	}

	ctx, stop := signal.NotifyContext(ctx, os.Interrupt, syscall.SIGTERM)
	defer stop()

	instance, err := singbox.New(singbox.Options{Context: ctx, Options: opts})
	if err != nil {
		fatal("create engine: %v", err)
	}
	if err := instance.Start(); err != nil {
		fatal("start engine: %v", err)
	}

	<-ctx.Done()
	_ = instance.Close()
}
