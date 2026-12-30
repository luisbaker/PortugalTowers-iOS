#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d "${TMPDIR:-/tmp}/portugaltowers.XXXXXXXX")"
trap 'rm -f "$out"/{plans,panel,network,servers,directory,sites,counts,refresh}; rmdir "$out"' EXIT

swiftc PortugalTowers/Features/Speedtest/SpeedTestPlan.swift Tests/SpeedTestPlanChecks.swift -o "$out/plans"
"$out/plans"

swiftc PortugalTowers/Features/Speedtest/{SpeedTestPlan,SpeedTestPanel}.swift Tests/SpeedTestPanelChecks.swift -o "$out/panel"
"$out/panel"

swiftc PortugalTowers/Radio/CellularGuard.swift PortugalTowers/Features/Speedtest/Engine/*.swift Tests/SpeedTestNetworkChecks.swift -o "$out/network"
"$out/network"

swiftc PortugalTowers/Features/Speedtest/Engine/SpeedTestServers.swift Tests/SpeedTestServerChecks.swift -o "$out/servers"
"$out/servers"

swiftc -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Data/SiteDirectory}.swift Tests/SiteDirectoryChecks.swift -o "$out/directory"
"$out/directory"

swiftc -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Data/SiteDirectory,Shared/Geo,Features/Network/NearbySitesModel}.swift Tests/NearbySitesChecks.swift -o "$out/sites"
"$out/sites"

swiftc -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Data/SiteDirectory,Shared/Geo,Features/Network/{NearbySitesModel,WidgetSiteCounts}}.swift Tests/WidgetSiteCountsChecks.swift -o "$out/counts"
"$out/counts"

swiftc WidgetShared/WidgetSnapshot.swift PortugalTowersWidgets/TowerRefresh.swift Tests/TowerRefreshChecks.swift -o "$out/refresh"
"$out/refresh"

# Catálogos de traduções: chaves em falta ou repetidas, marcadores trocados, plurais incompletos.
python3 Tests/verificar_traducoes.py
