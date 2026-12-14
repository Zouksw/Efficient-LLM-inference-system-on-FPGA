#!/usr/bin/env python3
"""Run DATE25 fp16_dot4 C-sim / synthesis with the Vitis 2026.1 Python API."""

import datetime
import os
import sys

import vitis

HERE = os.path.dirname(os.path.abspath(__file__))
steps = [
    s.strip()
    for s in os.environ.get("DATE25_STEPS", "csim,synth").split(",")
    if s.strip()
]
for s in steps:
    if s not in ("csim", "synth"):
        raise SystemExit("DATE25_STEPS 只支持 csim,synth")
ws = os.environ.get("DATE25_WS", "").strip()
if not ws:
    ws = os.path.join(
        HERE, "ws_date25_" + datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
    )
os.makedirs(ws, exist_ok=True)
cfg = os.path.join(HERE, "date25.cfg")
print(f"[date25-hls] steps={steps}")
print(f"[date25-hls] workspace={ws}")
print(f"[date25-hls] cfg={cfg}")

client = vitis.create_client()
client.set_workspace(path=ws)
comp = client.create_hls_component(name="fp16_dot4", cfg_file=cfg)
for s in steps:
    run_name = "C_SIMULATION" if s == "csim" else "SYNTHESIS"
    print(f"[date25-hls] ==== {run_name} ====")
    comp.run(run_name)
    print(f"[date25-hls] ==== {run_name} done ====")
vitis.dispose()
print("DATE25_HLS DONE")
