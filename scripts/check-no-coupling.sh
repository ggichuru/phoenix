#!/usr/bin/env bash
# Fails if any Mkulyma/spark-specific identity leaks into the shippable product tree.
set -euo pipefail
cd "$(dirname "$0")/.."

# Forbidden literals. tag:dgx included — the product must use $TS_TAG (default tag:phoenix).
PATTERNS=(
  'spark-5804' 'tail4e3a73' '100\.113\.57\.52' 'mkulyma@' '/home/ulap01'
  '\bulap01\b' 'dgx-spark-alerts' 'dgx-spark-critical' 'dgx-spark-services'
  'discord\.com/api/webhooks' 'tag:dgx' 'r\.jina\.ai'
)

fail=0
for pat in "${PATTERNS[@]}"; do
  # -I skip binary; exclude the gate script itself and .git
  if hits=$(grep -RInE "$pat" . \
        --exclude-dir=.git --exclude='check-no-coupling.sh' 2>/dev/null); then
    echo "COUPLING LEAK for /$pat/:"
    echo "$hits"
    fail=1
  fi
done

if [ "$fail" -ne 0 ]; then
  echo "FAIL: forbidden identity strings present." >&2
  exit 1
fi
echo "OK: no coupling leaks."
