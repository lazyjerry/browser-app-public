# App Store Connect API 共用函式，給 scripts/mas-signing.sh、scripts/asc-metadata.sh source。
# 呼叫前要先 cd 到專案根目錄；source 後即有 die、env_value、jwt、api，以及暫存目錄 $tmp（結束時自動刪除）。
# 環境變數（沒設時從 .env 讀）：ASC_API_KEY、ASC_API_ISSUER；.p8 放在 ~/.appstoreconnect/private_keys/AuthKey_<ID>.p8
# 要能在 macOS 內建的 bash 3.2 跑：沒有 inherit_errexit，$(...) 裡的函式失敗要自己 exit。

API="https://api.appstoreconnect.apple.com/v1"

die() { echo "錯誤：$*" >&2; exit 1; }
command -v jq >/dev/null || die "需要 jq（brew install jq）"

# .env 只補沒設的 ASC_* 變數，不覆寫環境變數。
env_value() { [[ -f .env ]] && sed -n -E "s/^$1=//p" .env | tail -n 1 | tr -d "\"'" || true; }
ASC_API_KEY="${ASC_API_KEY:-$(env_value ASC_API_KEY)}"
ASC_API_ISSUER="${ASC_API_ISSUER:-$(env_value ASC_API_ISSUER)}"
[[ -n "$ASC_API_KEY" && -n "$ASC_API_ISSUER" ]] || die "需要 ASC_API_KEY 與 ASC_API_ISSUER（環境變數或 .env）；先跑 scripts/setup-mas.sh"
KEY_FILE=""
for d in ./private_keys "$HOME/private_keys" "$HOME/.private_keys" "$HOME/.appstoreconnect/private_keys"; do
  [[ -f "$d/AuthKey_${ASC_API_KEY}.p8" ]] && { KEY_FILE="$d/AuthKey_${ASC_API_KEY}.p8"; break; }
done
[[ -n "$KEY_FILE" ]] || die "找不到 AuthKey_${ASC_API_KEY}.p8，請放到 ~/.appstoreconnect/private_keys/"

tmp="$(mktemp -d)"
chmod 700 "$tmp"
trap 'rm -rf "$tmp"' EXIT

# ── JWT（ES256）────────────────────────────────────────────────────────
b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
# pad32 把 DER 裡的 INTEGER（十六進位）整理成剛好 32 位元組：去掉補位的 00、不足時左補 0。
pad32() {
  local h="$1"
  while (( ${#h} > 64 )); do h="${h:2}"; done
  while (( ${#h} < 64 )); do h="0$h"; done
  printf '%s' "$h"
}
jwt() {
  local header payload now r s
  now="$(date +%s)"
  header="$(printf '{"alg":"ES256","kid":"%s","typ":"JWT"}' "$ASC_API_KEY" | b64url)"
  payload="$(printf '{"iss":"%s","iat":%d,"exp":%d,"aud":"appstoreconnect-v1"}' "$ASC_API_ISSUER" "$now" $((now + 900)) | b64url)"
  printf '%s.%s' "$header" "$payload" | openssl dgst -sha256 -sign "$KEY_FILE" > "$tmp/sig.der"
  # JWT 要的是 r||s 原始格式，openssl 輸出的是 DER，拆出兩個 INTEGER 再接起來。
  read -r r s < <(openssl asn1parse -inform DER -in "$tmp/sig.der" | awk -F: '/INTEGER/{printf "%s ", $NF} END{print ""}')
  printf '%s.%s.%s' "$header" "$payload" "$(printf '%s%s' "$(pad32 "$r")" "$(pad32 "$s")" | xxd -r -p | b64url)"
}

# api METHOD PATH [JSON]：回應本文寫到 stdout；非 2xx 時印出 Apple 的錯誤並回傳 1。
api() {
  local method="$1" path="$2" body="${3:-}" code
  local args=(-sS -X "$method" -H "Authorization: Bearer $(jwt)" -o "$tmp/resp.json" -w '%{http_code}')
  [[ -n "$body" ]] && args+=(-H 'Content-Type: application/json' --data "$body")
  # PATH 預設接在 /v1 後面；以 /v2/ 開頭的（例如 appAvailabilities）直接接在根網址後面。
  local url="$API$path"
  [[ "$path" == /v2/* ]] && url="${API%/v1}$path"
  code="$(curl "${args[@]}" "$url")"
  if [[ "$code" != 2* ]]; then
    echo "App Store Connect API ${method} ${path} → HTTP ${code}" >&2
    # 送審之類的錯誤，真正原因在 meta.associatedErrors 裡，一併印出。
    jq -r '.errors[]? | "  \(.status) \(.code)：\(.title)；\(.detail)",
      (.meta.associatedErrors? // {} | to_entries[] | .value[] | "    ↳ \(.code)：\(.title)；\(.detail)")' "$tmp/resp.json" >&2 2>/dev/null || cat "$tmp/resp.json" >&2
    return 1
  fi
  cat "$tmp/resp.json"
}
