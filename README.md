# Local Pi + ROCm llama-server

Run the Pi coding agent against a local AMD GPU (ROCm/HIP) `llama-server`.

日本語版: [README_ja.md](README_ja.md)

## Prerequisites

- AMD GPU with ROCm (`hipconfig`, `amd-smi`)
- `cmake`, `build-essential`, `nodejs`, `npm`
- Python 3 (stdlib `curses` for `make models` / `make settings`)

## Quick start

```bash
make setup   # detect GPU, build pinned llama-server, install Pi, download default model
make run     # start llama-server, then launch Pi
```

| Item | Default |
| --- | --- |
| Endpoint | `http://127.0.0.1:9931` |
| Model | `qwen3.5-9b` (`Qwen3.5-9B-Q4_K_M.gguf`) |
| llama.cpp pin | `b12977` in `config/versions.env` (Qwen3.5 / Qwen4 capable) |

## Architecture

`make run` connects the local Pi coding agent to a ROCm-backed `llama-server`. Make and shell/Python scripts handle GPU detection, builds, settings, and model selection.

### Runtime layout

```mermaid
flowchart LR
  subgraph User["User"]
    Make["Makefile<br/>setup / run / settings / models"]
  end

  subgraph Scripts["scripts/"]
    Lib["lib.sh<br/>settings & model resolution"]
    Deps["install-deps.sh"]
    Detect["detect-gpu.sh"]
    Build["build-llama-server.sh"]
    Banner["next-step-banner.sh"]
    Start["start-llama-server.sh"]
    RunPi["run-pi.sh"]
    SettingsTUI["pi_settings.py"]
    ModelsTUI["pi_models.py"]
  end

  subgraph Runtime["Runtime"]
    Pi["Pi coding agent<br/>.pi/agent/"]
    Server["llama-server<br/>bin/llama-server"]
    GPU["AMD GPU<br/>ROCm / HIP"]
    Weights["models/*.gguf"]
  end

  Make --> Deps & SettingsTUI & ModelsTUI & Detect & Build & Banner & Start & RunPi
  SettingsTUI & ModelsTUI --> Banner
  SettingsTUI & ModelsTUI & Start & RunPi --> Lib
  Detect --> Build
  Build --> Server
  Start --> Server
  RunPi --> Pi
  Pi -->|"OpenAI-compatible API<br/>127.0.0.1:9931"| Server
  Server --> GPU
  Server --> Weights
```

### Config and state layers

Factory defaults (tracked) are separate from local overrides (gitignored). Runtime resolution is last-wins.

```mermaid
flowchart TB
  subgraph Tracked["Tracked (git)"]
    SettingsFactory["config/settings.json<br/>factory defaults"]
    ModelsCatalog["config/models.json<br/>model catalog"]
    Versions["config/versions.env<br/>llama.cpp pin"]
  end

  subgraph Local["Local (gitignored)"]
    SettingsLocal["config/settings.local.json<br/>delta overrides"]
    SettingsEnv[".run/settings.env<br/>host/port/ctx/ngl"]
    ModelEnv[".run/model.env<br/>selected model"]
    PiAgent[".pi/agent/<br/>models.json / settings.json"]
    ModelFiles["models/<br/>GGUF weights"]
    Binary["bin/llama-server"]
  end

  SettingsFactory --> SettingsLocal
  SettingsLocal --> SettingsEnv
  SettingsLocal --> ModelEnv
  ModelsCatalog --> ModelEnv
  ModelEnv --> PiAgent
  SettingsLocal --> PiAgent
  Versions --> Binary
```

Model resolution order (`lib.sh`): `MODEL=` → `.run/model.env` → `settings.local.json` → `settings.json` → catalog `default`

### `make run` flow

```mermaid
sequenceDiagram
  participant U as User
  participant M as make run
  participant S as llama-server
  participant P as Pi
  participant G as AMD GPU

  U->>M: make run
  M->>S: start-server<br/>load settings & model
  S->>G: HIP inference
  M->>P: run-pi.sh
  P->>S: chat / completions
  S-->>P: streaming response
  P-->>U: coding-agent TUI
```

See [`doc/design.md`](doc/design.md) for full design details.

## Settings

```bash
make settings   # TUI: ↑/↓ move, ←/→ change, r reset defaults, Enter save
# or non-interactive:
python3 scripts/pi_settings.py --set locale=ja
python3 scripts/pi_settings.py --reset
```

Saves overrides to **`config/settings.local.json`** (gitignored).  
Factory defaults stay in `config/settings.json` (tracked).  
Fields: language, default model, host/port, ctx, ngl, Pi theme.  
Context choices run from 4096 through 262144 (256K). Values above the selected model's native context length are not offered, and save / server start clamp to that limit.  
`r` / `--reset` clears the local file and reapplies factory defaults.  
`make help` follows the selected display language (`en` / `ja`).

## Switch models

```bash
make models                        # interactive TUI (↑/↓/←/→, Enter); prompts to download if missing
make models MODEL=gemma4-e4b       # non-interactive select (+ download if missing)
make stop-server && make start-server   # reload server with the new weights
```

Selection is **local only**: updates `config/settings.local.json` + `.run/model.env` and regenerates `.pi/agent` configs (all gitignored). Factory `config/models.json` `default` is unchanged. Offers download when weights are absent. Catalog: `config/models.json`.

| ID | Alias | Size (approx.) | Notes |
| --- | --- | --- | --- |
| `qwen3.5-9b` | `Qwen3.5-9B-Q4_K_M` | 5.3GiB | Default; fits ≤16GB VRAM |
| `gemma4-e4b` | `gemma-4-E4B-it-Q4_K_M` | 4.6GiB | Gemma 4 E4B instruct; fits ≤16GB VRAM |
| `bonsai-8b` | `Bonsai-8B-Q1_0` | 1.1GiB | PrismML 1-bit; needs Q1_0 kernels |
| `qwen4-35b-iq1_s` | `Qwen4-35B-A3B-UD-IQ1_S` | 9.8GiB (+ lazy PLE) | Recommended Qwen4 for ≤16GB VRAM |
| `qwen4-35b-iq2_xs` | `Qwen4-35B-A3B-IQ2_XS` | 23.6GiB | Single-file lighter quant; CPU+GPU offload |
| `qwen4-35b` | `Qwen4-35B-A3B-Q4_K_M` | 37GiB | Higher quality; needs more RAM/VRAM |

## Common commands

| Command | Description |
| --- | --- |
| `make help` | Localized help (`en` / `ja` from settings) |
| `make deps` | Install missing build deps / ngrok via apt, and cloudflared from GitHub Releases if missing (TTY shows hopping bunny) |
| `make usagi` | Preview the setup bunny animation (Ctrl+C to stop; no apt) |
| `make settings` | Settings TUI (language, model, host/port/ctx/ngl, theme) |
| `make status` | Settings / GPU / pin / model / server status |
| `make build-server` | Rebuild llama-server at the pinned tag |
| `make model` | Download weights for the currently selected model |
| `make models` / `make models MODEL=<id>` | Pick default model (TUI / non-interactive) |
| `make start-server` / `make stop-server` | Server lifecycle |
| `make clean` | Remove build artifacts (keeps model files) |
| `make distclean` | Full reset including models and Pi local state |

## Optional overrides

```bash
LLAMA_CPP_TAG=b12977 make build-server
MODEL_REPO=... MODEL_FILE=... make model
LLAMA_BASE_URL=http://127.0.0.1:9931 make run
```

## References

Official Pi coding agent resources:

- Website / docs: [https://pi.dev](https://pi.dev) · [https://docs.pi.dev](https://docs.pi.dev)
- GitHub: [https://github.com/earendil-works/pi](https://github.com/earendil-works/pi)
- npm: [@earendil-works/pi-coding-agent](https://www.npmjs.com/package/@earendil-works/pi-coding-agent)
