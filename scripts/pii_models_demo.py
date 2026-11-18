"""Run the local PII models on sample texts (fully offline).

Usage (from the repo root, after scripts/download_models.sh):
  uv run --python 3.12 --with gliner2 --with "transformers>=5" --with torch \
      python -I scripts/pii_models_demo.py models

No network access is needed or used: both models load from local folders.
"""

import os
import sys
import time

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"

MODELS = sys.argv[1] if len(sys.argv) > 1 else "models"

SAMPLES = [
    "Customer Ali Karimov, card 4111 1111 1111 1111, reports an error in this function. Our DB password is P@ssw0rd!.",
    "Email john.smith@acme.com or call +1 415 555 0199. IBAN GB82 WEST 1234 5698 7654 32.",
    'DB_URL = "postgres://admin:S3cr3t!x@db.corp.local:5432/bank"\napi_key = "sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123"',
    "Mijoz Aziz Rahimov (pasport AA1234567, tel +998 90 123 45 67) Toshkent, Chilonzor 5-uyda yashaydi.",
    "Клиент Иван Петров, паспорт 4509 123456, проживает по адресу: Москва, ул. Ленина, д. 10.",
]

GLINER_LABELS = [
    "person", "email", "phone_number", "address", "passport_number", "national_id_number",
    "iban", "card_number", "bank_account", "password", "api_key", "secret", "access_token", "ip_address",
]


def run_gliner():
    from gliner2 import GLiNER2

    t = time.time()
    model = GLiNER2.from_pretrained(f"{MODELS}/gliner2-pii")
    print(f"\n=== GLiNER2-PII (loaded in {time.time() - t:.1f}s) ===")
    for text in SAMPLES:
        t = time.time()
        res = model.extract_entities(text, GLINER_LABELS, threshold=0.5, include_confidence=True, include_spans=True)
        ms = (time.time() - t) * 1000
        print(f"\n> {text[:90]!r}  [{ms:.0f} ms]")
        for label, values in (res.get("entities") or {}).items():
            for v in values:
                if isinstance(v, dict):
                    print(f"   {label:18} {v.get('text')!r}  conf={v.get('confidence', 0):.2f}")
                else:
                    print(f"   {label:18} {v!r}")


def run_openai():
    from transformers import pipeline

    t = time.time()
    clf = pipeline("token-classification", model=f"{MODELS}/openai-privacy-filter", aggregation_strategy="simple", device="cpu")
    print(f"\n=== OpenAI Privacy Filter (loaded in {time.time() - t:.1f}s) ===")
    for text in SAMPLES:
        t = time.time()
        out = clf(text)
        ms = (time.time() - t) * 1000
        print(f"\n> {text[:90]!r}  [{ms:.0f} ms]")
        for e in out:
            print(f"   {e['entity_group']:18} {text[e['start']:e['end']]!r}  score={e['score']:.2f}")


if __name__ == "__main__":
    which = sys.argv[2] if len(sys.argv) > 2 else "both"
    if which in ("both", "gliner"):
        run_gliner()
    if which in ("both", "openai"):
        run_openai()
