#!/usr/bin/env python3
"""Gera ficheiros de teste para o alvo PortugalTowers em Debug com PT_CARPLAY=YES.

Executar antes da compilação local com CODE_SIGNING_ALLOWED=NO.
O perfil de aprovisionamento continua a precisar de autorização da Apple para o CarPlay.
"""

import plistlib
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "Config"
OUTPUT = ROOT / "DerivedData" / "CarPlayConfig"


def write(name, data):
    dest = OUTPUT / name
    content = plistlib.dumps(data, sort_keys=False)
    if not dest.exists() or dest.read_bytes() != content:
        dest.write_bytes(content)
    print(dest.relative_to(ROOT))


def main():
    info = plistlib.loads((SOURCE / "Info.plist").read_bytes())
    entitlements = plistlib.loads((SOURCE / "PortugalTowers.entitlements").read_bytes())
    manifest = info.setdefault("UIApplicationSceneManifest", {})
    manifest["UIApplicationSupportsMultipleScenes"] = True
    scenes = manifest.setdefault("UISceneConfigurations", {})
    scenes["CPTemplateApplicationSceneSessionRoleApplication"] = [
        {
            "UISceneClassName": "CPTemplateApplicationScene",
            "UISceneConfigurationName": "CarPlay",
            "UISceneDelegateClassName": "$(PRODUCT_MODULE_NAME).CarPlaySceneDelegate",
        }
    ]
    entitlements["com.apple.developer.carplay-maps"] = True

    OUTPUT.mkdir(parents=True, exist_ok=True)
    write("Info.plist", info)
    write("PortugalTowers.entitlements", entitlements)


if __name__ == "__main__":
    main()
