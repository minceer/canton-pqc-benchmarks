# Canton `v3.8.1` PQC (`ML-DSA-65`) Benchmarks, Concurrent Key Rotation & Operational Findings

**Apache-2.0** · Zero Canton fork · Reproducible scripts & raw results against stock **`canton-open-source-3.8.1.tar.gz`**

This repository provides reproducible benchmarks and operational tests for **ML-DSA-65 (NIST FIPS 204)** vs. **Ed25519 (`EC-Curve25519`)** on Canton `v3.8.1` (`crypto.enable-experimental = true`), intended as a shared baseline for the Canton Key Management SIG and validator/custody operators.

> **Version & Scope Note (`v3.8.1` vs. `main`):**
> - All measurements below were executed on stock **`canton-open-source-3.8.1`** (local in-memory BFT synchronizer: `sequencer1`, `mediator1`, `participant1`, `participant2` — all four nodes configured with the tested signing algorithm; **not** Splice/MainNet).
> - In `v3.8.0`/`v3.8.1` release binaries, `ML-DSA-65` is gated behind `crypto.enable-experimental = true`, while `CryptoValidator.scala` and `kms-driver-api` v1 (`KmsDriverSpecsConverter.scala`) reject `ML-DSA-65`. **Both gaps were resolved on `digital-asset/canton` `main` (`b2faf055`, Dec 18, 2026)**, which promotes `MlDsa65` to production (`experimental = false`, `SignatureFormat.Concat`, RFC 9964) and wires `CryptoValidator`, `PartyJWTAuthService`, `JceJwks`, and `kms-driver-api` v1. Once the corresponding open-source release binary is published, external-party and KMS-driver tests will be added here.
> - **Root namespace keys are out of scope:** Rotation scripts rotate `OwnerToKeyMapping` signing keys (`Protocol` + `SequencerAuthentication`) only; root namespace keys are unchanged.

---

## Test Environment
- **Topology & Process Model:** All four Canton nodes (`sequencer1`, `mediator1`, `participant1`, `participant2`) and the concurrent console load client share **one JVM (`-Xmx3g`) on a 6 vCPU Linux VM** (11 GB RAM).
- **Canton:** `canton-open-source-3.8.1` (`storage.type = memory`, `sequencer.type = BFT`)
- **JVM / Crypto Provider:** OpenJDK `21.0.13.1`, Canton-bundled Bouncy Castle `1.87` (`bcprov-jdk18on`)

---

## 1. Concurrent Canton Ping & Enforced Traffic-Control Benchmark (3 Alternating Runs × 1,008 pings)

- **Workload per run:** `10` sequential warmup pings + **`16` concurrent workers × `63` pings = `1,008` pings/run** (`3,024` pings per algorithm, `6,048` pings total), with all four nodes and the load client sharing one JVM on 6 vCPU.
- **Run order (alternating to remove host/cache/thermal order bias):**
  - `run1`: `ed25519` → `mldsa65`
  - `run2`: `mldsa65` → `ed25519`
  - `run3`: `ed25519` → `mldsa65`
- **Traffic Control:** Enabled via `TrafficControlParameters(maxBaseTrafficAmount = 0, readVsWriteScalingFactor = 200, enforceRateLimiting = true, baseEventCost = 0, freeConfirmationResponses = false)` with a 1 GB test balance per member, reporting **traffic cost as metered under these test parameters (not MainNet parameters)** in `extraTrafficConsumed`.

### Per-Run Results (`scripts/01_benchmark.canton`)
| Suite | Run (Order) | OK / Attempted | Failed | Timed-Out | Elapsed (s) | Throughput (pings/s) | Avg (ms) | p50 (ms) | p95 (ms) | p99 (ms) | Max (ms) | Total Traffic (B/ping) | `p1` (B/ping) | `p2` (B/ping) | `mediator1` (B/ping) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **Ed25519** | `run1` (1st) | 1,008 / 1,008 | 0 | 0 | 98.18 | 10.27 | 1,539.9 | 1,415 | 2,406 | 2,758 | 3,040 | 7,522.4 | 3,476.9 | 3,741.5 | 304.0 |
| **Ed25519** | `run2` (2nd) | 1,008 / 1,008 | 0 | 0 | 98.58 | 10.22 | 1,516.4 | 1,433 | 2,249 | 2,727 | 3,064 | 7,522.0 | 3,476.7 | 3,741.3 | 304.0 |
| **Ed25519** | `run3` (1st) | 1,008 / 1,008 | 0 | 0 | 102.69 | 9.82 | 1,598.5 | 1,497 | 2,519 | 3,200 | 3,484 | 7,523.4 | 3,477.4 | 3,742.0 | 304.0 |
| **Ed25519** | **3-Run Mean** | **3,024 / 3,024** | **0** | **0** | **99.82** | **10.10** | **1,551.6** | **1,448** | **2,391** | **2,895** | **3,196** | **7,522.6** | **3,477.0** | **3,741.6** | **304.0** |
| **ML-DSA-65** | `run1` (2nd) | 1,008 / 1,008 | 0 | 0 | 117.61 | 8.57 | 1,849.0 | 1,751 | 2,865 | 3,309 | 3,597 | 20,898.8 | 10,165.1 | 10,429.7 | 304.0 |
| **ML-DSA-65** | `run2` (1st) | 1,008 / 1,008 | 0 | 0 | 114.59 | 8.80 | 1,794.9 | 1,668 | 2,902 | 3,766 | 4,037 | 20,898.5 | 10,164.9 | 10,429.6 | 304.0 |
| **ML-DSA-65** | `run3` (2nd) | 1,008 / 1,008 | 0 | 0 | 112.80 | 8.94 | 1,765.7 | 1,653 | 2,717 | 3,194 | 3,304 | 20,898.1 | 10,164.8 | 10,429.3 | 304.0 |
| **ML-DSA-65** | **3-Run Mean** | **3,024 / 3,024** | **0** | **0** | **115.00** | **8.77** | **1,803.2** | **1,691** | **2,828** | **3,423** | **3,646** | **20,898.5** | **10,164.9** | **10,429.5** | **304.0** |

### Key Takeaways (Concurrent Ping & Traffic Metering)
- **Traffic cost per ping (`B/ping`, metered under these test parameters — not MainNet parameters):** ML-DSA-65 metered **20,898.5 B/ping** vs. **7,522.6 B/ping** for Ed25519 — a **2.78×** total metered traffic increase (**+13,375.9 B/ping**). Participant traffic rose **2.92×** on `participant1` (`3,477.0 → 10,164.9 B/ping`) and **2.79×** on `participant2` (`3,741.6 → 10,429.5 B/ping`).
- **Unexplained mediator metric:** `mediator1` metered traffic remained flat at **`304.0 B/ping`** across both `Ed25519` and `ML-DSA-65`; why mediator traffic did not increase under `ML-DSA-65` is **not yet explained** and remains an open item to investigate.
- **Concurrent throughput & latency:** Under 16 concurrent workers across all 3 alternating runs (all nodes and load client sharing one JVM on 6 vCPU), ML-DSA-65 reduced ping throughput by **13.2%** (`10.10 → 8.77 pings/s`) and increased p50/p95/p99 latency by **+16.8% / +18.3% / +18.2%** (`0` failures and `0` timeouts across all 6,048 pings).
- Raw CSVs & summaries: `results/benchmark_{ed25519,mldsa65}_run{1,2,3}.csv` and `results/summary_{ed25519,mldsa65}_run{1,2,3}.txt`.

---

## 2. In-Process Canton JCE / Bouncy Castle `1.87` Crypto Primitive Benchmark (`n = 1,500`)

Executed inside Canton `v3.8.1`'s JVM using `JceSecurityProvider.bouncyCastleProvider` (`BC 1.87`, OpenJDK `21.0.13.1`, 256-byte payload): `200` warmup ops + **3 interleaved rounds × 500 ops = `1,500` samples/algorithm** (rotated order per round), plus `100` keygen samples (`0` failures across all operations).

| Algorithm | PubKey SPKI | Signature | Operation | `n` (OK / Fail) | Min (µs) | Avg (µs) | p50 (µs) | p95 (µs) | p99 (µs) | Max (µs) | Max/Min |
|---|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Ed25519** | 44 B | 64 B | `keygen` | 100 / 0 | 78.1 | 136.7 | 126.3 | 229.4 | 348.9 | 528.2 | 6.8× |
| **Ed25519** | 44 B | 64 B | `sign` | 1,500 / 0 | 41.2 | 67.4 | 62.4 | 112.3 | 172.3 | 467.8 | 11.4× |
| **Ed25519** | 44 B | 64 B | `verify` | 1,500 / 0 | 97.1 | 139.8 | 133.7 | 191.9 | 265.2 | 944.3 | 9.7× |
| **ECDSA-P256** | 91 B | 70 B | `keygen` | 100 / 0 | 240.7 | 367.9 | 331.5 | 548.5 | 630.2 | 728.7 | 3.0× |
| **ECDSA-P256** | 91 B | 70 B | `sign` | 1,500 / 0 | 105.8 | 167.6 | 156.9 | 233.7 | 413.6 | 1,414.8 | 13.4× |
| **ECDSA-P256** | 91 B | 70 B | `verify` | 1,500 / 0 | 110.8 | 180.0 | 168.5 | 252.8 | 455.2 | 1,075.5 | 9.7× |
| **ML-DSA-65** | 1,974 B | 3,309 B | `keygen` | 100 / 0 | 409.1 | 577.8 | 577.8 | 709.0 | 758.2 | 770.7 | 1.9× |
| **ML-DSA-65** | 1,974 B | 3,309 B | `sign` | 1,500 / 0 | 302.3 | 1,012.7 | 794.6 | 2,296.3 | 3,312.5 | 39,706.8 | 131.3× |
| **ML-DSA-65** | 1,974 B | 3,309 B | `verify` | 1,500 / 0 | 195.1 | 274.7 | 263.0 | 353.6 | 479.2 | 1,422.7 | 7.3× |

> **Variance & Tail Interpretation:** `max` and `max/min` extremes (e.g., `ML-DSA-65 sign` single outlier at `39.7 ms`) should **not** be attributed to ML-DSA rejection sampling alone — JVM GC pauses, JIT/OS scheduling jitter, and ML-DSA rejection sampling all contribute to single-sample maxima. The steady-state `p95/p50` spread (`2.89×` for ML-DSA-65 sign vs. `1.80×` for Ed25519 sign) and `p99/p50` spread (`4.17×` vs. `2.76×`) are more reliable indicators of signing variance. Notably, **ML-DSA-65 verification (`p50 = 263.0 µs`) is only ~2× Ed25519 (`133.7 µs`)**.

Raw data: `results/crypto_primitives.csv` and `results/summary_crypto_primitives.txt`.

---

## 3. Continuous-Ping Key Rotation & Full Rollback (`OwnerToKeyMapping`)

Executed via `scripts/02_zero_downtime_rotation.canton` with a dedicated background thread executing `participant2.health.ping(participant1)` continuously **while** all `add_key` and `remove_key` topology mutations ran on the main thread.

- **Result:** **`13 / 13` continuous background pings OK (`0` failed, `0` timed-out)**, `ParticipantId` preserved (`PAR::participant1::1220fb24ae7c...`).
- **Scope:** Rotates `OwnerToKeyMapping` signing keys (`Protocol` + `SequencerAuthentication`) only; root namespace key unchanged.

### Chronological Timeline (Ping Timestamps Alongside Key Add/Remove Events)
*(Merged directly from `results/rotation_output.txt`, UTC `2026-12-22`)*

| UTC Timestamp | Event Type | Detail |
|---|---|---|
| `01:16:32.968Z` | **BG Ping #1** | `OK` (`1,880 ms`) — Baseline (`2× EC-Curve25519`) |
| `01:16:33.021Z` | **State Check** | `PHASE-0-BASELINE`: `2` keys (`EC-Curve25519` Protocol + SequencerAuth) |
| `01:16:34.850Z` | **BG Ping #2** | `OK` (`1,949 ms`) — Baseline |
| `01:16:36.799Z` | **BG Ping #3** | `OK` (`1,958 ms`, ends `~01:16:38.757Z`) — **in-flight across Phase 1 `add_key`** |
| `01:16:36.865Z` | **Key Mutation** | `PHASE-1`: Generating & calling `add_key` for `ML-DSA-65` Protocol + SequencerAuth |
| `01:16:38.371Z` | **State Check** | `PHASE-1-DUAL-KEY`: `4` active keys (`2× EC-Curve25519` + `2× ML-DSA-65`) |
| `01:16:38.758Z` | **BG Ping #4** | `OK` (`1,865 ms`) — Dual-Key active |
| `01:16:40.624Z` | **BG Ping #5** | `OK` (`1,917 ms`) — Dual-Key active |
| `01:16:42.541Z` | **BG Ping #6** | `OK` (`2,566 ms`, ends `~01:16:45.107Z`) — **in-flight across Phase 2 `remove_key`** |
| `01:16:42.576Z` | **Key Mutation** | `PHASE-2`: Calling `remove_key` for legacy `EC-Curve25519` Protocol + SequencerAuth |
| `01:16:44.008Z` | **State Check** | `PHASE-2-MLDSA65-ONLY`: `2` active keys (`ML-DSA-65` Protocol + SequencerAuth only) |
| `01:16:45.108Z` | **BG Ping #7** | `OK` (`1,890 ms`) — ML-DSA-65-only active |
| `01:16:46.998Z` | **BG Ping #8** | `OK` (`1,948 ms`) — ML-DSA-65-only active |
| `01:16:48.946Z` | **BG Ping #9** | `OK` (`1,914 ms`, ends `~01:16:50.860Z`) — **in-flight across Phase 3A rollback `add_key`** |
| `01:16:49.015Z` | **Key Mutation** | `PHASE-3A-ROLLBACK`: Re-adding legacy `EC-Curve25519` Protocol + SequencerAuth |
| `01:16:50.190Z` | **State Check** | `PHASE-3A-ROLLBACK-DUAL-KEY`: `4` active keys (`2× ML-DSA-65` + `2× EC-Curve25519`) |
| `01:16:50.860Z` | **BG Ping #10** | `OK` (`1,897 ms`) — Rollback Dual-Key active |
| `01:16:52.758Z` | **BG Ping #11** | `OK` (`2,587 ms`, ends `~01:16:55.345Z`) — **in-flight across Phase 3B rollback `remove_key`** |
| `01:16:52.798Z` | **Key Mutation** | `PHASE-3B-ROLLBACK`: Calling `remove_key` for `ML-DSA-65` Protocol + SequencerAuth |
| `01:16:54.233Z` | **State Check** | `PHASE-3B-ROLLBACK-COMPLETE`: `2` active keys (`EC-Curve25519` only) |
| `01:16:55.345Z` | **BG Ping #12** | `OK` (`1,898 ms`) — Rollback complete |
| `01:16:57.243Z` | **BG Ping #13** | `OK` (`1,941 ms`) — Rollback complete |

Full transcript: `results/rotation_output.txt`.

---

## 4. Reproducible Operational Finding: Removing the Only `SequencerAuthentication` Key (`3 / 3` Reproduced)

**Finding:** On Canton `v3.8.1`, **removing a participant's only `SequencerAuthentication` key via `owner_to_key_mappings.remove_key` is accepted without warning or error, and breaks sequencer authentication.**

- **Reproducer script:** `scripts/04_seqauth_footgun_reproducer.canton` (attaches an in-process Logback `ListAppender` to `AuthenticationTokenManager` and strictly asserts on both the post-removal ping failure and the participant `FAILED_PRECONDITION` log line).
- **Reproduction rate:** **Reproduced `3 / 3` independent runs** (`run1`, `run2`, `run3`; `0` unexpected passes).
- **Captured participant `AuthenticationTokenManager` log lines (all 3 runs):**
  ```text
  run1: [2026-12-22T02:09:50.848Z] WARN com.digitalasset.canton.sequencing.authentication.grpc.AuthenticationTokenManager:participant=participant1/synchronizerAlias=Synchronizer 'da'/pool=main/connection=sequencer1-0 - Token refresh encountered error: Status{code=FAILED_PRECONDITION, description=Bad challenge request, cause=null}
  run2: [2026-12-22T02:11:08.163Z] WARN com.digitalasset.canton.sequencing.authentication.grpc.AuthenticationTokenManager:participant=participant1/synchronizerAlias=Synchronizer 'da'/pool=main/connection=sequencer1-0 - Token refresh encountered error: Status{code=FAILED_PRECONDITION, description=Bad challenge request, cause=null}
  run3: [2026-12-22T02:12:21.515Z] WARN com.digitalasset.canton.sequencing.authentication.grpc.AuthenticationTokenManager:participant=participant1/synchronizerAlias=Synchronizer 'da'/pool=main/connection=sequencer1-0 - Token refresh encountered error: Status{code=FAILED_PRECONDITION, description=Bad challenge request, cause=null}
  ```
- **Mitigation:** Always rotate both `Protocol` and `SequencerAuthentication` keys as a paired dual-key sequence (as implemented in `scripts/02_zero_downtime_rotation.canton`), and filter topology verification queries to `TopologyStoreId.Synchronizer(syncId)` to avoid stale `Authorized` store entries.

Raw transcripts: `results/seqauth_footgun_run1.txt`, `results/seqauth_footgun_run2.txt`, `results/seqauth_footgun_run3.txt`.

---

## Quickstart (Stock Canton `v3.8.1`)

Prerequisites: OpenJDK 21, `curl`, `tar`, `bash`.

```bash
chmod +x run-poc.sh scripts/03_lapi_blocker_reproducer.sh

# 1. Download stock canton-open-source-3.8.1.tar.gz into ./canton-open-source-3.8.1
./run-poc.sh setup

# 2. Run in-process JCE / Bouncy Castle 1.87 crypto primitive benchmark (1,500 interleaved ops/algo)
./run-poc.sh crypto

# 3. Run 3 alternating concurrent ping + enforced traffic-control runs (16 workers x 63 = 1,008 pings/run)
./run-poc.sh benchmark

# 4. Run continuous-ping OwnerToKeyMapping rotation + rollback test
./run-poc.sh rotation

# 5. Reproduce SequencerAuthentication removal failure (3 runs, asserting on FAILED_PRECONDITION)
./run-poc.sh footgun
```

## Verified Codebase References (`digital-asset/canton`)
- Bouncy Castle `1.87` (`bcprov-jdk18on`): `project/SharedDependencies.scala`
- `SigningKeySpec.MlDsa65` & `SigningAlgorithmSpec.MlDsa65`: `community/base/src/main/scala/com/digitalasset/canton/crypto/Signing.scala` (`experimental = true` in `v3.8.1`; promoted to `experimental = false`, `SignatureFormat.Concat` on `main` @ `b2faf055`)
- `CryptoValidator.scala` & `KmsDriverSpecsConverter.scala`: reject `ML-DSA-65` in `v3.8.0`/`v3.8.1`; wired to accept `MlDsa65` on `main` @ `b2faf055`

## License
Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE).

Maintainer: Murat Inceer
