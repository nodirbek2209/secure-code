"""Run the local PII models on the benchmark (offline) and write predictions.

  uv run --python 3.12 --with gliner2 --with "transformers>=5" --with torch \
      python -I scripts/eval/predict_models.py app/test/data/pii_benchmark.jsonl models eval_out
"""

import json
import os
import sys
import time

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"

DATA, MODELS, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
WHICH = sys.argv[4] if len(sys.argv) > 4 else "both"
cases = [json.loads(l) for l in open(DATA, encoding="utf-8") if l.strip()]

GLINER_LABELS = ["person", "email", "phone_number", "address", "passport_number", "national_id_number", "iban",
                 "card_number", "bank_account", "password", "api_key", "secret", "access_token", "ip_address"]


def write(name, rows):
    with open(f"{OUT}/{name}", "w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")


def gliner():
    from gliner2 import GLiNER2

    model = GLiNER2.from_pretrained(f"{MODELS}/gliner2-pii")
    rows = []
    for c in cases:
        text = c["text"]
        t = time.perf_counter()
        res = model.extract_entities(text, GLINER_LABELS, threshold=0.5, include_confidence=True, include_spans=True)
        ms = (time.perf_counter() - t) * 1000
        spans = []
        for label, values in (res.get("entities") or {}).items():
            for v in values:
                if isinstance(v, dict):
                    s, e, val = v.get("start"), v.get("end"), v.get("text", "")
                else:
                    s, e, val = None, None, v
                if s is None and val:
                    s = text.find(val)
                    e = s + len(val) if s >= 0 else None
                if s is not None and s >= 0 and e:
                    spans.append({"type": label, "start": s, "end": e})
        rows.append({"id": c["id"], "ms": ms, "spans": spans})
    write("pred_gliner.jsonl", rows)


def merge_fragments(text, ents):
    """The pipeline's 'simple' aggregation splits BIOES spans at E-/S- tokens
    ('Ali Karim' + 'ov'); join adjacent fragments of the same group back together."""
    out = []
    for e in sorted(ents, key=lambda x: x["start"]):
        s, end = e["start"], e["end"]
        while s < end and text[s].isspace():
            s += 1
        if s >= end:
            continue
        if out and out[-1]["type"] == e["entity_group"] and s - out[-1]["end"] <= 1 and text[out[-1]["end"]:s].strip() == "":
            out[-1]["end"] = end
        else:
            out.append({"type": e["entity_group"], "start": s, "end": end})
    return out


def openai():
    from transformers import pipeline

    clf = pipeline("token-classification", model=f"{MODELS}/openai-privacy-filter", aggregation_strategy="simple", device="cpu")
    rows = []
    for c in cases:
        t = time.perf_counter()
        ents = clf(c["text"])
        ms = (time.perf_counter() - t) * 1000
        rows.append({"id": c["id"], "ms": ms, "spans": merge_fragments(c["text"], ents)})
    write("pred_openai.jsonl", rows)


if WHICH in ("both", "gliner"):
    gliner()
    print("gliner done", flush=True)
if WHICH in ("both", "openai"):
    openai()
    print("openai done", flush=True)
