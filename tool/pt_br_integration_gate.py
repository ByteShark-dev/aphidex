#!/usr/bin/env python3
"""Comprueba recursos instalados y rutas de vista previa de pt-BR."""
import json
import plistlib
import subprocess
from pathlib import Path
from xml.etree import ElementTree as ET

import pt_br_localization as pt
import pt_br_runtime_overlay as overlay


def static_checks():
    root = pt.ROOT
    xml, strings = overlay.native_preview()
    android = root / "android/app/src/main/res/values-pt-rBR/strings.xml"
    ios = root / "ios/Runner/pt-BR.lproj/InfoPlist.strings"
    manifest = ET.parse(root / "android/app/src/main/AndroidManifest.xml")
    app = manifest.getroot().find("application")
    plist = plistlib.loads((root / "ios/Runner/Info.plist").read_bytes())
    project = (root / "ios/Runner.xcodeproj/project.pbxproj").read_text()
    assets = (root / "assets/data/pt_br_preview.json").read_text()
    dart = (root / "lib/i18n/pt_br_preview_values.dart").read_text()
    expected = json.dumps(overlay.build(), ensure_ascii=False, separators=(",", ":"), sort_keys=True) + "\n"
    checks = {
        "android": android.read_text() == xml and app.get("{http://schemas.android.com/apk/res/android}label") == "@string/app_name",
        "ios": ios.read_text() == strings and "pt-BR" in plist.get("CFBundleLocalizations", [])
               and "pt-BR.lproj/InfoPlist.strings" in project
               and "InfoPlist.strings in Resources" in project,
        "overlay": assets == expected and dart == overlay.dart_values(),
        "nativePreview": (root / "tool/l10n/pt_br_native_preview/strings.xml").read_text() == xml
                         and (root / "tool/l10n/pt_br_native_preview/InfoPlist.strings").read_text() == strings,
    }
    return checks


def runtime_checks(flutter):
    result = subprocess.run(
        [str(flutter), "test", "--no-pub", "test/pt_br_overlay_test.dart",
         "test/pt_br_integration_test.dart", "test/pt_br_gate_test.dart",
         "test/l10n_runtime_inventory_test.dart"],
        cwd=pt.ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
    )
    if result.returncode:
        print(result.stdout[-6000:], file=__import__("sys").stderr)
    return result.returncode == 0
