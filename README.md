# Local Pi + ROCm llama-server

Run the Pi coding agent against a local AMD GPU (ROCm/HIP) `llama-server` with two Make commands.

## Prerequisites

- AMD GPU with ROCm (`hipconfig`, `amd-smi`)
- `cmake`, `build-essential`, `nodejs`, `npm`

## Quick start

```bash
make setup   # detect GPU, build llama-server, download model, install Pi
make run     # start llama-server, then launch Pi
```

Default model: `Qwen3.5-9B-Q4_K_M.gguf`  
Default endpoint: `http://127.0.0.1:9931`

## Common commands

| Command | Description |
| --- | --- |
| `make status` | GPU / server / binary / model status |
| `make start-server` | Start llama-server in the background |
| `make stop-server` | Stop llama-server |
| `make clean` | Remove build artifacts (keeps model) |
| `make distclean` | Full reset (also removes model and Pi local state) |

## Optional overrides

```bash
MODEL_REPO=... MODEL_FILE=... make model
LLAMA_BASE_URL=http://127.0.0.1:9931 make run
```

See `doc/design.md` for architecture details.

## References

Official Pi coding agent resources:

- Website / docs: [https://pi.dev](https://pi.dev) · [https://docs.pi.dev](https://docs.pi.dev)
- GitHub: [https://github.com/earendil-works/pi](https://github.com/earendil-works/pi)
- npm: [@earendil-works/pi-coding-agent](https://www.npmjs.com/package/@earendil-works/pi-coding-agent)
