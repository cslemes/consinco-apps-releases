#!/bin/sh
# Instala o Console TI no Linux (usuario atual, sem sudo).
#
# Os binarios ficam no repositorio publico de releases: nao precisa de token.
# (Opcional: GITHUB_TOKEN/GH_TOKEN/UPDATE_GITHUB_TOKEN evita o limite de requisicoes
# da API; fica so num arquivo temporario chmod 600, apagado ao final.)
#
#   sh install.sh               instala a ultima versao
#   CONSOLE_TI_VERSION=v1.0.7 sh install.sh
#   sh install.sh --uninstall
#
# Variaveis opcionais: CONSOLE_TI_REPO (owner/repo), CONSOLE_TI_PREFIX
# (padrao ~/.local), CONSOLE_TI_BIN_DIR.
set -eu

REPO="${CONSOLE_TI_REPO:-cslemes/consinco-apps-releases}"
PREFIX="${CONSOLE_TI_PREFIX:-$HOME/.local}"
APP_DIR="$PREFIX/share/console-ti"
BIN_DIR="${CONSOLE_TI_BIN_DIR:-$PREFIX/bin}"
DESKTOP_DIR="$PREFIX/share/applications"
ICON_DIR="$PREFIX/share/icons/hicolor/256x256/apps"
API="https://api.github.com/repos/$REPO"

if [ "${1:-}" = "--uninstall" ]; then
  rm -rf "$APP_DIR"
  rm -f "$BIN_DIR/console-ti" "$DESKTOP_DIR/console-ti.desktop" "$ICON_DIR/console-ti.png"
  command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$DESKTOP_DIR" 2>/dev/null || true
  echo "Console TI removido."
  exit 0
fi

TOKEN="${UPDATE_GITHUB_TOKEN:-${GITHUB_TOKEN:-${GH_TOKEN:-}}}"
for c in curl sha256sum; do command -v "$c" >/dev/null 2>&1 || { echo "Falta o comando: $c" >&2; exit 1; }; done
if command -v python3 >/dev/null 2>&1; then JSON=python3; elif command -v jq >/dev/null 2>&1; then JSON=jq
else echo "Precisa de python3 ou jq para ler a resposta do GitHub." >&2; exit 1; fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT INT TERM
umask 077
if [ -n "$TOKEN" ]; then printf 'Authorization: Bearer %s\n' "$TOKEN" > "$TMP/auth"; else printf 'X-Console-TI: installer\n' > "$TMP/auth"; fi
umask 022

api_json() { curl -fsSL -H @"$TMP/auth" -H 'Accept: application/vnd.github+json' "$1"; }

# imprime "id" do asset (primeiro nome encontrado entre os candidatos)
asset_id() {
  file="$1"; shift
  if [ "$JSON" = python3 ]; then
    python3 - "$file" "$@" <<'PY'
import json, sys
rel = json.load(open(sys.argv[1]))
by = {a["name"]: a["id"] for a in rel.get("assets", [])}
for nome in sys.argv[2:]:
    if nome in by:
        print(by[nome]); break
PY
  else
    file_=$file
    for nome in "$@"; do
      id=$(jq -r --arg n "$nome" '.assets[]|select(.name==$n)|.id' "$file_" | head -n1)
      [ -n "$id" ] && { echo "$id"; break; }
    done
  fi
}
tag_name() {
  if [ "$JSON" = python3 ]; then python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["tag_name"])' "$1"
  else jq -r .tag_name "$1"; fi
}
download() { # id destino
  curl -fsSL -H @"$TMP/auth" -H 'Accept: application/octet-stream' "$API/releases/assets/$1" -o "$2"
}

if [ -n "${CONSOLE_TI_VERSION:-}" ]; then URL="$API/releases/tags/$CONSOLE_TI_VERSION"; else URL="$API/releases/latest"; fi
api_json "$URL" > "$TMP/release.json" || { echo "Nao consegui ler a release (token sem acesso ou versao inexistente)." >&2; exit 1; }
TAG="$(tag_name "$TMP/release.json")"

# nome novo primeiro; as releases antigas so tem o nome 'funcionarios-...'
BIN_ID="$(asset_id "$TMP/release.json" console-ti-linux-x86_64 funcionarios-linux-x86_64)"
[ -n "$BIN_ID" ] || { echo "A release $TAG nao tem binario Linux." >&2; exit 1; }
SHA_NAME_ID="$(asset_id "$TMP/release.json" console-ti-linux-x86_64.sha256 funcionarios-linux-x86_64.sha256)"

echo "Baixando Console TI $TAG..."
download "$BIN_ID" "$TMP/console-ti"
if [ -n "$SHA_NAME_ID" ]; then
  download "$SHA_NAME_ID" "$TMP/console-ti.sha256"
  esperado="$(cut -d' ' -f1 "$TMP/console-ti.sha256" | tr -d '[:space:]' | tr 'A-F' 'a-f')"
  obtido="$(sha256sum "$TMP/console-ti" | cut -d' ' -f1)"
  [ "$esperado" = "$obtido" ] || { echo "SHA-256 nao confere; abortando." >&2; exit 1; }
else
  echo "Aviso: release sem arquivo .sha256; integridade nao verificada." >&2
fi

LIB_ID="$(asset_id "$TMP/release.json" libconsinco_vnc.so)"
mkdir -p "$APP_DIR" "$BIN_DIR" "$DESKTOP_DIR" "$ICON_DIR"
install -m 755 "$TMP/console-ti" "$APP_DIR/console-ti"
if [ -n "$LIB_ID" ]; then download "$LIB_ID" "$TMP/lib.so" && install -m 755 "$TMP/lib.so" "$APP_DIR/libconsinco_vnc.so"; fi
ln -sf "$APP_DIR/console-ti" "$BIN_DIR/console-ti"

# icone: do repositorio (contents API); se falhar, o launcher usa o icone generico
if curl -fsSL -H @"$TMP/auth" \
     "https://raw.githubusercontent.com/$REPO/main/console-ti.png" -o "$TMP/icon.png" 2>/dev/null; then
  install -m 644 "$TMP/icon.png" "$ICON_DIR/console-ti.png"
fi

cat > "$DESKTOP_DIR/console-ti.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=Console TI
Comment=Acessos, PDVs e TCloud do Consinco
Exec=$APP_DIR/console-ti
Icon=console-ti
Terminal=false
Categories=Office;Utility;
StartupWMClass=console-ti
DESK
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$DESKTOP_DIR" 2>/dev/null || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -t "$PREFIX/share/icons/hicolor" 2>/dev/null || true

echo "Console TI $TAG instalado em $APP_DIR (comando: console-ti)."
echo "O .env do Monitor (MONITOR_API_*) nao e instalado: coloque-o ao lado do binario, so nesta maquina."
