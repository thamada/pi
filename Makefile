# Local Pi coding agent + ROCm llama-server (AMD GPU via amd-smi)
SHELL := /bin/bash
ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
export PATH := $(ROOT)/bin:$(shell command -v npm >/dev/null 2>&1 && npm prefix -g)/bin:$(PATH)

.PHONY: help deps detect-gpu build-server model models settings install-pi setup usagi start-server stop-server status run clean distclean

help:
	@$(ROOT)/scripts/make-help.sh

deps:
	@$(ROOT)/scripts/install-deps.sh

detect-gpu:
	@$(ROOT)/scripts/detect-gpu.sh

build-server: deps
	@$(ROOT)/scripts/build-llama-server.sh
	@if [ -z "$(PI_SKIP_NEXT_STEP)" ]; then \
	  $(ROOT)/scripts/next-step-banner.sh "BUILD COMPLETE" "llama-server binary ready." "make run"; \
	fi

model:
	@$(ROOT)/scripts/download-model.sh

models:
	@if [ -n "$(MODEL)" ]; then \
	  python3 $(ROOT)/scripts/pi_models.py --select "$(MODEL)" --download; \
	else \
	  python3 $(ROOT)/scripts/pi_models.py; \
	fi

settings:
	@python3 $(ROOT)/scripts/pi_settings.py

install-pi: deps
	@$(ROOT)/scripts/install-pi.sh

setup:
	@$(MAKE) PI_SKIP_NEXT_STEP=1 deps detect-gpu build-server install-pi
	@PI_SKIP_NEXT_STEP=1 python3 $(ROOT)/scripts/pi_models.py --select "$$(python3 -c 'import json; print(json.load(open("$(ROOT)/config/models.json"))["default"])')" --download
	@$(ROOT)/scripts/next-step-banner.sh "SETUP COMPLETE" "All systems online." "make run"

usagi:
	@$(ROOT)/scripts/install-deps.sh preview

start-server:
	@$(ROOT)/scripts/start-llama-server.sh

stop-server:
	@$(ROOT)/scripts/stop-llama-server.sh

status:
	@echo "== settings =="; python3 $(ROOT)/scripts/pi_settings.py --show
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
	@if [ -z "$(PI_SKIP_NEXT_STEP)" ]; then \
	  $(ROOT)/scripts/next-step-banner.sh "CLEAN COMPLETE" "Build artifacts removed (models kept)." "make build-server"; \
	fi

distclean:
	@$(MAKE) PI_SKIP_NEXT_STEP=1 clean
	rm -rf $(ROOT)/models $(ROOT)/.pi/agent/bin $(ROOT)/.pi/agent/sessions
	rm -f $(ROOT)/.pi/agent/auth.json $(ROOT)/.pi/agent/models-store.json
	rm -f $(ROOT)/.pi/agent/models.json $(ROOT)/.pi/agent/settings.json
	rm -f $(ROOT)/config/settings.local.json
	@$(ROOT)/scripts/next-step-banner.sh "DISTCLEAN COMPLETE" "Full local reset finished." "make setup"
