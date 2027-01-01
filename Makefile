SHELL := /bin/sh
export PATH := $(HOME)/.blood/bin:$(PATH)

BLOOD_INSTALL_URL := https://blood-lang.org/install.sh
BIN_DIR := bin

UNAME_S := $(shell uname -s 2>/dev/null || echo Unknown)
ifeq ($(UNAME_S),Darwin)
  DEFAULT_PREFIX := $(shell if [ -d /opt/homebrew/bin ] && [ -w /opt/homebrew/bin ]; then echo /opt/homebrew/bin; elif [ -d /usr/local/bin ] && [ -w /usr/local/bin ]; then echo /usr/local/bin; else echo "$(HOME)/.local/bin"; fi)
  BIN_EXT :=
else ifeq ($(UNAME_S),Linux)
  DEFAULT_PREFIX := $(shell if [ -n "$$XDG_BIN_HOME" ]; then echo "$$XDG_BIN_HOME"; elif [ -w /usr/local/bin ] && [ "$$(id -u)" = "0" ]; then echo /usr/local/bin; else echo "$(HOME)/.local/bin"; fi)
  BIN_EXT :=
else ifneq (,$(findstring MINGW,$(UNAME_S))$(findstring MSYS,$(UNAME_S))$(findstring CYGWIN,$(UNAME_S)))
  DEFAULT_PREFIX := $(shell if [ -n "$$LOCALAPPDATA" ]; then echo "$$LOCALAPPDATA/Programs/slack-blood"; else echo "$(HOME)/.local/bin"; fi)
  BIN_EXT := .exe
else
  DEFAULT_PREFIX := $(HOME)/.local/bin
  BIN_EXT :=
endif

BIN := $(BIN_DIR)/slack-blood$(BIN_EXT)
PREFIX ?= $(DEFAULT_PREFIX)
SKILL_DIR ?= $(HOME)/.agents/skills/slack-blood

.PHONY: help ensure-blood install-blood check lint test test-network test-all verify build build-dev install-bin install-skill install clean

help: ## Show available targets
	@awk 'BEGIN {FS = ":.*## "; printf "Usage: make <target>\n\nTargets:\n"} /^[a-zA-Z0-9_-]+:.*## / {printf "  %-14s %s\n", $$1, $$2}' $(MAKEFILE_LIST)
	@printf "\nDetected OS: %s  |  Default PREFIX: %s  |  SKILL_DIR: %s\n" "$(UNAME_S)" "$(PREFIX)" "$(SKILL_DIR)"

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

install-bin: build ## Build release binary and install to OS-native PREFIX (override with PREFIX=...)
	@mkdir -p "$(PREFIX)"
	install -m 0755 "$(BIN)" "$(PREFIX)/slack-blood$(BIN_EXT)"
	@echo "Installed $(PREFIX)/slack-blood$(BIN_EXT)"
	@case ":$$PATH:" in \
		*":$(PREFIX):"*) ;; \
		*) echo "Note: $(PREFIX) is not currently on your PATH." ;; \
	esac

install-skill: ## Install SKILL.md globally via skills / npx skills (fallback: SKILL_DIR)
	@if command -v skills >/dev/null 2>&1; then \
		skills add . -g -y; \
	elif command -v npx >/dev/null 2>&1 && npx --no-install skills --version >/dev/null 2>&1; then \
		npx --no-install skills add . -g -y; \
	else \
		mkdir -p "$(SKILL_DIR)"; \
		install -m 0644 skills/slack-blood/SKILL.md "$(SKILL_DIR)/SKILL.md"; \
		echo "Installed $(SKILL_DIR)/SKILL.md"; \
	fi

install: install-bin install-skill ## Install release binary (OS-native PREFIX) and agent skill

clean: ## Remove build artifacts (bin/)
	rm -rf "$(BIN_DIR)"
