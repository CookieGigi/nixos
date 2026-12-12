# Local AI on xps

Ollama runs on the XPS dGPU (RTX 4070 Laptop) as the single local inference
engine for system-integration use cases: embeddings, small generation and
document OCR. It listens on `127.0.0.1:11434` only — the firewall stays
closed and file contents never leave the laptop. Heavy generation stays on
the server's llama.cpp.

Models are pulled at first start by `ollama-model-loader.service` into
persisted `/var/lib/ollama`. Pulls are not pinned in VRAM, and
`OLLAMA_KEEP_ALIVE=10m` lets the dGPU return to D3cold (RTD3) when idle.

| Role | Model | Size | Context | Endpoint |
| --- | --- | --- | --- | --- |
| Embeddings | `embeddinggemma-2` | 1.3 GB | 8K embed (256K backbone) | `POST /api/embed` or `/v1/embeddings` (768-dim, MRL-truncatable) |
| Small gen / vision | `qwen3.5:4b` | ~4 GB | 256K | `POST /api/chat` or `/v1/chat/completions` |
| OCR / document parsing | `AuditAid/PaddleOCR-VL-1.8-GGUF` | 1.8 GB | 131K | `POST /api/chat`, image + prompt `OCR:` → markdown |

All three fit resident in the 8 GB VRAM (~4.6 GB total observed); the
display runs on the iGPU, so the dGPU is free for compute. Indexing runs in
phases (OCR pass, then embed pass) to keep memory predictable.

EmbeddingGemma 2 (Google DeepMind, 740M params) maps text, code, images,
video and audio into one 768-dimensional space — so the hybrid-search index
can embed screenshots, OCR'd pages or audio notes next to text chunks. It is
task-steered: retrieval queries must carry the task instruction prefix (HF
`prompt_name='query'`); documents are embedded without it.

OCR model selection (evaluated live, Dec 2026): granite-docling-258m
degenerated into token-repeat loops on real scans (v2 GGUFs need the
unmerged llama.cpp PR #33607); glm-ocr works but is the weakest of the
current crop; PaddleOCR-VL-1.8 via the AuditAid registry model (projector
included) was the clear winner — ~7 s per A4 page on the dGPU — with
qwen3.5:4b as the retry model for pages it struggles on.

## API examples

```bash
# Embeddings (hybrid search indexer/query)
curl -s localhost:11434/api/embed \
  -d '{"model": "embeddinggemma-2", "input": ["chunk 1", "chunk 2"]}'

# Chat
curl -s localhost:11434/v1/chat/completions \
  -d '{"model": "qwen3.5:4b", "messages": [{"role": "user", "content": "hi"}]}'

# OCR — image goes base64 in "images" (inline base64 in curl -d hits shell
# arg limits; use a real client)
```

```python
import base64, json, urllib.request
img = base64.b64encode(open("page.png", "rb").read()).decode()
req = urllib.request.Request("http://localhost:11434/api/chat",
    data=json.dumps({"model": "AuditAid/PaddleOCR-VL-1.8-GGUF", "stream": False,
        "messages": [{"role": "user", "content": "OCR:", "images": [img]}]}).encode(),
    headers={"Content-Type": "application/json"})
print(json.load(urllib.request.urlopen(req))["message"]["content"])
```

## Ops

- Runs as the static system user `ollama` (not the module's default
  `DynamicUser`): impermanence bind-mounts `/var/lib/ollama`, and systemd's
  DynamicUser mode relocates state dirs to `/var/lib/private/ollama` — the
  rename of the mount point fails with EBUSY. `DynamicUser=false` is forced
  in `modules/ai/ollama.nix` to keep the public path and a stable UID.
- Add a model: append to `services.ollama.loadModels` in
  `modules/ai/ollama.nix`, rebuild; the loader unit pulls it.
- Check: `ollama list`, `systemctl status ollama ollama-model-loader`,
  `journalctl -u ollama -f`.
- First request after idle pays a model load (~1–2 s); keep-alive covers the
  next 10 minutes.
- PDFs must be rasterized first (OCR models take images only):
  `nix shell nixpkgs#poppler-utils -c pdftoppm -png -r 150 doc.pdf pg`.

## Roadmap

- **Phase 1** — hybrid filesystem search (BM25 + vector over
  `embeddinggemma-2` embeddings, RRF fusion) as a separate project; this
  engine is its only dependency. Scanned documents go through
  PaddleOCR-VL-1.8 first; the extracted text embeds back into the same
  `embeddinggemma-2` space. Route hard pages to `qwen3.5:4b`.
