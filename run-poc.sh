#!/usr/bin/env bash
set -euo pipefail

# Prefer OpenJDK 21 if installed (without touching system default Java)
if [ -z "${JAVA_HOME:-}" ] && [ -d "/usr/lib/jvm/java-21-openjdk-amd64" ]; then
  export JAVA_HOME="/usr/lib/jvm/java-21-openjdk-amd64"
  export PATH="$JAVA_HOME/bin:$PATH"
fi
export JAVA_OPTS="${JAVA_OPTS:--Xmx3g}"

CANTON_VERSION="3.8.1"
CANTON_TARBALL="canton-open-source-${CANTON_VERSION}.tar.gz"
CANTON_URL="https://github.com/digital-asset/canton/releases/download/v${CANTON_VERSION}/${CANTON_TARBALL}"
CANTON_DIR="./canton-open-source-${CANTON_VERSION}"
CANTON_BIN="${CANTON_DIR}/bin/canton"

CMD="${1:-help}"

setup_canton() {
  if [ -x "$CANTON_BIN" ]; then
    echo "[SETUP] Stock Canton ${CANTON_VERSION} already present at ${CANTON_BIN}"
    return 0
  fi
  echo "[SETUP] Downloading stock Canton ${CANTON_VERSION} from ${CANTON_URL}..."
  curl -fL --progress-bar "$CANTON_URL" -o "$CANTON_TARBALL"
  echo "[SETUP] Extracting ${CANTON_TARBALL}..."
  tar -xzf "$CANTON_TARBALL"
  rm -f "$CANTON_TARBALL"
  echo "[SETUP] Done. Binary: ${CANTON_BIN}"
}

run_crypto() {
  setup_canton
  mkdir -p results
  echo ">>> Running In-Process JCE / Bouncy Castle 1.87 Crypto Primitive Benchmark (1,500 interleaved ops/algo)..."
  "$CANTON_BIN" \
    -c configs/ed25519.conf \
    --bootstrap scripts/00_crypto_primitive_bench.canton \
    --no-tty < /dev/null
}

run_single_bench() {
  local suite="$1"
  local run_id="$2"
  local cfg="configs/${suite}.conf"
  echo ">>> Running [${run_id}] ${suite} concurrent load + enforced traffic-control benchmark..."
  BENCH_SUITE="$suite" BENCH_RUN_ID="$run_id" "$CANTON_BIN" \
    -c "$cfg" \
    --bootstrap scripts/01_benchmark.canton \
    --no-tty < /dev/null
}

run_benchmark() {
  setup_canton
  mkdir -p results
  # 3 runs with alternating execution order to eliminate host/cache/thermal order bias:
  #   run1: ed25519 -> mldsa65
  #   run2: mldsa65 -> ed25519
  #   run3: ed25519 -> mldsa65
  run_single_bench ed25519 run1
  run_single_bench mldsa65 run1
  run_single_bench mldsa65 run2
  run_single_bench ed25519 run2
  run_single_bench ed25519 run3
  run_single_bench mldsa65 run3

  echo ""
  echo "==================== 3-RUN ALTERNATING SUMMARY ===================="
  for f in results/summary_ed25519_run*.txt results/summary_mldsa65_run*.txt; do
    echo "--- $f ---"
    cat "$f"
  done
  echo "==================================================================="
}

run_rotation() {
  setup_canton
  mkdir -p results
  echo ">>> Running Continuous-Ping Ed25519 <-> ML-DSA-65 Rotation + Rollback test..."
  "$CANTON_BIN" \
    -c configs/ed25519.conf \
    --bootstrap scripts/02_zero_downtime_rotation.canton \
    --no-tty < /dev/null
}

run_footgun() {
  setup_canton
  mkdir -p results
  for r in run1 run2 run3; do
    echo ">>> Running SequencerAuthentication footgun reproducer [${r}/3]..."
    FOOTGUN_RUN_ID="$r" "$CANTON_BIN" \
      -c configs/ed25519.conf \
      --bootstrap scripts/04_seqauth_footgun_reproducer.canton \
      --no-tty < /dev/null
  done
}

case "$CMD" in
  setup)
    setup_canton
    ;;
  crypto)
    run_crypto
    ;;
  benchmark)
    run_benchmark
    ;;
  rotation)
    run_rotation
    ;;
  footgun)
    run_footgun
    ;;
  all)
    run_crypto
    run_benchmark
    run_rotation
    run_footgun
    ;;
  *)
    echo "Usage: ./run-poc.sh {setup|crypto|benchmark|rotation|footgun|all}"
    echo "Optional env vars: BENCH_WORKERS=16 BENCH_PINGS_PER_WORKER=63 WARMUP_PINGS=10"
    exit 1
    ;;
esac
