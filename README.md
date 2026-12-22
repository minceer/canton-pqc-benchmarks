# Canton `v3.8.0` PQC (ML-DSA-65) Benchmark, Zero-Downtime Key Rotation & LAPI Reproducer

**Apache-2.0** · Zero Canton fork · Runs directly against stock **`canton-open-source-3.8.0.tar.gz`**

This repository provides a reproducible harness on stock Canton `v3.8.0` (`crypto.enable-experimental = true`) to evaluate Digital Asset's experimental **ML-DSA-65 (NIST FIPS 204)** support and reproduce the exact last-mile gaps blocking external signers and self-hosted KMS drivers:

1. **Ed25519 vs. ML-DSA-65 Benchmark (`scripts/01_benchmark.canton`):** Measures warmup + timed `health.ping` latency (min, p50, p95, p99, max), TPS, key/signature specs, and synchronizer traffic state across classical `Ed25519` and post-quantum `ML-DSA-65`. Outputs CSV to `results/`.
2. **Zero-Downtime Key Rotation (`scripts/02_zero_downtime_rotation.canton`):** Rotates a running `participant1`'s `OwnerToKeyMapping` signing key from `EC-Curve25519` (`Ed25519`) -> dual-key (`EC-Curve25519` + `ML-DSA-65`) -> `ML-DSA-65`-only while continuously executing pings with **0 failed submissions**.
3. **Ledger API v2 `CryptoValidator` Blocker Reproducer (`scripts/03_lapi_blocker_reproducer.sh`):** Demonstrates that while `v3.8.0`'s `ledger/api/v2/crypto.proto` declares `SIGNING_ALGORITHM_SPEC_ML_DSA_65 = 4`, `CryptoValidator.validateSigningAlgorithmSpec` (`CryptoValidator.scala` L62–77) still rejects it with `INVALID_ARGUMENT`.

## Prerequisites (Linux VPS / macOS / WSL2)
- OpenJDK 21 (`java -version`)
- `curl`, `tar`, `bash`
- Optional for Test 3: `grpcurl` (for direct Ledger API gRPC reproducer)

## Quickstart (Stock Canton `v3.8.0`)

```bash
chmod +x run-poc.sh scripts/03_lapi_blocker_reproducer.sh

# 1. Download stock canton-open-source-3.8.0.tar.gz into ./canton-3.8.0
./run-poc.sh setup

# 2. Run Ed25519 baseline benchmark vs ML-DSA-65 benchmark (writes results/*.csv)
./run-poc.sh benchmark

# 3. Run zero-downtime Ed25519 -> ML-DSA-65 OwnerToKeyMapping rotation test
./run-poc.sh rotation

# 4. Run all benchmarks + rotation in sequence
./run-poc.sh all
```

To run with more iterations (default: `30` pings per suite, `5` warmup):
```bash
BENCH_PINGS=100 WARMUP_PINGS=10 ./run-poc.sh benchmark
```

## Verified Baseline Results (Stock Canton `v3.8.1`, OpenJDK 21, Bouncy Castle 1.87, 6 vCPU Linux)

### 1. Ed25519 vs. ML-DSA-65 Ping Benchmark (`WARMUP_PINGS=5`, `BENCH_PINGS=30`)
| Metric | `Ed25519` (`EC-Curve25519`) | `ML-DSA-65` (`FIPS 204`) | Delta |
|---|---|---|---|
| **Public Key Size (SPKI DER)** | 44 bytes | 1,974 bytes | **44.9×** |
| **Signature Size (approx.)** | 64 bytes | 3,309 bytes | **51.7×** |
| **Throughput (sequential pings)** | 0.518 pings/s (57.90s) | 0.514 pings/s (58.41s) | -0.8% |
| **Min / Avg / p50 Latency** | 1872 / 1929.3 / 1919 ms | 1893 / 1946.3 / 1916 ms | +17 ms avg (+0.9%) |
| **p95 Latency** | 1944 ms | 1986 ms | +42 ms (+2.2%) |
| **p99 / Max Latency (Tail)** | 2278 ms | 2729 ms | **+451 ms (+19.8% tail spike)** |

Raw per-iteration CSV files are stored in `results/benchmark_ed25519.csv` and `results/benchmark_mldsa65.csv`.

### 2. Zero-Downtime Protocol & SequencerAuth Key Rotation + Full Rollback (`OwnerToKeyMapping`)
Executed live on `participant1` (`PAR::participant1::1220b1f1e6f6...`) with **0 failed pings** across all 5 phases:
- **Phase 0 (Baseline):** 2× `EC-Curve25519` keys (`Protocol` + `SequencerAuthentication`) — 3/3 pings OK
- **Phase 1 (Dual-Key Coexistence):** Added 2× `ML-DSA-65` keys (`Protocol` + `SequencerAuthentication`, 4 active keys total) — 5/5 pings OK
- **Phase 2 (ML-DSA-65-Only Cutover):** Removed both legacy `EC-Curve25519` keys (2× `ML-DSA-65` remaining) — 5/5 pings OK
- **Phase 3A (Rollback Dual-Key):** Re-added legacy `EC-Curve25519` keys (4 active keys total) — 3/3 pings OK
- **Phase 3B (Rollback Complete):** Removed `ML-DSA-65` keys (back to 2× `EC-Curve25519`, `ParticipantId` preserved) — 3/3 pings OK

### Key Operational Findings (For Key Management SIG Runbooks)
1. **Protocol vs. SequencerAuthentication Footgun:** A Canton participant holds separate `Protocol` and `SequencerAuthentication` signing keys in `OwnerToKeyMapping`. Removing the legacy `SequencerAuthentication` key before adding an `ML-DSA-65` replacement immediately breaks `AuthenticationTokenManager` (`FAILED_PRECONDITION: Bad challenge request`) and stalls subsequent topology proposals. Both usages must be rotated as a paired dual-key sequence.
2. **Synchronizer vs. Authorized Store Filtering:** When verifying cutover completion via `owner_to_key_mappings.list`, operators must explicitly scope queries to `TopologyStoreId.Synchronizer(syncId)` rather than querying all stores combined.
3. **Scope Boundary (Root Namespace Key):** This script rotates `OwnerToKeyMapping` signing keys (`Protocol` + `SequencerAuthentication`) while preserving `ParticipantId`. Root namespace key rotation is a separate protocol/SIG workstream and is not modified here.

## Verified `v3.8.0` / `v3.8.1` Codebase References
- Bouncy Castle `1.87` (`bcprov-jdk18on`): `project/SharedDependencies.scala`
- `SigningKeySpec.MlDsa65` (`"ML-DSA-65"`, `experimental = true`) & `SigningAlgorithmSpec.MlDsa65` (`approximateSignatureSize = 3309`): `community/base/src/main/scala/com/digitalasset/canton/crypto/Signing.scala`
- `CryptoValidator.validateSigningAlgorithmSpec` blocker: `community/ledger/ledger-api-core/src/main/scala/com/digitalasset/canton/ledger/api/validation/CryptoValidator.scala` (L62–77)
- `kms-driver-api` v1 ML-DSA rejection: `community/base/src/main/scala/com/digitalasset/canton/crypto/kms/driver/v1/KmsDriverSpecsConverter.scala` (L57–70)

## License
Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE).

Maintainer: Murat Inceer
