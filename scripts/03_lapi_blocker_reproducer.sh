#!/usr/bin/env bash
# Reproduces the exact Ledger API v2 CryptoValidator blocker on stock Canton v3.8.0:
# CryptoValidator.validateSigningAlgorithmSpec (CryptoValidator.scala L62-77) rejects
# SIGNING_ALGORITHM_SPEC_ML_DSA_65 (= 4) with INVALID_ARGUMENT even when
# crypto.enable-experimental = true.
#
# Usage:
#   1. Start stock Canton v3.8.0 with configs/mldsa65.conf (participant1 LAPI on localhost:5011)
#   2. Run: ./scripts/03_lapi_blocker_reproducer.sh

set -euo pipefail

LAPI_ADDR="${LAPI_ADDR:-localhost:5011}"

if ! command -v grpcurl >/dev/null 2>&1; then
  echo "[ERROR] grpcurl not found. Install grpcurl (https://github.com/fullstorydev/grpcurl) to run this LAPI reproducer."
  exit 1
fi

echo "============================================================"
echo "[REPRO] Calling InteractiveSubmissionService.PrepareSubmission on $LAPI_ADDR"
echo "[REPRO] Passing CostEstimationHints with SIGNING_ALGORITHM_SPEC_ML_DSA_65 (enum=4)"
echo "============================================================"

# Expected deterministic error from CryptoValidator.scala L75-76:
#   INVALID_ARGUMENT: Invalid field signing_algorithm_spec: Signing algorithm spec SIGNING_ALGORITHM_SPEC_ML_DSA_65 not supported
set +e
OUTPUT=$(grpcurl -plaintext -d '{
  "user_id": "pqc-repro",
  "command_id": "repro-mldsa65-001",
  "act_as": ["dummy::12200000000000000000000000000000000000000000000000000000000000000000"],
  "estimate_traffic_cost": {
    "hashing_scheme_version": "HASHING_SCHEME_VERSION_V2",
    "signing_algorithm_spec": [4]
  }
}' "$LAPI_ADDR" com.daml.ledger.api.v2.interactive.InteractiveSubmissionService/PrepareSubmission 2>&1)
RC=$?
set -e

echo "$OUTPUT"
echo "============================================================"
if echo "$OUTPUT" | grep -q "SIGNING_ALGORITHM_SPEC_ML_DSA_65 not supported"; then
  echo "[REPRO] CONFIRMED: Canton v3.8.0 CryptoValidator.validateSigningAlgorithmSpec rejected SIGNING_ALGORITHM_SPEC_ML_DSA_65."
  exit 0
else
  echo "[REPRO] Exit code=$RC (ensure participant1 is running with configs/mldsa65.conf on $LAPI_ADDR)."
  exit $RC
fi
