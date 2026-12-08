import csv, sys, statistics, collections
path = sys.argv[1]
dur = collections.defaultdict(list); fail = collections.defaultdict(list); reqs = collections.Counter()
ts = collections.defaultdict(list); status = collections.defaultdict(collections.Counter)
with open(path) as f:
    for r in csv.DictReader(f):
        s = r["scenario"]; m = r["metric_name"]; v = float(r["metric_value"])
        if m == "http_req_duration": dur[s].append(v)
        elif m == "http_req_failed": fail[s].append(v)
        elif m == "http_reqs": reqs[s] += 1; ts[s].append(int(r["timestamp"])); status[s][r["status"]] += 1
def pct(a, p):
    a = sorted(a); return a[min(len(a)-1, int(len(a)*p))]
print(f"{'etapa':12}{'reqs':>6}{'falha%':>8}{'p50(ms)':>10}{'p95(ms)':>10}{'max(ms)':>10}  status")
for s in ["aquecimento","baixa","media","alta","descida"]:
    d = dur[s]; fl = fail[s]
    if not d: print(s, "sem dados"); continue
    print(f"{s:12}{reqs[s]:>6}{100*sum(fl)/len(fl):>8.1f}{pct(d,.5):>10.0f}{pct(d,.95):>10.0f}{max(d):>10.0f}  {dict(status[s])}")
