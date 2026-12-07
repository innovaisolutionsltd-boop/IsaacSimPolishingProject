# IsaacSimPolishingProject
isaac sim polishing simulation


# HPDC Die Finishing — Robotic Simulation

Isaac Sim / Isaac Lab simulation of robotic finishing for high-pressure die casting (HPDC) dies.
A fixed robot arm finishes the top face of a CNC-machined die in six 60° sectors. Between sectors, the robot signals an indexing turntable fixture to rotate 60°.
The goal is to reduce form deviation from about **120 µm** (CNC output) to **≤ 20 µm**, with a surface finish below mirror, replacing manual polishing.

- **Die steels:** H13 and P20, 32–52 HRC
- **Tools used today by hand, now automated in stages:** oil stones, lapper fiber stones, diamond files, emery sheets, then a lapping machine

> **Status:** Simulation phase, 12 weeks (7 Dec 2026 – 28 Feb 2027). Physical deployment is out of scope for this repo until milestone M4.
> **Owner:** InnovAI Solutions, Bengaluru

---

## How it works

```
Finished-die CAD (STL) ─┐
                        ├─► Register (coarse + ICP) ─► Deviation map ─► Split into 6 sectors
CNC snapshot (STL) ─────┘                                                     │
Die metadata (steel, HRC) ────────────────────────────► removal coefficients  │
                                                                              ▼
 ┌──────────────── for each tool stage (oil stone → fiber stone → diamond file → emery) ─────────┐
 │  Pick tool from rack                                                                          │
 │   ┌──────────────────────── per sector, 6 times ──────────────────────────┐                   │
 │   │ Plan toolpath ─► Force-controlled strokes ─► Retract ─► Index request  │                   │
 │   │      ▲                                                  │             │                   │
 │   │      └── Re-locate die ◄── In position ◄── Table turns 60° ◄┘         │                   │
 │   └────────────────────────────────────────────────────────────────────────┘                   │
 │  Virtual re-scan ─► stage target met (leaves allowance for next stage)? ── no ─► repeat stage  │
 └────────────────────────────────────────────────────────────────────────────────────────────────┘
                                         │
                                         ▼
           Final check: form ≤ 20 µm, predicted Ra on target ─► Lapping (separate station)
```

**Tool stages**

| Stage | Tool | Job on the die | Robot motion | Simulation model |
| --- | --- | --- | --- | --- |
| 1 | Oil stones, coarse → fine | Bulk removal of ~100 µm and CNC cusp marks | Reciprocating stroke along the surface normal | Flat rectangular patch, coefficient per grit, stone wear |
| 2 | Lapper fiber stones | Ribs, narrow slots, edges, fillets | Short reciprocating strokes | Narrow patch, only on regions flagged as detail |
| 3 | Diamond files | Local high spots and small corners still out of tolerance | Short strokes, low force | Line or point contact, only where error remains |
| 4 | Emery sheets, grit sequence | Remove stone scratches, lower Ra | Orbital or rotary pad, compliant backing | Very low removal; Ra from a lookup table |
| 5 | Lapping machine | Final finish, below mirror | Separate station (proposed, not on the robot) | Not simulated in the cell |

Grit sizes per stage are set in `configs/tools.yaml` and confirmed by the process expert.

- **Sector window:** the robot only works the 60° window facing it (−30° to +30° in the top view). Every sector is rotated into the same window, so reach and collisions are checked once.
- **Material removal:** Isaac Sim does not model abrasive wear, so we implement it ourselves. Preston's law (removal ∝ pressure × speed × time) displaces snapshot-mesh vertices along their normals, computed on the GPU with NVIDIA Warp. There is one coefficient for each combination of **tool, grit, steel and hardness**, read from coupon-trial data and interpolated by HRC. The coefficient falls as stones and sheets wear, and resets on a dress or sheet change.
- **Surface finish:** micro-roughness is not simulated. Ra is predicted from the final grit and number of passes, using a lookup table from coupon trials.
- **Tool changes:** each stage runs over all six sectors before the next tool is picked, which keeps tool changes to one per stage.
- **Handshake:** `index_request` and `in_position` are published as ROS 2 topics, so the same signals can later drive the real turntable PLC (through BREWS). The robot is interlocked while the table moves.

---

## Requirements

| Item | Version / minimum |
| --- | --- |
| OS | Ubuntu 24.04 (22.04 is deprecated in Isaac Sim) or Windows 11 |
| GPU | NVIDIA RTX, 16 GB VRAM minimum, 24 GB+ recommended |
| RAM | 32 GB minimum |
| Isaac Sim | 6.2 (pinned in `docs/environment.md`) |
| Isaac Lab | Release paired with Isaac Sim 6.2 |
| Python | 3.12 |
| Python packages | see `requirements.txt` (Open3D, trimesh, numpy, warp-lang, pyyaml, matplotlib) |

Before installing anything, run the **Isaac Sim Compatibility Checker** and keep a screenshot of the result in `docs/log/`.

Official guides:
- Isaac Sim requirements: https://docs.isaacsim.omniverse.nvidia.com/latest/installation/requirements.html
- Isaac Lab installation: https://docs.nvidia.com/isaaclab/isaac-lab/installation

---

## Setup

```bash
# 1. Clone
git clone <repo-url> hpdc-die-finishing-sim
cd hpdc-die-finishing-sim

# 2. Create an isolated Python 3.12 environment (uv, venv or conda)
python3.12 -m venv .venv
source .venv/bin/activate

# 3. Install Isaac Sim and Isaac Lab
#    Follow the official Isaac Lab installation guide (link above), using the
#    exact versions recorded in docs/environment.md.

# 4. Install project dependencies
pip install -r requirements.txt

# 5. Check the environment
python scripts/check_env.py
```

If an install step fails, add the error and the fix to the **Troubleshooting** section below in the same PR.

---

## Repository layout

```
hpdc-die-finishing-sim/
├── README.md
├── requirements.txt
├── configs/
│   ├── cell.yaml              # robot model, base pose, turntable, tool rack, safe pose
│   ├── tools.yaml             # tool stages, grits, contact patch, stroke, wear, change rules
│   ├── materials.yaml         # H13 / P20: Preston coefficients per tool and grit vs HRC
│   ├── process.yaml           # force band, stroke speed, sector overlap, stage allowances, stop rules
│   └── scenarios/             # S1–S10 validation scenarios
├── data/                      # NOT committed (see Data); sample dies live in the shared store
│   ├── README.md              # where to get the files, naming rules
│   └── coupons/               # coupon-trial results (depth removed, Ra) used for calibration
├── assets/
│   └── usd/                   # cell_v0.usd, robot, turntable, fixture, die prims
├── src/hpdc_sim/
│   ├── io/                    # STL loading, unit checks, STL → USD
│   ├── registration/          # coarse alignment + ICP
│   ├── deviation/             # signed distance, removal-depth map
│   ├── sectors/               # azimuth split into 6 × 60° sectors with overlap
│   ├── planning/              # toolpaths, tool orientation, dwell
│   ├── control/               # IK, admittance / force control
│   ├── tools/                 # tool definitions, tool changer, wear and dress logic
│   ├── removal/               # Preston material-removal model (Warp), Ra lookup
│   ├── cell/                  # sector state machine, ROS 2 handshake, interlock
│   └── metrics/               # logging, per-sector KPIs, reports
├── scripts/                   # entry points (see Usage)
├── tests/                     # unit tests (plate test for removal model, frames, sectors)
├── results/                   # NOT committed; run outputs
└── docs/
    ├── environment.md         # pinned versions and install notes
    ├── frames_and_units.md    # coordinate frames and unit conventions
    └── log/                   # weekly logs, demo notes
```

---

## Data

Each die needs two STL files and one metadata file:

| File | Meaning |
| --- | --- |
| `dieNN_cad.stl` | Finished-die design (target geometry), exported from STEP with chord error well below 20 µm |
| `dieNN_cnc.stl` | Snapshot of the CNC output (as-machined geometry) |
| `dieNN_meta.yaml` | Steel, hardness and finish target for this die |

Example `dieNN_meta.yaml`:

```yaml
die_id: die01
steel: H13          # H13 or P20
hardness_hrc: 48    # measured value, within 32–52
form_tolerance_um: 20
form_metric: max    # max or rms, per customer spec
ra_target_um: null  # numeric target still open; "below mirror" for now
lapping: separate   # separate station (default) or robot
```

Coupon-trial data goes in `data/coupons/`, with one CSV per steel. Each row records the tool, grit, hardness, force, stroke speed, time, depth removed and resulting Ra.

Rules:
- Units in files are **millimetres**. The simulation uses metres internally, and reports use mm / µm.
- Keep a `dieNN_source.txt` beside each pair saying where the files came from and the date.
- Customer die data is **confidential**: never commit it. `data/` and `results/` are in `.gitignore`.

---

## Frames and units

Full definitions are in `docs/frames_and_units.md`. In short:

- **Die frame:** origin on the turntable axis at the plane of the die's top face; **Z** up along the table axis; **X** points at the robot when the table is at 0°.
- **Sector k (k = 0…5):** points with top-view angle φ = atan2(y, x) between 60k − 30° and 60k + 30°, plus a small boundary overlap (default 2–3°).
- **Deviation:** signed distance from snapshot to CAD, where **positive means excess material**.

---

## Usage

The entry points below are planned; each is added in the week shown in the project plan.

```bash
# Inspect and check a die's STL files (units, size, normals, completeness)
python scripts/inspect_die.py --die data/die01

# Register snapshot to CAD and compute the deviation map
python scripts/register.py  --die data/die01 --out results/die01
python scripts/deviation.py --die data/die01 --out results/die01

# Split into sectors and plan toolpaths
python scripts/plan_sectors.py --die data/die01 --config configs/process.yaml

# Fit removal coefficients and the Ra lookup from coupon trials
python scripts/calibrate.py --coupons data/coupons/ --out configs/materials.yaml

# Run the full simulated finishing cycle (all tool stages, 6 sectors per stage)
python scripts/run_cell.py --die data/die01 --cell configs/cell.yaml \
    --tools configs/tools.yaml --materials configs/materials.yaml --process configs/process.yaml

# Run a single stage only (useful while tuning)
python scripts/run_cell.py --die data/die01 --stage oil_stone

# Run validation scenarios in Isaac Lab (parallel, randomized)
python scripts/run_scenarios.py --scenarios configs/scenarios/ --num-envs 16
```

Outputs go to `results/<die>/<run-id>/`: deviation maps before and after, per-sector logs, and a summary report.

---

## Acceptance criteria (simulation close, M4)

- Final form deviation **≤ 20 µm** on the specified surfaces (max or RMS, as in the customer spec)
- No over-removal below the CAD surface beyond tolerance
- Contact force within the agreed band; zero collisions; 100% of the top face reached
- Seams between sectors within tolerance
- Removal model calibrated against coupon trials for each steel and tool stage
- Predicted Ra meets the numeric target, once it is agreed (below mirror finish)

Logged per sector and stage: start and end deviation (max, RMS), contact force, stroke count, time, tool wear, index error. Logged per die: tool changes and total cycle time.

---

## Milestones

| Gate | Week | Criteria |
| --- | --- | --- |
| M1 | 4 | Cell twin runs; sample dies registered; deviation maps shown on the die |
| M2 | 7 | First closed-loop run: scan → plan → finish all 6 sectors → re-scan |
| M3 | 10 | Validation scenarios S1–S10 executed; report v1 |
| M4 | 12 | All acceptance criteria met; hardware spec frozen; handover package |

---

## Contributing

- Branch from `main`: `feature/<short-name>` or `fix/<short-name>`.
- Keep pull requests small; one reviewer is required before merge.
- Add or update a test for every change in `src/`.
- Commit at least daily, and write messages in the imperative ("Add ICP residual check").
- Never commit customer data, large meshes or results; use the shared data store.

---

## Troubleshooting

| Problem | Fix |
| --- | --- |
| Die appears 1000× too big or too small | STL is in mm but was imported as m (or the reverse); check the unit conversion in `io/` |
| Removal far too fast or too slow | Check `steel` and `hardness_hrc` in the die's meta file, and that `materials.yaml` has a coefficient for that tool and grit |
| _add new issues here_ | |

---

## License

Proprietary — © InnovAI Solutions. All rights reserved.
