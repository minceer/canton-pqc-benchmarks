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

run_benchmark() {
  setup_canton
  mkdir -p results

  echo ">>> [1/2] Running Ed25519 baseline benchmark..."
  BENCH_SUITE="ed25519" "$CANTON_BIN" \
    -c configs/ed25519.conf \
    --bootstrap scripts/01_benchmark.canton \
    --no-tty < /dev/null

  echo ">>> [2/2] Running ML-DSA-65 (FIPS 204) experimental benchmark..."
  BENCH_SUITE="mldsa65" "$CANTON_BIN" \
    -c configs/mldsa65.conf \
    --bootstrap scripts/01_benchmark.canton \
    --no-tty < /dev/null

  echo ""
  echo "==================== COMPARISON SUMMARY ===================="
  cat results/summary_ed25519.txt
  echo "------------------------------------------------------------"
  cat results/summary_mldsa65.txt
  echo "============================================================"
}

run_rotation() {
  setup_canton
  echo ">>> Running Zero-Downtime Ed25519 -> ML-DSA-65 OwnerToKeyMapping rotation..."
  "$CANTON_BIN" \
    -c configs/ed25519.conf \
    --bootstrap scripts/02_zero_downtime_rotation.canton \
    --no-tty < /dev/null
}

case "$CMD" in
  setup)
    setup_canton
    ;;
  benchmark)
    run_benchmark
    ;;
  rotation)
    run_rotation
    ;;
  all)
    run_benchmark
    run_rotation
    ;;
  *)
    echo "Usage: ./run-poc.sh {setup|benchmark|rotation|all}"
    echo "Optional env vars: BENCH_PINGS=30 WARMUP_PINGS=5"
    exit 1
    ;;
esac
