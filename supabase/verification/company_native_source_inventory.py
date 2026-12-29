#!/usr/bin/env python3
"""Read-only repo fingerprint gate: no Supabase or network; call from repository root."""
import hashlib
import json
import pathlib
import re

root = pathlib.Path(__file__).resolve().parents[2]
manifest = json.loads((root / "docs/security/tuktuk-company-native-source-inventory.json").read_text())
def blobsha(data: bytes) -> str:
    return hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()

for item in manifest["files"]:
    p = root / item["path"]
    raw = p.read_bytes()
    if blobsha(raw) != item["blob_sha"]:
        raise AssertionError(f"Native source drift: {item['path']}. Re-audit before any activation.")
    txt = raw.decode("utf-8").lower()
    for anchor in item["anchors"]:
        assert anchor.lower() in txt, (item["path"], anchor)
    declarations = sorted(set(re.findall(r"create\s+(?:or replace\s+)?function\s+((?:public|app_private)\.[a-z0-9_]+)", txt)))
    assert declarations == sorted(item["functions_declared"]), item["path"]

native=(root / "supabase/migrations/20261114215438_marketplace_wallet_credit_engine_staged.sql").read_text()
adapter=(root / "docs/security/tuktuk-wallet-credit-adapter-candidate.sql").read_text()
compare = ["public.accept_job","app_private.finish_marketplace_job_core","public.admin_resolve_marketplace_incident",
           "public.list_my_marketplace_available_jobs","app_private.marketplace_driver_can_receive_job"]
for name in compare:
    regex = re.compile(r"CREATE OR REPLACE FUNCTION " + re.escape(name) + r"\([\s\S]*?\$function\$\s*;", re.I)
    a, b = regex.search(native), regex.search(adapter)
    assert a and b and a.group(0) == b.group(0), (name, "native wallet fixture definition drift")
assert "CHECK(billing_mode IN ('trial_free','platform_free','wallet_commission'))" in native
assert "INVALID_BILLING_MODE" in native
assert "company_net_paid" not in native
candidate=(root / "docs/security/tuktuk-company-native-dispatch-candidate.sql").read_text()
assert "create function public." not in candidate.lower()
assert "revoke all on function" in candidate.lower()
assert not re.search(r"(?:insert into|update|delete from)\s+public\.(?:jobs|job_assignments|wallet_transactions|commission_reservations)",candidate,re.I)
assert "company_net_paid" in candidate
print(f"PASS: {len(manifest['files'])} reviewed main blobs unchanged; {len(compare)} wallet fixture function bodies match the exact historical main migration; no public or native write API in candidate.")
