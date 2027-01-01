SHELL := /bin/sh
export PATH := $(HOME)/.blood/bin:$(PATH)

BLOOD_INSTALL_URL := https://blood-lang.org/install.sh
BIN_DIR := bin
BIN := $(BIN_DIR)/slack-blood
PREFIX ?= $(HOME)/.local/bin

.PHONY: help ensure-blood install-blood check lint test test-network test-all verify build build-dev install clean

help: ## Show available targets
	@awk 'BEGIN {FS = ":.*## "; printf "Usage: make <target>\n\nTargets:\n"} /^[a-zA-Z0-9_-]+:.*## / {printf "  %-14s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

ensure-blood: ## Install Blood toolchain if not already installed
	@if command -v blood >/dev/null 2>&1; then \
		blood --version; \
	else \
		echo "Blood not found on PATH or $(HOME)/.blood/bin; installing from $(BLOOD_INSTALL_URL)..."; \
		curl -fsSL "$(BLOOD_INSTALL_URL)" | sh; \
		command -v blood >/dev/null 2>&1 || { echo "Error: blood still not found after install. Add $(HOME)/.blood/bin to PATH." >&2; exit 1; }; \
		blood --version; \
	fi

install-blood: ensure-blood ## Alias for ensure-blood

check: ensure-blood ## Type, effect, and ownership check
	blood check

lint: ensure-blood ## Run Blood static linter (0 findings required)
	blood lint

test: ensure-blood ## Run offline unit and integration tests
	blood test --skip-tag network

test-network: ensure-blood ## Run unauthenticated network smoke test (api.test)
	blood test --tag network

test-all: ensure-blood ## Run all tests (offline + network)
	blood test

verify: check test lint ## Run check, offline tests, and lint

build: ensure-blood ## Build release native binary to bin/slack-blood
	@mkdir -p "$(BIN_DIR)"
	blood build --release -o "$(BIN)"

build-dev: ensure-blood ## Build dev native binary to bin/slack-blood
	@mkdir -p "$(BIN_DIR)"
	blood build --dev -o "$(BIN)"

install: build ## Build release binary and install to PREFIX (default: ~/.local/bin)
	@mkdir -p "$(PREFIX)"
	install -m 0755 "$(BIN)" "$(PREFIX)/slack-blood"
	@echo "Installed $(PREFIX)/slack-blood"

clean: ## Remove build artifacts (bin/)
	rm -rf "$(BIN_DIR)"
