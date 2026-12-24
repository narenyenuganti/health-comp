#!/usr/bin/env bash

set -euo pipefail

usage() {
  echo "usage: $0 [--root <git-repository>]" >&2
}

repository_root=""
if [[ $# -eq 0 ]]; then
  repository_root="$(git rev-parse --show-toplevel)"
elif [[ $# -eq 2 && "$1" == "--root" ]]; then
  repository_root="$(git -C "$2" rev-parse --show-toplevel)"
else
  usage
  exit 2
fi

cd "$repository_root"
export LC_ALL=C

finding_count=0
report_finding() {
  local label="$1"
  local path="$2"
  echo "$label: $path" >&2
  finding_count=$((finding_count + 1))
}

restore_case_sensitive_matching=0
if ! shopt -q nocasematch; then
  shopt -s nocasematch
  restore_case_sensitive_matching=1
fi

while IFS= read -r -d '' tracked_path; do
  case "$tracked_path" in
    .env | */.env | .env.* | */.env.* | .dev.vars | */.dev.vars | \
      *.p8 | *.p12 | *.pfx | *.mobileprovision | *.local.xcconfig | \
      .pgpass | */.pgpass | credentials.json | */credentials.json)
      report_finding tracked-sensitive-file "$tracked_path"
      ;;
  esac
done < <(git ls-files -z)

if [[ "$restore_case_sensitive_matching" -eq 1 ]]; then
  shopt -u nocasematch
fi

normalized_staged_blob() {
  local tracked_path="$1"

  git show ":$tracked_path" |
    tr -d '\000' |
    sed $'1s/^\xEF\xBB\xBF//;1s/^\xFF\xFE//;1s/^\xFE\xFF//'
}

secret_labels=()
secret_patterns=()
secret() {
  secret_labels+=("$1")
  secret_patterns+=("$2")
}

secret private-key \
  '^[[:space:]]*-----BEGIN ([A-Z0-9]+ )*PRIVATE KEY-----[[:space:]]*$'
secret private-key \
  '-----BEGIN ([A-Z0-9]+ )*PRIVATE KEY-----\\n[A-Za-z0-9+/]'
secret aws-access-key '(AKIA|ASIA)[0-9A-Z]{16}'
secret github-token \
  '(gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{20,})'
secret supabase-access-token 'sbp_[A-Za-z0-9]{20,}'
secret supabase-secret 'sb_secret_[A-Za-z0-9_-]{20,}'
secret resend-key '(^|[^A-Za-z0-9_])re_[A-Za-z0-9]{6,12}_[A-Za-z0-9]{16,}'
secret stripe-secret 'sk_(live|test)_[A-Za-z0-9]{20,}'
secret literal-jwt \
  'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}'
secret database-password-assignment \
  '^[[:space:]]*(export[[:space:]]+)?(SUPABASE_DB_PASSWORD|PGPASSWORD)[[:space:]]*=[[:space:]]*[^[:space:]#]'
secret database-password-uri \
  'postgres(ql)?://[^[:space:]]*[?&]password=[^[:space:]&#]+'

database_uri_pattern='postgres(ql)?://[^[:space:]:]+:[^[:space:]@]+@[^[:space:]]+'
any_pattern="$database_uri_pattern"
for pattern in "${secret_patterns[@]}"; do
  any_pattern+="|$pattern"
done

scan_database_uris() {
  local tracked_path="$1"
  local lines="$2"
  local database_uri

  while IFS= read -r database_uri; do
    case "$database_uri" in
      "" | \
        postgres://*:*@127.0.0.1:*/* | \
        postgres://*:*@localhost:*/* | \
        postgresql://*:*@127.0.0.1:*/* | \
        postgresql://*:*@localhost:*/*)
        ;;
      *)
        report_finding database-password-uri "$tracked_path"
        return
        ;;
    esac
  done < <(grep -aEo -- "$database_uri_pattern" <<<"$lines" || true)
}

while IFS= read -r -d '' tracked_path; do
  suspicious_lines="$(
    normalized_staged_blob "$tracked_path" | grep -aE -- "$any_pattern" || true
  )"
  if [[ -n "$suspicious_lines" ]]; then
    for index in "${!secret_patterns[@]}"; do
      if grep -aqE -- "${secret_patterns[$index]}" <<<"$suspicious_lines"; then
        report_finding "${secret_labels[$index]}" "$tracked_path"
      fi
    done
    scan_database_uris "$tracked_path" "$suspicious_lines"
  fi
  case "$tracked_path" in
    Configuration/*.xcconfig)
      if normalized_staged_blob "$tracked_path" |
        grep -Eq \
          '^[[:space:]]*(SUPABASE_URL|SUPABASE_PUBLISHABLE_KEY)[[:space:]]*=[[:space:]]*[^[:space:]#]'; then
        report_finding debug-supabase-configuration "$tracked_path"
      fi
      ;;
  esac
done < <(git ls-files -z)

if [[ "$finding_count" -ne 0 ]]; then
  echo "Tracked secret/configuration scan failed with $finding_count finding(s)." >&2
  exit 1
fi

echo "No tracked secrets or Debug credentials detected."
