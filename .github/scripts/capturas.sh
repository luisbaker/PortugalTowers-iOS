#!/bin/bash
# Instala a app num Simulador de iPhone e tira capturas de cada separador, em três línguas.
# Uso: capturas.sh <PortugalTowers.app> <pasta de saída>
#
# - Posição simulada em Lisboa e localização autorizada antes de abrir (sem o alerta de permissão).
# - Cartão SIM simulado (`-simulateSIM`, `-simulateOperator`, só nas builds Debug): o Simulador não
#   tem rede móvel, e sem operador o separador Rede não mostra antenas.
# - Os separadores abrem pelos links da app (`portugaltowers://map`, …), tratados no `RootView`.
set -euxo pipefail

APP="$1"
OUT="$2"
BUNDLE=com.bakertelekom.portugaltowers
mkdir -p "$OUT"

# O iPhone "Pro" (não Max) com o iOS mais recente que este Xcode tem.
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
data = json.load(sys.stdin)["devices"]
best = None
for runtime, devices in data.items():
    m = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not m:
        continue
    version = (int(m.group(1)), int(m.group(2)))
    for d in devices:
        name = d["name"]
        if name.startswith("iPhone") and "Pro" in name and "Max" not in name:
            if best is None or version > best[0]:
                best = (version, d["udid"], name)
if best is None:
    sys.exit("Nenhum iPhone Pro disponível no Simulador")
print(best[1])
print(f"Simulador: {best[2]} (iOS {best[0][0]}.{best[0][1]})", file=sys.stderr)
')

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --dataNetwork 5g --cellularMode active \
  --cellularBars 4 --wifiMode failed --batteryState charged --batteryLevel 100 --operatorName NOS || true
xcrun simctl install "$UDID" "$APP"
xcrun simctl privacy "$UDID" grant location "$BUNDLE" || true
xcrun simctl location "$UDID" set 38.7369,-9.1427   # Saldanha, Lisboa

shot() {
  sleep "$2"
  xcrun simctl io "$UDID" screenshot --type=png "$OUT/$LOC/$1.png" >/dev/null
  echo "  $LOC/$1.png"
}

# Cada ecrã num arranque novo com -captureScreen (o `simctl openurl` põe um aviso «Abrir em…»
# por cima da app e as capturas ficavam todas no separador Rede).
launch() {
  xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE" \
    -AppleLanguages "($LOC)" -AppleLocale "${LOC/-/_}" \
    -simulateSIM "5G NSA" -simulateOperator NOS -captureShareCard YES -captureScreen "$1" >/dev/null
}

for LOC in pt-PT en-GB fr-FR; do
  mkdir -p "$OUT/$LOC"
  echo "Língua $LOC"
  # O primeiro arranque espera pela posição e pelas antenas de /api/sites.
  launch network;   shot 1-rede 10
  launch map;       shot 2-mapa 8
  launch towers;    shot 3-comunidade 6
  launch speedtest; shot 4-velocidade 4
  launch settings;  shot 5-definicoes 4
  # Cartão de partilha de exemplo, gravado pela app (só Debug) na sua pasta Documents.
  CARD="$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)/Documents/partilha.png"
  if [ -f "$CARD" ]; then cp "$CARD" "$OUT/$LOC/6-partilha.png"; echo "  $LOC/6-partilha.png"; fi
done

xcrun simctl shutdown "$UDID" || true
