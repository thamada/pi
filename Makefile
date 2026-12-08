# Local Pi coding agent + ROCm llama-server (AMD GPU via amd-smi)
SHELL := /bin/bash
ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
export PATH := $(ROOT)/bin:$(shell command -v npm >/dev/null 2>&1 && npm prefix -g)/bin:$(PATH)

.PHONY: help deps detect-gpu build-server model models install-pi setup start-server stop-server status run clean distclean

help:
	@echo "Targets:"
	@echo "  make setup              - deps + GPU + pinned llama-server + default model + Pi"
	@echo "  make run                - start llama-server (ROCm) then launch Pi"
	@echo "  make detect-gpu         - show AMD GPU info from amd-smi"
	@echo "  make build-server       - HIP build of llama-server @ pinned tag (config/versions.env)"
	@echo "  make models             - interactive TUI to pick default model (↑↓/Enter)"
	@echo "  make models MODEL=<id>  - non-interactive select (+ download if missing)"
	@echo "  make model              - download currently selected model weights"
	@echo "  make install-pi         - install Pi coding agent + local provider config"
	@echo "  make start-server       - start llama-server in background"
	@echo "  make stop-server        - stop llama-server"
	@echo "  make status             - health / GPU / process / pin / model status"
	@echo "  make clean              - stop server; remove bin/ vendor/ .run/ logs (keeps model)"
	@echo "  make distclean          - clean + remove models and Pi local agent bins"
	@echo ""
	@echo "Model ids: see config/models.json (qwen3.5-9b, qwen4-35b, ...)"
	@echo "llama.cpp pin: config/versions.env"

deps:
	@command -v cmake >/dev/null || { \
	  echo "Installing build deps..."; \
	  if [ "$$(id -u)" -eq 0 ]; then \
	    SUDO=""; \
	  elif command -v sudo >/dev/null; then \
	    SUDO="sudo"; \
	  else \
	    echo "Need root or sudo to install cmake build-essential nodejs npm pkg-config"; \
	    exit 1; \
	  fi; \
	  $$SUDO apt-get update -qq && \
	  $$SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq cmake build-essential nodejs npm pkg-config; \
	}
	@command -v node >/dev/null || { echo "node missing"; exit 1; }
	@command -v npm >/dev/null || { echo "npm missing"; exit 1; }
	@command -v hipconfig >/dev/null || { echo "hipconfig missing (install ROCm)"; exit 1; }
	@command -v amd-smi >/dev/null || { echo "amd-smi missing"; exit 1; }
	@echo "deps OK"

detect-gpu:
	@$(ROOT)/scripts/detect-gpu.sh

build-server: deps
	@$(ROOT)/scripts/build-llama-server.sh

model:
	@$(ROOT)/scripts/download-model.sh

models:
	@if [ -n "$(MODEL)" ]; then \
	  python3 $(ROOT)/scripts/pi_models.py --select "$(MODEL)" --download; \
	else \
	  python3 $(ROOT)/scripts/pi_models.py; \
	fi

install-pi: deps
	@$(ROOT)/scripts/install-pi.sh

setup: deps detect-gpu build-server install-pi
	@python3 $(ROOT)/scripts/pi_models.py --select "$$(python3 -c 'import json; print(json.load(open("$(ROOT)/config/models.json"))["default"])')" --download
	@echo "Setup complete. Run: make run"

start-server:
	@$(ROOT)/scripts/start-llama-server.sh

stop-server:
	@$(ROOT)/scripts/stop-llama-server.sh

status:
	@echo "== GPU =="; $(ROOT)/scripts/detect-gpu.sh || true
	@echo "== llama.cpp pin =="; \
	  if [[ -f $(ROOT)/config/versions.env ]]; then . $(ROOT)/config/versions.env; echo "pinned: $${LLAMA_CPP_TAG}"; else echo "pinned: (missing)"; fi; \
	  if [[ -x $(ROOT)/bin/llama-server ]]; then $(ROOT)/bin/llama-server --version 2>&1 | head -2; else echo "binary: missing"; fi
	@echo "== model selection =="; python3 $(ROOT)/scripts/pi_models.py --list
	@echo "== llama-server =="; \
	  if curl -fsS "$${LLAMA_BASE_URL:-http://127.0.0.1:9931}/health" >/dev/null 2>&1; then \
	    echo "healthy: $${LLAMA_BASE_URL:-http://127.0.0.1:9931}"; \
	    curl -fsS "$${LLAMA_BASE_URL:-http://127.0.0.1:9931}/v1/models" 2>/dev/null || true; \
	  else \
	    echo "not running"; \
	  fi
	@echo "== binaries =="; \
	  ls -l $(ROOT)/bin/llama-server 2>/dev/null || echo "llama-server: missing"; \
	  (command -v pi && pi --version) 2>/dev/null || echo "pi: missing"
	@command -v amd-smi >/dev/null && amd-smi monitor -u -p -t 2>/dev/null | head -20 || true

run: start-server
	@$(ROOT)/scripts/run-pi.sh

clean: stop-server
	rm -rf $(ROOT)/bin $(ROOT)/vendor $(ROOT)/.run
	@find $(ROOT) -maxdepth 2 -type f -name '*.log' -delete 2>/dev/null || true
	@echo "Cleaned build artifacts (models retained). Rebuild with: make build-server"

distclean: clean
	rm -rf $(ROOT)/models $(ROOT)/.pi/agent/bin $(ROOT)/.pi/agent/sessions
	rm -f $(ROOT)/.pi/agent/auth.json $(ROOT)/.pi/agent/models-store.json
	@echo "Removed models and Pi local agent state. Full restore: make setup"
