# Local Pi coding agent + ROCm llama-server (AMD GPU via amd-smi)
SHELL := /bin/bash
ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
export PATH := $(ROOT)/bin:$(shell command -v npm >/dev/null 2>&1 && npm prefix -g)/bin:$(PATH)

.PHONY: help deps detect-gpu build-server model install-pi setup start-server stop-server status run clean distclean

help:
	@echo "Targets:"
	@echo "  make setup         - deps + detect GPU + build llama-server + model + Pi"
	@echo "  make run           - start llama-server (ROCm) then launch Pi"
	@echo "  make detect-gpu    - show AMD GPU info from amd-smi"
	@echo "  make build-server  - minimal HIP build of llama-server only"
	@echo "  make model         - download Qwen3.5-9B-Q4_K_M.gguf"
	@echo "  make install-pi    - install Pi coding agent + local provider config"
	@echo "  make start-server  - start llama-server in background"
	@echo "  make stop-server   - stop llama-server"
	@echo "  make status        - health / GPU / process status"
	@echo "  make clean         - stop server; remove bin/ vendor/ .run/ build logs (keeps model)"
	@echo "  make distclean     - clean + remove downloaded models and Pi local agent bins"

deps:
	@command -v cmake >/dev/null || { echo "Installing build deps..."; sudo apt-get update -qq && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq cmake build-essential nodejs npm pkg-config; }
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

install-pi: deps
	@$(ROOT)/scripts/install-pi.sh

setup: deps detect-gpu build-server model install-pi
	@echo "Setup complete. Run: make run"

start-server:
	@$(ROOT)/scripts/start-llama-server.sh

stop-server:
	@$(ROOT)/scripts/stop-llama-server.sh

status:
	@echo "== GPU =="; $(ROOT)/scripts/detect-gpu.sh || true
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
	@echo "== model =="; ls -lh $(ROOT)/models/Qwen3.5-9B-Q4_K_M.gguf 2>/dev/null || echo "model: missing"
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
