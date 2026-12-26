"""Summarize a selected interval in a compare.py CSV. Times are Unix seconds."""
import argparse
import csv
import statistics

parser = argparse.ArgumentParser()
parser.add_argument("file")
parser.add_argument("--start", type=float, default=0)
parser.add_argument("--end", type=float, default=float("inf"))
args = parser.parse_args()
with open(args.file) as f:
    rows = [row for row in csv.DictReader(f) if args.start <= float(row["unix"]) <= args.end]
if len(rows) < 2:
    parser.error("Need at least two samples")
print(len(rows), "samples", rows[0]["unix"], "to", rows[-1]["unix"])
def describe(label, values):
    if len(values) > 1:
        p95 = statistics.quantiles(values,n=20,method="inclusive")[18]
        print(f"{label}: n={len(values)} median={statistics.median(values):.2f} p95={p95:.2f} max={max(values):.2f}")
pings = [float(r["ping_ms"]) for r in rows if r["ping_ms"]]
print("Unanswered probes:", len(rows)-len(pings))
describe("Ping ms", pings)
for field in ("interface_rx_bytes","xstream_udp_bytes","other_console_udp_bytes"):
    rates = []
    for a,b in zip(rows, rows[1:]):
        dt = float(b["unix"])-float(a["unix"])
        if not a[field] or not b[field] or not 0 < dt < 2:
            continue
        delta = int(b[field])-int(a[field])
        if delta >= 0:
            rates.append(delta*8e-6/dt)
    if any(rates):
        describe(field+" Mbps", rates)
