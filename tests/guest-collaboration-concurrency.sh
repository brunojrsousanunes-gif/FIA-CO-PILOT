#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
psql_cmd="psql -h localhost -U postgres -d fia_inventory_test -v ON_ERROR_STOP=1 -At"
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
for i in 1 2 3 4 5 6; do
  evidence_id="$(printf '77000000-0000-0000-0000-%012d' "$((100+i))")"
  sha="$(printf '%063d' 0 | tr '0' 'a')$i"
  $psql_cmd -c "SET ROLE service_role; SELECT public.reserve_operation_guest_evidence_upload(repeat('f',64),'$evidence_id','application/pdf',123,'$sha');" \
    >"$tmpdir/reserve-$i.out" 2>&1 &
done
wait || true
success_count="$(grep -l '"ok": true' "$tmpdir"/reserve-*.out | wc -l | tr -d ' ')"
limit_count="$(grep -l 'GUEST_EVIDENCE_LIMIT_REACHED' "$tmpdir"/reserve-*.out | wc -l | tr -d ' ')"
if [[ "$success_count" != "5" || "$limit_count" != "1" ]]; then
  echo "Guest evidence quota race failed: success=$success_count limit=$limit_count"
  cat "$tmpdir"/reserve-*.out
  exit 1
fi
$psql_cmd -c "BEGIN; SET ROLE service_role; SELECT public.revoke_operation_guest_invitation('75000000-0000-0000-0000-000000000001'); SELECT pg_sleep(2); COMMIT;" \
  >"$tmpdir/revoke.out" 2>&1 &
revoke_pid=$!
sleep 0.5
set +e
$psql_cmd -c "SET ROLE service_role; SELECT public.record_operation_guest_event(repeat('c',64),'74000000-0000-0000-0000-000000000202','pickup.confirmed','{\"note\":\"after revoke\"}'::jsonb);" \
  >"$tmpdir/event-after-revoke.out" 2>&1
event_status=$?
set -e
wait "$revoke_pid"
if [[ "$event_status" == "0" ]] || ! grep -q 'GUEST_SESSION_INVALID_OR_EXPIRED' "$tmpdir/event-after-revoke.out"; then
  echo "Guest event was not rejected after invitation revocation."
  cat "$tmpdir/revoke.out" "$tmpdir/event-after-revoke.out"
  exit 1
fi
echo "GUEST ATOMIC QUOTA AND REVOCATION RACE: PASS"
