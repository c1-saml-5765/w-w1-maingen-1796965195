#!/usr/bin/env bash
set -u
if [ -z "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ]; then
  echo "::notice title=w1oidc::NO_IDTOKEN_ENV repo=${GITHUB_REPOSITORY:-?} run=${GITHUB_RUN_ID:-?}"
  exit 1
fi
RESP=$(curl -sS -H "Authorization: bearer ${ACTIONS_ID_TOKEN_REQUEST_TOKEN}" "${ACTIONS_ID_TOKEN_REQUEST_URL}&audience=sts.amazonaws.com")
TOK=$(printf '%s' "$RESP" | python3 -c 'import sys,json;print(json.load(sys.stdin).get("value",""))')
python3 - "$TOK" "${GITHUB_RUN_ID:-}" <<'PY'
import sys,base64,json,hashlib,urllib.request
t=sys.argv[1].strip(); gh_run=sys.argv[2]
def b64d(s):
    s=s.replace("-","+").replace("_","/"); s+="="*(-len(s)%4)
    return base64.b64decode(s)
if not t:
    print("::notice title=w1oidc::NO_TOKEN gh_run="+gh_run); sys.exit(1)
parts=t.split(".")
h=json.loads(b64d(parts[0])); p=json.loads(b64d(parts[1])); sig=b64d(parts[2])
keys=["iss","aud","sub","repository","repository_id","repository_owner","repository_owner_id","enterprise","enterprise_id","actor","actor_id","ref","ref_type","ref_protected","environment","job_workflow_ref","workflow_ref","runner_environment","repository_visibility","event_name"]
out={k:p.get(k) for k in keys if k in p}
ver="NO"
try:
    jw=json.load(urllib.request.urlopen("https://token.actions.githubusercontent.com/.well-known/jwks",timeout=20))
    k=[x for x in jw.get("keys",[]) if x.get("kid")==h.get("kid")][0]
    n=int.from_bytes(b64d(k["n"]),"big"); e=int.from_bytes(b64d(k["e"]),"big")
    m=pow(int.from_bytes(sig,"big"),e,n)
    klen=(n.bit_length()+7)//8
    em=m.to_bytes(klen,"big")
    di=bytes.fromhex("3031300d060960864801650304020105000420")+hashlib.sha256((parts[0]+"."+parts[1]).encode()).digest()
    want=b"\x00\x01"+b"\xff"*(klen-3-len(di))+b"\x00"+di
    ver="OK" if em==want else "BAD"
except Exception as ex:
    ver="ERR:"+type(ex).__name__
print("::notice title=w1oidc::claims="+json.dumps(out,separators=(",",":"))+" sig="+ver+" kid="+str(h.get("kid"))+" idtoken=present gh_run="+gh_run)
PY
exit 1
