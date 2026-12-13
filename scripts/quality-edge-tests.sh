#!/usr/bin/env bash
# Runs every Edge Function Deno test file from the private source (cwd = the
# source root) WITHOUT echoing test output: this repository is public. Prints
# one line per failing FILE and the totals. VERBOSE=1 prints the full logs.
# Restore type checks one suite at a time while running the rest for behavior.
# Usage: quality-edge-tests.sh   (env: DENO=path to the deno binary)
set -uo pipefail
DENO="${DENO:-deno}"
cd supabase/functions || exit 2
read -r -a flags <<< "${DENO_TEST_FLAGS:-}"
pass=0; fail=0; failed=()
while IFS= read -r f; do
  log="$(mktemp)"
  check=(--no-check)
  if [[ "$f" == ./notifications-push-dispatch/webPush.test.ts ]]; then check=(); fi
  if "$DENO" test "${check[@]}" "${flags[@]}" --allow-env --allow-net=127.0.0.1 --allow-read "$f" >"$log" 2>&1; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1)); failed+=("$f")
    if [ "${VERBOSE:-}" = 1 ]; then cat "$log"; fi
  fi
  rm -f "$log"
done < <(find . -name '*.test.ts' | sort)
if (( pass + fail == 0 )); then
  echo "::error::No Edge Function tests discovered"
  exit 2
fi
if [ "$fail" -eq 0 ]; then
  echo "PASS  edge function tests: $pass files"
  exit 0
fi
echo "FAIL  edge function tests: $pass passed, $fail failed"
for f in "${failed[@]}"; do echo "::error title=Edge Function test file failed::$f"; done
echo "(details withheld: this log is public. Re-run with verbose=true if you accept that.)"
exit 1
