#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMPDIR_WORK="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_WORK"' EXIT

STRICT_DOCKER=0
if [[ "${CI:-}" == "true" || "${1:-}" == "--strict" ]]; then
  STRICT_DOCKER=1
fi

FAILURES=0
WARNINGS=0

pass() { printf '  [OK]   %s\n' "$1"; }
warn() { printf '  [WARN] %s\n' "$1"; WARNINGS=$((WARNINGS + 1)); }
fail() { printf '  [FAIL] %s\n' "$1"; FAILURES=$((FAILURES + 1)); }
section() { printf '\n==> %s\n' "$1"; }

# ------------------------------------------------------------------------------
# 0. Elenco file da validare (rispetta .gitignore nei repo Git, fallback os.walk)
# ------------------------------------------------------------------------------
FILES_LIST="$TMPDIR_WORK/files.nul"
python3 - "$REPO_ROOT" "$FILES_LIST" <<'PY'
import os
import subprocess
import sys

root, out_path = sys.argv[1], sys.argv[2]
rels = []

use_git = False
try:
    chk = subprocess.run(
        ["git", "-C", root, "rev-parse", "--is-inside-work-tree"],
        capture_output=True,
        text=True,
    )
    use_git = (chk.returncode == 0 and chk.stdout.strip() == "true")
except FileNotFoundError:
    use_git = False

if use_git:
    res = subprocess.run(
        ["git", "-C", root, "ls-files", "-z", "-co", "--exclude-standard"],
        capture_output=True,
        check=True,
    )
    seen = set()
    for raw_rel in res.stdout.split(b"\x00"):
        if not raw_rel:
            continue
        rel = raw_rel.decode("utf-8", errors="surrogateescape")
        if rel in seen:
            continue
        seen.add(rel)
        if os.path.isfile(os.path.join(root, rel)):
            rels.append(rel)
else:
    for dp, dn, fn in os.walk(root):
        dn[:] = sorted(d for d in dn if d != ".git")
        for name in sorted(fn):
            full = os.path.join(dp, name)
            if os.path.isfile(full):
                rels.append(os.path.relpath(full, root))

rels.sort()
with open(out_path, "wb") as fh:
    for rel in rels:
        fh.write(rel.encode("utf-8", errors="surrogateescape") + b"\x00")
PY

# ------------------------------------------------------------------------------
# 1. YAML syntax, duplicate keys, Compose hygiene, trailing newline / LF check
# ------------------------------------------------------------------------------
section "1. YAML, Compose hygiene, trailing newline & LF"
if python3 - "$REPO_ROOT" "$FILES_LIST" <<'PY'
import os
import sys
import yaml

root, files_list = sys.argv[1], sys.argv[2]
rels = [
    b.decode("utf-8", errors="surrogateescape")
    for b in open(files_list, "rb").read().split(b"\x00")
    if b
]
errors = []

class UniqueKeyLoader(yaml.SafeLoader):
    pass

def _construct_mapping(loader, node, deep=False):
    mapping = {}
    for key_node, value_node in node.value:
        key = loader.construct_object(key_node, deep=deep)
        if key in mapping:
            raise ValueError(f"chiave duplicata: {key!r}")
        mapping[key] = loader.construct_object(value_node, deep=deep)
    return mapping

UniqueKeyLoader.add_constructor(
    yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, _construct_mapping
)

yaml_count = 0
text_count = 0
text_exts = {
    ".yml", ".yaml", ".md", ".sh", ".service", ".timer", ".conf",
    ".link", ".network", ".example", ".txt", ".json", ".toml", ".ini",
}
text_names = {".gitignore", ".editorconfig", "Makefile"}

for rel in rels:
    path = os.path.join(root, rel)
    name = os.path.basename(rel)
    raw = open(path, "rb").read()

    _, ext = os.path.splitext(name)
    is_text = (ext.lower() in text_exts) or (name in text_names)
    if is_text and b"\x00" not in raw:
        text_count += 1
        if b"\r\n" in raw:
            errors.append(f"{rel}: line ending CRLF rilevato (atteso LF)")
        if raw and not raw.endswith(b"\n"):
            errors.append(f"{rel}: newline finale mancante")

    if ext.lower() in {".yml", ".yaml"}:
        yaml_count += 1
        try:
            data = yaml.load(raw.decode("utf-8"), Loader=UniqueKeyLoader)
        except Exception as exc:
            errors.append(f"{rel}: YAML non valido ({exc})")
            continue

        if name == "docker-compose.yml":
            if not isinstance(data, dict):
                errors.append(f"{rel}: root YAML non è un mapping")
                continue
            if "version" in data:
                errors.append(f"{rel}: chiave deprecata 'version:' presente")
            if not data.get("services"):
                errors.append(f"{rel}: sezione 'services:' mancante o vuota")

if errors:
    for err in errors:
        print(f"  [FAIL] {err}")
    sys.exit(1)

print(f"  [OK]   {yaml_count} file YAML validi (0 chiavi duplicate, 0 'version:' deprecati)")
print(f"  [OK]   {text_count} file di testo con LF e newline finale")
PY
then
  :
else
  FAILURES=$((FAILURES + 1))
fi

# ------------------------------------------------------------------------------
# 2. Docker Compose schema validation (`docker compose config -q`)
# ------------------------------------------------------------------------------
section "2. Validazione schema Docker Compose"
if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
  if python3 - "$REPO_ROOT" "$FILES_LIST" "$TMPDIR_WORK" <<'PY'
import os
import shutil
import subprocess
import sys
import yaml

root, files_list, tmpdir = sys.argv[1], sys.argv[2], sys.argv[3]
rels = [
    b.decode("utf-8", errors="surrogateescape")
    for b in open(files_list, "rb").read().split(b"\x00")
    if b
]
compose_files = [
    os.path.join(root, rel)
    for rel in rels
    if os.path.basename(rel) == "docker-compose.yml"
]

errors = []
for idx, cf in enumerate(compose_files):
    rel = os.path.relpath(cf, root)
    cdir = os.path.dirname(cf)
    env_example = os.path.join(cdir, ".env.example")

    work = os.path.join(tmpdir, f"compose_{idx}")
    os.makedirs(work, exist_ok=True)
    stub_env = os.path.join(work, "stub.env")
    open(stub_env, "w", encoding="utf-8").close()

    with open(cf, "r", encoding="utf-8") as fh:
        data = yaml.safe_load(fh)

    has_env_file = False
    if isinstance(data, dict) and isinstance(data.get("services"), dict):
        for sdef in data["services"].values():
            if not isinstance(sdef, dict) or "env_file" not in sdef:
                continue
            has_env_file = True
            ef = sdef["env_file"]
            entries = ef if isinstance(ef, list) else [ef]
            new_entries = []
            for item in entries:
                if isinstance(item, str):
                    if item == ".env" and os.path.isfile(env_example):
                        shutil.copyfile(env_example, os.path.join(work, ".env"))
                        new_entries.append(".env")
                    elif os.path.isabs(item) and not os.path.isfile(item):
                        new_entries.append(stub_env)
                    elif not os.path.isabs(item) and not os.path.isfile(os.path.join(work, item)):
                        new_entries.append(stub_env)
                    else:
                        new_entries.append(item)
                elif isinstance(item, dict) and "path" in item:
                    p = item["path"]
                    new_item = dict(item)
                    if p == ".env" and os.path.isfile(env_example):
                        shutil.copyfile(env_example, os.path.join(work, ".env"))
                        new_item["path"] = ".env"
                    elif not os.path.isfile(p):
                        new_item["path"] = stub_env
                    new_entries.append(new_item)
                else:
                    new_entries.append(item)
            sdef["env_file"] = new_entries if isinstance(ef, list) else new_entries[0]

    target_compose = cf
    if has_env_file:
        target_compose = os.path.join(work, "docker-compose.yml")
        with open(target_compose, "w", encoding="utf-8") as out:
            yaml.safe_dump(data, out, sort_keys=False)

    cmd = ["docker", "compose"]
    if os.path.isfile(env_example):
        cmd += ["--env-file", env_example]
    cmd += ["-f", target_compose, "config", "-q"]

    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        msg = (res.stderr or res.stdout).strip().splitlines()
        detail = msg[0] if msg else f"exit code {res.returncode}"
        errors.append(f"{rel}: {detail}")
    else:
        print(f"  [OK]   {rel}")

if errors:
    for err in errors:
        print(f"  [FAIL] {err}")
    sys.exit(1)
PY
  then
    :
  else
    FAILURES=$((FAILURES + 1))
  fi
else
  if [[ "$STRICT_DOCKER" -eq 1 ]]; then
    fail "docker compose non disponibile (richiesto in CI / --strict)"
  else
    warn "docker compose non disponibile in locale: controllo schema saltato"
  fi
fi

# ------------------------------------------------------------------------------
# 3. Parità variabili ${VAR} nei compose vs .env.example (ignora commenti YAML)
# ------------------------------------------------------------------------------
section "3. Parità variabili \${VAR} vs .env.example"
if python3 - "$REPO_ROOT" "$FILES_LIST" <<'PY'
import os
import re
import sys
import yaml

root, files_list = sys.argv[1], sys.argv[2]
rels = [
    b.decode("utf-8", errors="surrogateescape")
    for b in open(files_list, "rb").read().split(b"\x00")
    if b
]
# Ignora $$ (escaped dollar in Compose), cattura ${VAR} / ${VAR:-default} / ${VAR:?msg}
var_re = re.compile(r"(?<!\$)\$\{([A-Za-z_][A-Za-z0-9_]*)(?:[:?+-][^}]*)?\}")

def collect_strings(node, out):
    if isinstance(node, str):
        out.append(node)
    elif isinstance(node, dict):
        for k, v in node.items():
            collect_strings(k, out)
            collect_strings(v, out)
    elif isinstance(node, list):
        for item in node:
            collect_strings(item, out)

errors = []
checked = 0
for rel in rels:
    if os.path.basename(rel) != "docker-compose.yml":
        continue
    cf = os.path.join(root, rel)
    cdir = os.path.dirname(cf)
    with open(cf, "r", encoding="utf-8") as fh:
        data = yaml.safe_load(fh)
    strings = []
    collect_strings(data, strings)
    used = sorted({m for s in strings for m in var_re.findall(s)})
    if not used:
        continue
    checked += 1
    env_ex = os.path.join(cdir, ".env.example")
    if not os.path.isfile(env_ex):
        errors.append(f"{rel}: usa {used} ma manca .env.example")
        continue
    defined = set()
    for line in open(env_ex, "r", encoding="utf-8"):
        s = line.strip()
        if s and not s.startswith("#") and "=" in s:
            defined.add(s.split("=", 1)[0].strip())
    missing = sorted(set(used) - defined)
    if missing:
        errors.append(f"{rel}: variabili mancanti in .env.example: {missing}")
    else:
        print(f"  [OK]   {rel} ({len(used)} variabili coperte da .env.example)")

if errors:
    for err in errors:
        print(f"  [FAIL] {err}")
    sys.exit(1)
if checked == 0:
    print("  [OK]   nessun compose con interpolazione ${VAR}")
PY
then
  :
else
  FAILURES=$((FAILURES + 1))
fi

# ------------------------------------------------------------------------------
# 4. Unità systemd, drop-in networkd/link e Netplan
# ------------------------------------------------------------------------------
section "4. Unità systemd, networkd/link & Netplan"

# 4a. systemd-analyze verify
if command -v systemd-analyze >/dev/null 2>&1; then
  UNIT_DIR="$TMPDIR_WORK/systemd"
  mkdir -p "$UNIT_DIR"
  UNIT_FILES=()
  while IFS= read -r -d '' rel; do
    case "$rel" in
      *.service|*.timer)
        cp "$REPO_ROOT/$rel" "$UNIT_DIR/$(basename "$rel")"
        UNIT_FILES+=("$UNIT_DIR/$(basename "$rel")")
        ;;
    esac
  done < "$FILES_LIST"

  if [[ "${#UNIT_FILES[@]}" -gt 0 ]]; then
    set +e
    VERIFY_OUT="$(LC_ALL=C systemd-analyze verify --man=no "${UNIT_FILES[@]}" 2>&1)"
    VERIFY_RC=$?
    set -e

    REAL_ERRORS="$(printf '%s\n' "$VERIFY_OUT" | grep -Ev '^[[:space:]]*$|^[^:]+: Command /.* is not executable: No such file or directory$' || true)"
    MISSING_BIN="$(printf '%s\n' "$VERIFY_OUT" | grep -E '^[^:]+: Command /.* is not executable: No such file or directory$' || true)"

    if [[ -n "$REAL_ERRORS" ]]; then
      while IFS= read -r line; do
        fail "systemd-analyze: $line"
      done <<< "$REAL_ERRORS"
    elif [[ "$VERIFY_RC" -ne 0 && -z "$MISSING_BIN" ]]; then
      fail "systemd-analyze verify terminato con codice $VERIFY_RC"
    else
      pass "systemd-analyze verify OK su ${#UNIT_FILES[@]} unità"
      if [[ -n "$MISSING_BIN" ]]; then
        while IFS= read -r line; do
          printf '  [INFO] %s (eseguibile presente solo sull'\''host target)\n' "$line"
        done <<< "$MISSING_BIN"
      fi
    fi
  fi
else
  warn "systemd-analyze non disponibile: verifica unità systemd saltata"
fi

# 4b. Controllo statico drop-in networkd/link (.conf, .network, .link)
NET_CHECK_RC=0
NET_CHECK_OUT="$(python3 - "$REPO_ROOT" "$FILES_LIST" <<'PY'
import configparser
import os
import sys

root, files_list = sys.argv[1], sys.argv[2]
rels = [
    b.decode("utf-8", errors="surrogateescape")
    for b in open(files_list, "rb").read().split(b"\x00")
    if b
]
fails = []
warns = []
checked = 0

for rel in rels:
    path = os.path.join(root, rel)
    name = os.path.basename(rel)
    parent = os.path.basename(os.path.dirname(path))
    is_net_dropin = parent.endswith(".network.d") and name.endswith(".conf")
    is_link_dropin = parent.endswith(".link.d") and name.endswith(".conf")
    is_net_file = name.endswith(".network")
    is_link_file = name.endswith(".link")
    if not (is_net_dropin or is_link_dropin or is_net_file or is_link_file):
        continue
    checked += 1
    cp = configparser.ConfigParser(interpolation=None)
    try:
        cp.read(path, encoding="utf-8")
    except Exception as exc:
        fails.append(f"{rel}: sintassi INI non valida ({exc})")
        continue
    if not cp.sections():
        fails.append(f"{rel}: nessuna sezione INI trovata")
        continue
    for sec in cp.sections():
        keys_lower = {k.lower() for k in cp[sec].keys()}
        if "wakeonlan" in keys_lower and (sec == "Network" or is_net_dropin or is_net_file):
            warns.append(
                f"{rel}: WakeOnLan= in [{sec}]/{parent} è ignorato da systemd-networkd "
                f"(appartiene a [Link] in un file/drop-in .link; mantenuto come WARN per fedeltà alla produzione)"
            )

for w in warns:
    print(f"WARN|{w}")
for f in fails:
    print(f"FAIL|{f}")
if not fails and not warns and checked > 0:
    print(f"OK|{checked} file networkd/link validi")
sys.exit(1 if fails else 0)
PY
)" || NET_CHECK_RC=$?

while IFS= read -r line; do
  [[ -z "$line" ]] && continue
  kind="${line%%|*}"
  msg="${line#*|}"
  case "$kind" in
    OK)   pass "$msg" ;;
    WARN) warn "$msg" ;;
    FAIL) fail "$msg" ;;
  esac
done <<< "$NET_CHECK_OUT"
if [[ "$NET_CHECK_RC" -ne 0 && "$NET_CHECK_OUT" != *"FAIL|"* ]]; then
  fail "controllo statico networkd/link fallito"
fi

# 4c. Netplan generate
if command -v netplan >/dev/null 2>&1; then
  NETPLAN_FILES=()
  while IFS= read -r f; do
    [[ -n "$f" ]] && NETPLAN_FILES+=("$f")
  done < <(python3 - "$REPO_ROOT" "$FILES_LIST" <<'PY'
import os, sys, yaml
root, files_list = sys.argv[1], sys.argv[2]
rels = [
    b.decode("utf-8", errors="surrogateescape")
    for b in open(files_list, "rb").read().split(b"\x00")
    if b
]
for rel in rels:
    name = os.path.basename(rel)
    if name.endswith((".yml", ".yaml")) and name != "docker-compose.yml":
        p = os.path.join(root, rel)
        try:
            d = yaml.safe_load(open(p, "r", encoding="utf-8"))
        except Exception:
            continue
        if isinstance(d, dict) and "network" in d and isinstance(d["network"], dict):
            print(p)
PY
)
  if [[ "${#NETPLAN_FILES[@]}" -gt 0 ]]; then
    NP_ROOT="$TMPDIR_WORK/netplan"
    mkdir -p "$NP_ROOT/etc/netplan"
    for nf in "${NETPLAN_FILES[@]}"; do
      cp "$nf" "$NP_ROOT/etc/netplan/$(basename "$nf")"
      chmod 600 "$NP_ROOT/etc/netplan/$(basename "$nf")"
    done
    set +e
    NP_OUT="$(netplan generate --root-dir "$NP_ROOT" 2>&1)"
    NP_RC=$?
    set -e
    if [[ "$NP_RC" -eq 0 && -d "$NP_ROOT/run/systemd/network" ]]; then
      pass "netplan generate OK su ${#NETPLAN_FILES[@]} configurazione/i"
    else
      fail "netplan generate fallito (rc=$NP_RC): $(printf '%s' "$NP_OUT" | head -n 2 | tr '\n' ' ')"
    fi
  fi
else
  warn "netplan non disponibile: verifica netplan generate saltata"
fi

# ------------------------------------------------------------------------------
# 5. Link interni Markdown e verifica #anchor GitHub-style
# ------------------------------------------------------------------------------
section "5. Link interni Markdown e anchor"
if python3 - "$REPO_ROOT" "$FILES_LIST" <<'PY'
import os
import re
import sys
import unicodedata
from urllib.parse import unquote

root, files_list = sys.argv[1], sys.argv[2]
rels = [
    b.decode("utf-8", errors="surrogateescape")
    for b in open(files_list, "rb").read().split(b"\x00")
    if b
]
md_rels = [r for r in rels if r.endswith(".md")]

link_re = re.compile(r"!?\[[^\]]*\]\(([^)\n]+)\)")
inline_code_re = re.compile(r"`[^`\n]*`")
heading_re = re.compile(r"^\s{0,3}#{1,6}\s+(.*?)\s*#*\s*$")
html_id_re = re.compile(r'<a\s+[^>]*(?:id|name)=["\']([^"\']+)["\']', re.IGNORECASE)

def strip_md_inline(text):
    text = re.sub(r"!\[([^\]]*)\]\([^)]*\)", r"\1", text)
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text)
    text = re.sub(r"`([^`]*)`", r"\1", text)
    text = re.sub(r"<[^>]+>", "", text)
    text = re.sub(r"(\*\*|__|\*|_|~~)", "", text)
    return text.strip()

def github_slug(heading_text):
    cleaned = strip_md_inline(heading_text).lower()
    out = []
    for ch in cleaned:
        if ch == " ":
            out.append("-")
        elif ch in ("-", "_"):
            out.append(ch)
        else:
            cat = unicodedata.category(ch)
            if cat and cat[0] in ("L", "N", "M"):
                out.append(ch)
    return "".join(out)

def collect_anchors(md_path):
    anchors = set()
    counts = {}
    in_fence = False
    fence_char = ""
    with open(md_path, "r", encoding="utf-8") as fh:
        for line in fh:
            stripped = line.lstrip()
            if stripped.startswith("```") or stripped.startswith("~~~"):
                ch = stripped[0]
                if not in_fence:
                    in_fence = True
                    fence_char = ch
                elif ch == fence_char:
                    in_fence = False
                continue
            if in_fence:
                continue
            for m in html_id_re.finditer(line):
                anchors.add(m.group(1).strip().lower())
            hm = heading_re.match(line)
            if hm:
                base = github_slug(hm.group(1))
                if not base:
                    continue
                if base in counts:
                    counts[base] += 1
                    anchors.add(f"{base}-{counts[base]}")
                else:
                    counts[base] = 0
                    anchors.add(base)
    return anchors

anchor_index = {
    os.path.normpath(os.path.join(root, rel)): collect_anchors(os.path.join(root, rel))
    for rel in md_rels
}

errors = []
checked_links = 0
checked_anchors = 0

for rel in md_rels:
    path = os.path.join(root, rel)
    dp = os.path.dirname(path)
    norm_self = os.path.normpath(path)

    in_fence = False
    fence_char = ""
    with open(path, "r", encoding="utf-8") as fh:
        for lineno, line in enumerate(fh, 1):
            stripped = line.lstrip()
            if stripped.startswith("```") or stripped.startswith("~~~"):
                ch = stripped[0]
                if not in_fence:
                    in_fence = True
                    fence_char = ch
                elif ch == fence_char:
                    in_fence = False
                continue
            if in_fence:
                continue

            cleaned = inline_code_re.sub("", line)
            for match in link_re.finditer(cleaned):
                raw_target = match.group(1).strip()
                if not raw_target:
                    continue

                enclosed = False
                if raw_target.startswith("<") and ">" in raw_target:
                    enclosed = True
                    target = raw_target[1:raw_target.index(">")].strip()
                else:
                    target = re.sub(r'\s+(?:"[^"]*"|\'[^\']*\')\s*$', "", raw_target)

                lower = target.lower()
                if lower.startswith(("http://", "https://", "mailto:", "tel:", "ftp://", "data:")):
                    continue

                checked_links += 1
                if "#" in target:
                    path_part, fragment = target.split("#", 1)
                else:
                    path_part, fragment = target, ""

                if not path_part:
                    resolved = norm_self
                else:
                    if " " in path_part and not enclosed:
                        errors.append(f"{rel}:{lineno}: spazio non codificato nel link ({path_part})")
                    decoded = unquote(path_part)
                    if decoded.startswith("/"):
                        resolved = os.path.normpath(os.path.join(root, decoded.lstrip("/")))
                    else:
                        resolved = os.path.normpath(os.path.join(dp, decoded))
                    if not os.path.exists(resolved):
                        errors.append(f"{rel}:{lineno}: link rotto -> {target}")
                        continue

                if fragment:
                    checked_anchors += 1
                    anchor = unquote(fragment).strip().lower()
                    target_md = resolved
                    if os.path.isdir(resolved) and os.path.isfile(os.path.join(resolved, "README.md")):
                        target_md = os.path.normpath(os.path.join(resolved, "README.md"))
                    if target_md.endswith(".md"):
                        valid_anchors = anchor_index.get(target_md)
                        if valid_anchors is None and os.path.isfile(target_md):
                            valid_anchors = collect_anchors(target_md)
                            anchor_index[target_md] = valid_anchors
                        if valid_anchors is not None and anchor not in valid_anchors:
                            errors.append(f"{rel}:{lineno}: anchor rotto -> {target}")

if errors:
    for err in errors:
        print(f"  [FAIL] {err}")
    sys.exit(1)

print(
    f"  [OK]   {checked_links} link interni ({checked_anchors} con #anchor) "
    f"verificati su {len(md_rels)} file Markdown"
)
PY
then
  :
else
  FAILURES=$((FAILURES + 1))
fi

# ------------------------------------------------------------------------------
# 6. Sanificazione & privacy guardrails
# ------------------------------------------------------------------------------
section "6. Sanificazione e privacy guardrails"
if python3 - "$REPO_ROOT" "$FILES_LIST" <<'PY'
import fnmatch
import ipaddress
import os
import re
import sys

root, files_list = sys.argv[1], sys.argv[2]
rels = [
    b.decode("utf-8", errors="surrogateescape")
    for b in open(files_list, "rb").read().split(b"\x00")
    if b
]
errors = []

forbidden_exact = {
    ".env", "secret", "id_ed25519", "id_rsa",
    "known_hosts", "authorized_keys", "AdGuardHome.yaml",
}
forbidden_globs = [
    ".env.*", "*.env", "*.secret", "*.key", "*.pem", "*.p12", "*.pfx",
    "*.crt", "*.csr", "id_ed25519.*", "id_rsa.*",
    "*.db", "*.sqlite", "*.sqlite3", "*.sql", "*.sql.gz", "*.dump",
    "*.log", "*.tar", "*.tar.gz", "wg*.conf", "wg*.json",
]
forbidden_dir_segments = {
    "secrets", "ssh", "hermes-data", "letsencrypt",
    "immich-db", "library", "postgres", "pgdata",
    "model-cache", "pending", "state",
}
forbidden_prefixes = (
    "Server Debian/HomelabDashboard/bin/",
)

def is_forbidden_path(rel):
    name = os.path.basename(rel)
    norm_rel = rel.replace(os.sep, "/")
    for pref in forbidden_prefixes:
        if norm_rel.startswith(pref):
            return f"percorso runtime/segreto non ammesso ({pref})"
    parts = norm_rel.split("/")[:-1]
    for seg in parts:
        if seg in forbidden_dir_segments:
            return f"directory runtime/segreti non ammessa ({seg}/)"
    if name == ".env.example" or name.endswith(".env.example"):
        return None
    if name in forbidden_exact or any(fnmatch.fnmatch(name, pat) for pat in forbidden_globs):
        return "file sensibile/runtime non ammesso nel repository"
    return None

priv_key_re = re.compile(r"-----" + r"BEGIN [A-Z0-9 ]*PRIVATE KEY" + r"-----")
home_path_re = re.compile(r"/home/([A-Za-z0-9._-]+)")
allowed_home_users = {"user", "app"}

mac_re = re.compile(
    r"(?<![0-9a-fA-F:\-])(?:[0-9a-fA-F]{2}[:\-]){5}[0-9a-fA-F]{2}(?![0-9a-fA-F:\-])"
)
placeholder_macs = {
    "00:00:00:00:00:00", "ff:ff:ff:ff:ff:ff", "aa:bb:cc:dd:ee:ff",
    "11:22:33:44:55:66", "de:ad:be:ef:00:00", "01:23:45:67:89:ab",
    "02:00:00:00:00:00",
}

uuid_re = re.compile(
    r"\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b"
)
placeholder_uuids = {
    "00000000-0000-0000-0000-000000000000",
    "ffffffff-ffff-ffff-ffff-ffffffffffff",
    "11111111-1111-1111-1111-111111111111",
}

ipv4_re = re.compile(r"(?<![0-9.])(\d{1,3}(?:\.\d{1,3}){3})(?![0-9.])")
allowed_ipv4_nets = [
    ipaddress.IPv4Network("10.0.0.0/8"),
    ipaddress.IPv4Network("172.16.0.0/12"),
    ipaddress.IPv4Network("192.168.0.0/16"),
    ipaddress.IPv4Network("127.0.0.0/8"),
    ipaddress.IPv4Network("0.0.0.0/8"),
    ipaddress.IPv4Network("192.0.2.0/24"),
    ipaddress.IPv4Network("198.51.100.0/24"),
    ipaddress.IPv4Network("203.0.113.0/24"),
]
cgnat_net = ipaddress.IPv4Network("100.64.0.0/10")
allowed_ipv4_exact = {
    ipaddress.IPv4Address("1.1.1.1"),
    ipaddress.IPv4Address("1.0.0.1"),
    ipaddress.IPv4Address("8.8.8.8"),
    ipaddress.IPv4Address("8.8.4.4"),
    ipaddress.IPv4Address("9.9.9.9"),
    ipaddress.IPv4Address("149.112.112.112"),
}

email_re = re.compile(r"\b[A-Za-z0-9._%+-]+@([A-Za-z0-9.-]+\.[A-Za-z]{2,})\b")
allowed_email_exact = {"users.noreply.github.com", "example.com", "example.org", "example.net"}
allowed_email_suffixes = (".example", ".example.com", ".example.org", ".example.net", ".local", ".invalid")

tg_token_re = re.compile(r"\b[0-9]{8,10}:[A-Za-z0-9_-]{35}\b")
gh_token_re = re.compile(r"\b(?:gh" + r"p|gh" + r"o|gh" + r"u|gh" + r"s|gh" + r"r)_[A-Za-z0-9]{36}\b|\bgithub_" + r"pat_[A-Za-z0-9_]{22,}\b")
aws_key_re = re.compile(r"\bAK" + r"IA[0-9A-Z]{16}\b")
bcrypt_re = re.compile(r"\$+2[aby]\$+[0-9]{2}\$+[./A-Za-z0-9]{53}")
argon2_re = re.compile(r"\$+argon2(?:id|i|d)\$+v=\d+\$+[^\s\"']+")
cf_assign_re = re.compile(
    r"(?:CF|CLOUDFLARE)[A-Z0-9_]*(?:TOKEN|KEY)\s*[:=]\s*[\"']?([A-Za-z0-9_-]{30,})[\"']?",
    re.IGNORECASE,
)
placeholder_tokens = ("replace", "example", "change-me", "your-", "dummy", "redacted", "xxx")

domain_re = re.compile(
    r"(?i)(?<![A-Za-z0-9_-])"
    r"([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*"
    r"\.(?:com|net|org|io|dev|app|me|it|eu|de|fr|uk|us|co|xyz|info|biz|cloud|tech|online|site|gg|tv|cc|ch|nl|es|pl|ca|au))"
    r"(?![A-Za-z0-9_-])"
)
allowed_domains_exact = {
    "example.com", "example.org", "example.net",
    "ghcr.io", "docker.io", "lscr.io", "hub.docker.com",
    "github.com", "raw.githubusercontent.com", "users.noreply.github.com",
    "letsencrypt.org", "cloudflare.com", "immich.app", "adguard.com",
    "syncthing.net", "nginxproxymanager.com", "duckdns.org",
    "example.duckdns.org", "netplan.io", "systemd.io",
    "debian.org", "ubuntu.com", "kernel.org", "ietf.org", "w3.org",
    "editorconfig.org", "python.org", "pypi.org", "mermaid.js.org",
    "fastapi.tiangolo.com", "shields.io", "telegram.org", "api.telegram.org",
    "whatsapp.com", "one.one.one.one", "dns.google", "quad9.net", "dns.quad9.net",
}
allowed_domain_suffixes = (
    ".example", ".example.com", ".example.org", ".example.net",
    ".github.com", ".githubusercontent.com",
)

scanned = 0
for rel in rels:
    path = os.path.join(root, rel)
    reason = is_forbidden_path(rel)
    if reason:
        errors.append(f"{rel}: {reason}")
        continue

    raw = open(path, "rb").read()
    if b"\x00" in raw:
        continue
    text = raw.decode("utf-8", errors="replace")
    scanned += 1
    is_self = (rel == os.path.join("scripts", "validate.sh"))

    for lineno, line in enumerate(text.splitlines(), 1):
        if priv_key_re.search(line):
            errors.append(f"{rel}:{lineno}: rilevata intestazione chiave privata")

        for m in home_path_re.finditer(line):
            usr = m.group(1)
            if usr not in allowed_home_users:
                errors.append(f"{rel}:{lineno}: percorso /home/{usr} non sanificato (atteso /home/user o /home/app)")

        for m in mac_re.finditer(line):
            norm = m.group(0).lower().replace("-", ":")
            if norm not in placeholder_macs:
                errors.append(f"{rel}:{lineno}: possibile indirizzo MAC reale ({m.group(0)})")

        for m in uuid_re.finditer(line):
            if m.group(0).lower() not in placeholder_uuids:
                errors.append(f"{rel}:{lineno}: possibile UUID reale ({m.group(0)})")

        for m in email_re.finditer(line):
            dom = m.group(1).lower()
            if dom not in allowed_email_exact and not dom.endswith(allowed_email_suffixes):
                errors.append(f"{rel}:{lineno}: possibile email personale ({m.group(0)})")

        if tg_token_re.search(line):
            errors.append(f"{rel}:{lineno}: possibile token bot Telegram")
        if gh_token_re.search(line):
            errors.append(f"{rel}:{lineno}: possibile token GitHub")
        if aws_key_re.search(line):
            errors.append(f"{rel}:{lineno}: possibile chiave AWS")
        if bcrypt_re.search(line) or argon2_re.search(line):
            errors.append(f"{rel}:{lineno}: rilevato hash password reale (bcrypt/argon2)")
        for m in cf_assign_re.finditer(line):
            val = m.group(1).lower()
            if not any(p in val for p in placeholder_tokens):
                errors.append(f"{rel}:{lineno}: possibile token Cloudflare reale")

        if is_self:
            continue

        for m in ipv4_re.finditer(line):
            candidate = m.group(1)
            try:
                ip = ipaddress.IPv4Address(candidate)
            except ValueError:
                continue
            if ip in allowed_ipv4_exact or any(ip in net for net in allowed_ipv4_nets):
                continue
            if ip in cgnat_net:
                errors.append(f"{rel}:{lineno}: indirizzo IPv4 CGNAT non sanificato ({candidate})")
            else:
                errors.append(f"{rel}:{lineno}: indirizzo IPv4 pubblico non allowlisted ({candidate})")

        for m in domain_re.finditer(line):
            dom = m.group(1).lower()
            if dom in allowed_domains_exact or dom.endswith(allowed_domain_suffixes):
                continue
            errors.append(f"{rel}:{lineno}: dominio fuori allowlist ({dom})")

if errors:
    for err in errors:
        print(f"  [FAIL] {err}")
    sys.exit(1)

print(f"  [OK]   {scanned} file scansionati (0 leak, 0 segreti, 0 IP/UUID/MAC/domini fuori allowlist)")
PY
then
  :
else
  FAILURES=$((FAILURES + 1))
fi

# ------------------------------------------------------------------------------
# Riepilogo
# ------------------------------------------------------------------------------
printf '\n=== Riepilogo validazione ===\n'
printf 'Fallimenti: %d | Avvisi: %d\n' "$FAILURES" "$WARNINGS"
if [[ "$FAILURES" -gt 0 ]]; then
  exit 1
fi
