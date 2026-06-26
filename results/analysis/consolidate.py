#!/usr/bin/env python3
"""Consolida os summary JSONs de todas as estratégias em um CSV.

Uso:
    python3 consolidate.py     (executar de qualquer diretório)

Gera: results/processed/consolidated_metrics.csv
"""

import json
import csv
import re
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent.parent
RAW_DIR = BASE_DIR / "results" / "raw"
OUTPUT = BASE_DIR / "results" / "processed" / "consolidated_metrics.csv"

STRATEGIES = ["e1", "e2", "e3", "e4", "e5", "e6"]

def natural_sort_key(path):
    match = re.search(r'_run(\d+)', path.stem)
    return int(match.group(1)) if match else 0

rows = []

for strat in STRATEGIES:
    strat_dir = RAW_DIR / strat
    if not strat_dir.is_dir():
        print(f"  {strat}: pasta não encontrada em {strat_dir}, pulando.")
        continue

    summaries = sorted(
        strat_dir.glob(f"{strat}_run*_summary.json"),
        key=natural_sort_key,
    )
    print(f"  {strat}: {len(summaries)} arquivos encontrados")

    for sf in summaries:
        stem = sf.stem
        run_num = stem.split("_run")[1].split("_")[0]

        with open(sf) as f:
            data = json.load(f)

        m = data.get("metrics", {})

        def get_metric(name, stat="avg"):
            metric = m.get(name, {})
            return metric.get(stat, None)

        row = {
            "strategy": strat.upper(),
            "run": int(run_num),
            "wips": get_metric("iterations", "rate"),
            "http_reqs_rate": get_metric("http_reqs", "rate"),
            "p50_global": get_metric("http_req_duration", "med"),
            "p90_global": get_metric("http_req_duration", "p(90)"),
            "p95_global": get_metric("http_req_duration", "p(95)"),
            "avg_global": get_metric("http_req_duration", "avg"),
            "max_global": get_metric("http_req_duration", "max"),
            "error_rate": get_metric("errors", "value"),
            "total_reqs": get_metric("http_reqs", "count"),
            "data_received_bytes": get_metric("data_received", "count"),
            "p95_home": get_metric("latency_home", "p(95)"),
            "p95_new_products": get_metric("latency_new_products", "p(95)"),
            "p95_best_sellers": get_metric("latency_best_sellers", "p(95)"),
            "p95_product_detail": get_metric("latency_product_detail", "p(95)"),
            "p95_search": get_metric("latency_search", "p(95)"),
            "p95_shopping_cart": get_metric("latency_shopping_cart", "p(95)"),
            "p95_buy_request": get_metric("latency_buy_request", "p(95)"),
            "p95_buy_confirm": get_metric("latency_buy_confirm", "p(95)"),
            "p95_order_inquiry": get_metric("latency_order_inquiry", "p(95)"),
        }
        rows.append(row)

OUTPUT.parent.mkdir(parents=True, exist_ok=True)
if rows:
    fieldnames = list(rows[0].keys())
    with open(OUTPUT, "w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)
    print(f"\nCSV gerado: {OUTPUT} ({len(rows)} linhas)")
    print(f"Colunas: {', '.join(fieldnames)}")
    strats_ok = set(r["strategy"] for r in rows)
    runs_total = len(rows)
    print(f"Estratégias: {len(strats_ok)} | Total runs: {runs_total}")
else:
    print("Nenhum dado encontrado. Execute os testes primeiro.")
