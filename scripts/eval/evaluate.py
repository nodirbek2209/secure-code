"""Score predictions against the benchmark and write docs/evaluation.md.

  python3 scripts/eval/evaluate.py app/test/data/pii_benchmark.jsonl eval_out docs/evaluation.md
"""

import json
import statistics
import sys
from collections import defaultdict

DATA, PRED_DIR, REPORT = sys.argv[1], sys.argv[2], sys.argv[3]
TYPES = ["PERSON", "EMAIL", "PHONE", "CARD", "IBAN", "PASSPORT", "ADDRESS", "SECRET", "IP"]

# Map every system's labels onto the gold taxonomy. None = neutral: it still
# masks text (so it counts for protection) but is not scored as a typed prediction.
MAPS = {
    "regex": {"PERSON": "PERSON", "EMAIL": "EMAIL", "PHONE": "PHONE", "CARD": "CARD", "IBAN": "IBAN", "PASSPORT": "PASSPORT",
              "INTERNAL_IP": "IP", "PASSWORD": "SECRET", "API_KEY": "SECRET", "JWT": "SECRET", "PRIVATE_KEY": "SECRET",
              "HIGH_ENTROPY": "SECRET", "INTERNAL_HOST": None, "KEYWORD": None},
    "gliner": {"person": "PERSON", "email": "EMAIL", "phone_number": "PHONE", "address": "ADDRESS", "passport_number": "PASSPORT",
               "national_id_number": "PASSPORT", "iban": "IBAN", "card_number": "CARD", "bank_account": "ACCOUNT",
               "password": "SECRET", "api_key": "SECRET", "secret": "SECRET", "access_token": "SECRET", "ip_address": "IP"},
    "openai": {"private_person": "PERSON", "private_email": "EMAIL", "private_phone": "PHONE", "private_address": "ADDRESS",
               "account_number": "ACCOUNT", "secret": "SECRET", "private_url": None, "private_date": None},
}
COMPATIBLE = {"ACCOUNT": {"CARD", "IBAN", "PASSPORT"}}
COVER = 0.9

cases = {c["id"]: c for c in (json.loads(l) for l in open(DATA, encoding="utf-8") if l.strip())}


def load(name, mapping):
    rows = {}
    for l in open(f"{PRED_DIR}/pred_{name}.jsonl", encoding="utf-8"):
        r = json.loads(l)
        spans = []
        for s in r["spans"]:
            t = mapping.get(s["type"], None) if s["type"] in mapping else None
            spans.append({"type": t, "start": s["start"], "end": s["end"]})
        rows[r["id"]] = {"ms": r["ms"], "spans": spans}
    return rows


def union(a, b):
    return {i: {"ms": a[i]["ms"] + b[i]["ms"], "spans": a[i]["spans"] + b[i]["spans"]} for i in a}


def matches(pred_t, gold_t):
    return pred_t == gold_t or gold_t in COMPATIBLE.get(pred_t, ())


def score(preds):
    prot = defaultdict(lambda: [0, 0])            # type -> [protected, total]
    prot_slice = defaultdict(lambda: [0, 0])      # lang/category -> [protected, total]
    rec = defaultdict(lambda: [0, 0])             # typed recall
    tp_pred = fp_pred = 0
    neg_alarm = neg_total = 0
    leaked_examples = []
    for cid, c in cases.items():
        p = preds[cid]["spans"]
        covered = [False] * len(c["text"])
        for s in p:
            for i in range(max(0, s["start"]), min(len(covered), s["end"])):
                covered[i] = True
        if c["category"] == "negative":
            neg_total += 1
            if any(s["type"] is not None for s in p):
                neg_alarm += 1
        for g in c["spans"]:
            n = g["end"] - g["start"]
            ok = sum(covered[g["start"]:g["end"]]) >= COVER * n
            prot[g["type"]][0] += ok
            prot[g["type"]][1] += 1
            key = c["lang"] if c["category"] == "prose" else c["category"]
            prot_slice[key][0] += ok
            prot_slice[key][1] += 1
            if not ok and len(leaked_examples) < 400:
                leaked_examples.append((g["type"], g["value"][:60], c["text"][:90]))
            hit = any(s["type"] and matches(s["type"], g["type"]) and s["start"] < g["end"] and s["end"] > g["start"] for s in p)
            rec[g["type"]][0] += hit
            rec[g["type"]][1] += 1
        for s in p:
            if s["type"] is None:
                continue
            if any(matches(s["type"], g["type"]) and s["start"] < g["end"] and s["end"] > g["start"] for g in c["spans"]):
                tp_pred += 1
            else:
                fp_pred += 1
    ms = [v["ms"] for v in preds.values()]
    tot_p = sum(v[0] for v in prot.values())
    tot = sum(v[1] for v in prot.values())
    r_hit = sum(v[0] for v in rec.values())
    precision = tp_pred / (tp_pred + fp_pred) if tp_pred + fp_pred else 0
    recall = r_hit / tot
    return {
        "protected": tot_p / tot,
        "leak_rate": 1 - tot_p / tot,
        "precision": precision,
        "recall": recall,
        "f1": 2 * precision * recall / (precision + recall) if precision + recall else 0,
        "false_alarm": neg_alarm / neg_total,
        "ms_mean": statistics.mean(ms),
        "ms_p95": sorted(ms)[int(len(ms) * .95)],
        "per_type": {t: prot[t][0] / prot[t][1] for t in TYPES if prot[t][1]},
        "per_slice": {k: v[0] / v[1] for k, v in sorted(prot_slice.items())},
        "leaks": leaked_examples,
    }


systems = {}
regex = load("regex", MAPS["regex"])
systems["Secure Code rules (Dart, built-in)"] = regex
try:
    gl = load("gliner", MAPS["gliner"])
    systems["GLiNER2-PII (205M)"] = gl
    systems["Rules + GLiNER2-PII"] = union(regex, gl)
    # Recommended hybrid: the model only adds what rules cannot see (names, addresses,
    # ID numbers in prose); identifier-looking spans are dropped so code is never masked.
    import re
    IDENT = re.compile(r"^[A-Za-z_][\w.]*$|[${}()=]")
    MODEL_ONLY = {"PERSON", "ADDRESS", "PASSPORT"}

    def model_filtered(preds):
        out = {}
        for cid, r in preds.items():
            text = cases[cid]["text"]
            keep = [s for s in r["spans"] if s["type"] in MODEL_ONLY
                    and not (IDENT.search(text[s["start"]:s["end"]]) and " " not in text[s["start"]:s["end"]].strip())]
            out[cid] = {"ms": r["ms"], "spans": keep}
        return out

    systems["Rules + GLiNER2-PII (names/addresses/IDs only) — recommended"] = union(regex, model_filtered(gl))
except FileNotFoundError:
    gl = None
try:
    oa = load("openai", MAPS["openai"])
    systems["OpenAI Privacy Filter (1.5B / 50M active)"] = oa
    systems["Rules + OpenAI Privacy Filter"] = union(regex, oa)
except FileNotFoundError:
    oa = None

results = {name: score(p) for name, p in systems.items()}
gold_counts = defaultdict(int)
for c in cases.values():
    for g in c["spans"]:
        gold_counts[g["type"]] += 1


def pct(x):
    return f"{x * 100:.1f}%"


lines = [
    "# Detection benchmark",
    "",
    f"{len(cases)} synthetic, labelled test cases ({sum(gold_counts.values())} sensitive values): 300 English, 150 Uzbek (Latin) and "
    "150 Russian support/chat texts, 250 code/config/log snippets, and 150 clean texts with nothing sensitive "
    "(env-var references, hashes, UUIDs, versions, company and city names) to measure false alarms.",
    "Generated by `scripts/eval/generate_dataset.py` (fixed seed); cards pass Luhn, IBANs pass mod-97.",
    "",
    f"Gold values per type: " + ", ".join(f"{t} {gold_counts[t]}" for t in TYPES) + ".",
    "",
    "**Protected** = at least 90% of the value's characters would be masked (any label), i.e. it does not leak. "
    "**Precision / recall / F1** are typed and overlap-based (OpenAI's `account_number` counts for card, IBAN and passport). "
    "**False alarms** = share of clean texts where anything was flagged. Latency is per text on a MacBook CPU (Apple Silicon); "
    "the models run in PyTorch, the rules in Dart.",
    "",
    "## Overall",
    "",
    "| System | Protected | Leak rate | Precision | Recall | F1 | False alarms | Mean ms | p95 ms |",
    "|---|---|---|---|---|---|---|---|---|",
]
for name, r in results.items():
    lines.append(f"| {name} | **{pct(r['protected'])}** | {pct(r['leak_rate'])} | {pct(r['precision'])} | {pct(r['recall'])} | "
                 f"{pct(r['f1'])} | {pct(r['false_alarm'])} | {r['ms_mean']:.1f} | {r['ms_p95']:.1f} |")
lines += ["", "## Protected, by type", "", "| Type | " + " | ".join(results) + " |", "|---|" + "---|" * len(results)]
for t in TYPES:
    lines.append(f"| {t} ({gold_counts[t]}) | " + " | ".join(pct(r["per_type"].get(t, 0)) for r in results.values()) + " |")
slices = list(next(iter(results.values()))["per_slice"])
names = {"en": "English prose", "uz": "Uzbek prose", "ru": "Russian prose", "code": "Code / config / logs"}
lines += ["", "## Protected, by text kind", "", "| Kind | " + " | ".join(results) + " |", "|---|" + "---|" * len(results)]
for s in slices:
    lines.append(f"| {names.get(s, s)} | " + " | ".join(pct(r["per_slice"][s]) for r in results.values()) + " |")

for name, r in results.items():
    by_type = defaultdict(list)
    for t, v, ctx in r["leaks"]:
        by_type[t].append((v, ctx))
    lines += ["", f"<details><summary>Leak examples: {name}</summary>", ""]
    for t in TYPES:
        for v, ctx in by_type[t][:3]:
            lines.append(f"- **{t}** `{v}` in “{ctx.replace(chr(10), ' ')}…”")
    lines += ["", "</details>"]

open(REPORT, "w", encoding="utf-8").write("\n".join(lines) + "\n")
json.dump({k: {kk: vv for kk, vv in v.items() if kk != "leaks"} for k, v in results.items()},
          open(f"{PRED_DIR}/summary.json", "w"), indent=2)
print("\n".join(lines[:lines.index("## Protected, by text kind") + 2 + len(slices) + 2]))
