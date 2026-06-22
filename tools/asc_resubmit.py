#!/usr/bin/env python3
"""新ビルドの処理完了を待ち、審査中/却下のサブミッションを片付けてから
新ビルドを紐付けて再提出する。

使い方:
  ASC_ISSUER=... ASC_KEY_ID=... ASC_P8=... python3 tools/asc_resubmit.py <APP_ID> <BUILD_VERSION>
"""
import json, os, ssl, sys, time, urllib.request, urllib.error
import certifi, jwt

BASE = "https://api.appstoreconnect.apple.com"
CTX = ssl.create_default_context(cafile=certifi.where())

def tok():
    n = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER"], "iat": n, "exp": n+1200,
                       "aud": "appstoreconnect-v1"}, open(os.environ["ASC_P8"]).read(),
                      algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})

def api(m, p, b=None):
    r = urllib.request.Request(BASE+p, data=json.dumps(b).encode() if b else None, method=m)
    r.add_header("Authorization", "Bearer "+tok()); r.add_header("Content-Type", "application/json")
    try:
        x = urllib.request.urlopen(r, context=CTX); raw = x.read()
        return x.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or "{}")

def main():
    app, bv = sys.argv[1], sys.argv[2]
    timeout_min = int(sys.argv[3]) if len(sys.argv) > 3 else 30

    # 1. ビルドが VALID になるまで待つ
    deadline = time.time() + timeout_min*60
    build_id = None
    while time.time() < deadline:
        s, d = api("GET", f"/v1/builds?filter[app]={app}&filter[version]={bv}&sort=-uploadedDate&limit=1")
        items = d.get("data", [])
        if items:
            st = items[0]["attributes"]["processingState"]
            print(f"[{time.strftime('%H:%M:%S')}] build {bv}: {st}", flush=True)
            if st == "VALID":
                build_id = items[0]["id"]; break
            if st in ("FAILED", "INVALID"):
                print("❌ ビルド処理失敗"); sys.exit(1)
        else:
            print(f"[{time.strftime('%H:%M:%S')}] ビルド未出現", flush=True)
        time.sleep(45)
    if not build_id:
        print("❌ タイムアウト"); sys.exit(1)

    # 2. 進行中/却下のサブミッションを片付ける
    s, d = api("GET", f"/v1/reviewSubmissions?filter[app]={app}&limit=20")
    for sb in d.get("data", []):
        st = sb["attributes"].get("state")
        if st in ("READY_FOR_REVIEW",):
            api("DELETE", f"/v1/reviewSubmissions/{sb['id']}")
            print("下書きサブミッション削除", sb["id"])
        elif st in ("WAITING_FOR_REVIEW", "IN_REVIEW"):
            r = api("PATCH", f"/v1/reviewSubmissions/{sb['id']}",
                    {"data": {"type": "reviewSubmissions", "id": sb["id"], "attributes": {"canceled": True}}})
            print(f"審査中サブミッションをキャンセル {sb['id']}: {r[0]}")

    # 3. 編集可能なバージョンを取得して新ビルドを紐付け
    s, d = api("GET", f"/v1/apps/{app}/appStoreVersions?limit=10")
    vid = None
    for v in d.get("data", []):
        st = v["attributes"].get("appStoreState", "")
        if st not in ("READY_FOR_SALE", "REMOVED_FROM_SALE", "DEVELOPER_REMOVED_FROM_SALE"):
            vid = v["id"]; print("対象バージョン", vid, st); break
    if not vid:
        vid = d["data"][0]["id"]; print("対象バージョン(既定)", vid)
    s, d = api("PATCH", f"/v1/appStoreVersions/{vid}/relationships/build",
               {"data": {"type": "builds", "id": build_id}})
    print("ビルド紐付け:", "OK" if s in (200, 204) else f"{s} {json.dumps(d, ensure_ascii=False)[:300]}")

    # 4. 再提出
    s, d = api("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions",
              "attributes": {"platform": "IOS"}, "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})
    if s not in (200, 201):
        print("サブミッション作成失敗", s, json.dumps(d, ensure_ascii=False)[:300]); sys.exit(1)
    sub = d["data"]["id"]
    s, d = api("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems",
              "relationships": {"reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub}},
                                "appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})
    if s not in (200, 201):
        print("アイテム追加失敗:")
        for e in d.get("errors", []):
            for k, v in e.get("meta", {}).get("associatedErrors", {}).items():
                for er in v: print("  -", er.get("detail"))
            if not e.get("meta", {}).get("associatedErrors"): print("  -", e.get("detail"))
        sys.exit(1)
    s, d = api("PATCH", f"/v1/reviewSubmissions/{sub}",
               {"data": {"type": "reviewSubmissions", "id": sub, "attributes": {"submitted": True}}})
    print("🎉 再提出:", d["data"]["attributes"].get("state") if s == 200
          else f"失敗 {s} {json.dumps(d, ensure_ascii=False)[:400]}")

if __name__ == "__main__":
    main()
