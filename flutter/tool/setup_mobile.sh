#!/usr/bin/env bash
# One-time native setup for the Customer and Driver apps (Android + iOS).
#   GOOGLE_MAPS_ANDROID_KEY=... GOOGLE_MAPS_IOS_KEY=... bash flutter/tool/setup_mobile.sh customer_app
# Generates the android/ and ios/ folders, then adds location permissions and the Google Maps keys.
set -euo pipefail

APP="${1:?usage: setup_mobile.sh <customer_app|driver_app>}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT/apps/$APP"
NAME="$(grep -m1 '^name:' pubspec.yaml | awk '{print $2}')"

flutter create --platforms=android,ios --org app.swiftride --project-name "$NAME" .

python3 - "$APP" "${GOOGLE_MAPS_ANDROID_KEY:-YOUR_ANDROID_MAPS_KEY}" "${GOOGLE_MAPS_IOS_KEY:-YOUR_IOS_MAPS_KEY}" <<'PY'
import re, sys, pathlib
app, android_key, ios_key = sys.argv[1:4]
driver = app == 'driver_app'

manifest = pathlib.Path('android/app/src/main/AndroidManifest.xml')
m = manifest.read_text()
perms = ['ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION', 'INTERNET']
if driver:
    perms += ['FOREGROUND_SERVICE', 'FOREGROUND_SERVICE_LOCATION']
for p in perms:
    tag = f'<uses-permission android:name="android.permission.{p}"/>'
    if tag not in m:
        m = m.replace('<application', f'{tag}\n    <application', 1)
meta = f'<meta-data android:name="com.google.android.geo.API_KEY" android:value="{android_key}"/>'
if 'com.google.android.geo.API_KEY' not in m:
    m = re.sub(r'(<application[^>]*>)', r'\1\n        ' + meta, m, count=1)
manifest.write_text(m)

plist = pathlib.Path('ios/Runner/Info.plist')
p = plist.read_text()
usage = ('SwiftRide shares your location with your rider while you are online and on a job.' if driver
         else 'SwiftRide uses your location to set your pickup point and show nearby restaurants.')
entries = {'NSLocationWhenInUseUsageDescription': usage}
if driver:
    entries['NSLocationAlwaysAndWhenInUseUsageDescription'] = usage
for key, value in entries.items():
    if key not in p:
        p = p.replace('<dict>', f'<dict>\n\t<key>{key}</key>\n\t<string>{value}</string>', 1)
plist.write_text(p)

delegate = pathlib.Path('ios/Runner/AppDelegate.swift')
d = delegate.read_text()
if 'GMSServices' not in d:
    d = d.replace('import UIKit', 'import UIKit\nimport GoogleMaps', 1)
    d = d.replace('GeneratedPluginRegistrant.register(with: self)',
                  f'GMSServices.provideAPIKey("{ios_key}")\n    GeneratedPluginRegistrant.register(with: self)', 1)
    delegate.write_text(d)
print('Native setup done for', app)
PY

flutter pub get
echo "Run it: flutter run --dart-define=API_URL=https://<your-api>.onrender.com"
