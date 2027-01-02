#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d "${TMPDIR:-/tmp}/portugaltowers.XXXXXXXX")"
trap 'rm -f "$out"/{plans,panel,network,history,servers,directory,sites,counts,refresh,operators,ophttp,reader,usage,jpeg,api,community,map,site-radio}; rmdir "$out"' EXIT

swiftc -default-isolation MainActor PortugalTowers/{API/Models,API/APIConfig,Theme/Operator,App/AppSettings,Radio/OperatorDetector,Radio/SIMSlots}.swift Tests/OperatorDetectionChecks.swift -o "$out/operators"
"$out/operators"

swiftc -D DEBUG PortugalTowers/API/{APIConfig,CellularHTTP}.swift Tests/OperatorHTTPChecks.swift -o "$out/ophttp"
"$out/ophttp"

swiftc PortugalTowers/API/*.swift PortugalTowers/Theme/Operator.swift Tests/APIClientChecks.swift -o "$out/api"
if [[ "${PT_TEST_PUBLIC_API:-0}" == 1 ]]; then
    "$out/api" --live
else
    "$out/api"
fi

swiftc -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Shared/NUTS3,Features/Community/CommunityModel,Features/Site/SiteDirections}.swift Tests/CommunityChecks.swift -o "$out/community"
"$out/community"

swiftc -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Features/Map/SitesMapModel,Features/CarMode/CarModeMapExplorer}.swift Tests/SitesMapChecks.swift -o "$out/map"
"$out/map"

swiftc -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Features/Site/SiteRadio,Features/Site/CellLabelLayout}.swift Tests/SiteRadioChecks.swift -o "$out/site-radio"
"$out/site-radio"

swiftc PortugalTowers/Features/Usage/CellularByteReader.swift Tests/CellularReaderChecks.swift -o "$out/reader"
"$out/reader"

swiftc -default-isolation MainActor PortugalTowers/Features/Usage/{CellularByteReader,UsageHistory,MobileTraffic}.swift Tests/UsageChecks.swift -o "$out/usage"
"$out/usage"

swiftc PortugalTowers/Features/Speedtest/SpeedTestPlan.swift Tests/SpeedTestPlanChecks.swift -o "$out/plans"
"$out/plans"

swiftc PortugalTowers/Features/Speedtest/{SpeedTestPlan,SpeedTestPanel}.swift Tests/SpeedTestPanelChecks.swift -o "$out/panel"
"$out/panel"

swiftc PortugalTowers/Radio/CellularGuard.swift PortugalTowers/Features/Speedtest/Engine/*.swift Tests/SpeedTestNetworkChecks.swift -o "$out/network"
"$out/network"

swiftc -default-isolation MainActor PortugalTowers/Theme/Operator.swift PortugalTowers/Features/Speedtest/{SpeedTestPlan,SpeedTestHistory}.swift Tests/SpeedTestHistoryChecks.swift -o "$out/history"
"$out/history"

swiftc PortugalTowers/Features/Speedtest/Engine/SpeedTestServers.swift Tests/SpeedTestServerChecks.swift -o "$out/servers"
"$out/servers"

swiftc WidgetShared/OfflineCell.swift -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Data/SiteDirectory}.swift Tests/SiteDirectoryChecks.swift -o "$out/directory"
"$out/directory"

swiftc WidgetShared/OfflineCell.swift -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Data/SiteDirectory,Shared/Geo,Features/Network/NearbySitesModel}.swift Tests/NearbySitesChecks.swift -o "$out/sites"
"$out/sites"

swiftc WidgetShared/OfflineCell.swift -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Data/SiteDirectory,Shared/Geo,Features/Network/{NearbySitesModel,WidgetSiteCounts}}.swift Tests/WidgetSiteCountsChecks.swift -o "$out/counts"
"$out/counts"

swiftc WidgetShared/OfflineCell.swift WidgetShared/WidgetSnapshot.swift PortugalTowers/Features/CarMode/CarWidgetPreferences.swift PortugalTowersWidgets/TowerRefresh.swift Tests/TowerRefreshChecks.swift -o "$out/refresh"
"$out/refresh"

swiftc -default-isolation MainActor PortugalTowers/Features/Site/SitePhotoJPEG.swift Tests/SitePhotoJPEGChecks.swift -o "$out/jpeg"
"$out/jpeg"

python3 Tests/verificar_traducoes.py
