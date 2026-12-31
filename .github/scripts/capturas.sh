#!/bin/bash
# Instala a app num Simulador de iPhone (três línguas) e de iPad (português) e tira capturas de cada separador.
# Uso: capturas.sh <PortugalTowers.app> <pasta de saída>
#
# - Posição simulada em Lisboa e localização autorizada antes de abrir (sem o alerta de permissão).
# - Cartão SIM simulado (`-simulateSIM`, `-simulateOperator`, só nas builds Debug): o Simulador não
#   tem rede móvel, e sem operador o separador Rede não mostra antenas.
# - Cada separador abre num arranque novo com `-captureScreen` (tratado no `RootView`, só Debug).
set -euxo pipefail

APP="$1"
OUT="$2"
BUNDLE=com.bakertelekom.portugaltowers
mkdir -p "$OUT"

# O Simulador mais recente cujo nome começa por $1 e passa no filtro $2 (por exemplo "iPhone" com
# "Pro" mas sem "Max", ou "iPad Pro").
pick() {
  xcrun simctl list devices available -j | python3 -c '
import json, re, sys
prefix, want, avoid = sys.argv[1], sys.argv[2], sys.argv[3]
best = None
for runtime, devices in json.load(sys.stdin)["devices"].items():
    m = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not m:
        continue
    version = (int(m.group(1)), int(m.group(2)))
    for d in devices:
        name = d["name"]
        if name.startswith(prefix) and want in name and (not avoid or avoid not in name):
            if best is None or version > best[0]:
                best = (version, d["udid"], name)
if best is None:
    sys.exit(f"Nenhum {prefix} {want} disponível no Simulador")
print(best[1])
print(f"Simulador: {best[2]} (iOS {best[0][0]}.{best[0][1]})", file=sys.stderr)
' "$1" "$2" "${3:-}"
}

shot() {
  sleep "$2"
  xcrun simctl io "$UDID" screenshot --type=png "$DIR/$1.png" >/dev/null
  echo "  $DIR/$1.png"
}

# Cada ecrã num arranque novo com -captureScreen (o `simctl openurl` põe um aviso «Abrir em…»
# por cima da app e as capturas ficavam todas no separador Rede).
launch() {
  xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE" \
    -AppleLanguages "($LOC)" -AppleLocale "${LOC/-/_}" \
    -simulateSIM "5G NSA" -simulateOperator NOS -captureShareCard YES -captureScreen "$1" >/dev/null
}

# Arranca um Simulador, instala a app e tira os cinco ecrãs (mais o cartão de partilha) em cada língua.
# $1 = UDID, $2 = subpasta ("" para o iPhone), restantes = línguas.
capture() {
  UDID="$1"; local sub="$2"; shift 2
  xcrun simctl boot "$UDID" 2>/dev/null || true
  xcrun simctl bootstatus "$UDID" -b
  xcrun simctl status_bar "$UDID" override --time 9:41 --dataNetwork 5g --cellularMode active \
    --cellularBars 4 --wifiMode failed --batteryState charged --batteryLevel 100 --operatorName NOS || true
  xcrun simctl install "$UDID" "$APP"
  xcrun simctl privacy "$UDID" grant location "$BUNDLE" || true
  xcrun simctl location "$UDID" set 38.7369,-9.1427   # Saldanha, Lisboa
  for LOC in "$@"; do
    DIR="$OUT/${sub:+$sub/}$LOC"
    mkdir -p "$DIR"
    echo "Língua $LOC"
    # O primeiro arranque espera pela posição e pelas antenas de /api/sites.
    launch network;   shot 1-rede 10
    launch map;       shot 2-mapa 8
    launch towers;    shot 3-comunidade 6
    launch speedtest; shot 4-velocidade 4
    launch settings;  shot 5-definicoes 4
    launch car;       shot 7-modo-carro 8
    # Cartão de partilha de exemplo, gravado pela app (só Debug) na sua pasta Documents.
    CARD="$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)/Documents/partilha.png"
    if [ -f "$CARD" ]; then cp "$CARD" "$DIR/6-partilha.png"; echo "  $DIR/6-partilha.png"; fi
  done
  xcrun simctl shutdown "$UDID" || true
}

# Rápido (cada push): só o iPhone em português, uns 3 minutos. Completo (à mão, ou com
# "[capturas]" na mensagem do commit): também inglês, francês e o iPad.
if [ "${CAPTURAS:-rapido}" = completas ]; then
  capture "$(pick iPhone "Pro Max")" "" pt-PT en-GB fr-FR
  # O iPad só em português: o desenho é o mesmo nas outras línguas.
  capture "$(pick iPad Pro)" ipad pt-PT
else
  capture "$(pick iPhone "Pro Max")" "" pt-PT
fi
