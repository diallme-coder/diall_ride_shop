#!/usr/bin/env bash
# Build a SwiftRide Flutter web app (used by Render and CI).
#   bash flutter/tool/build_web.sh admin_console
# Env:
#   API_URL              https://your-api.onrender.com   (required for a useful build)
#   GOOGLE_MAPS_WEB_KEY  browser key for the Maps JavaScript API (optional; without it a schematic map is shown)
#   FLUTTER_CHANNEL      default: stable
set -euo pipefail

APP="${1:?usage: build_web.sh <admin_console|merchant_portal|customer_app|driver_app>}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT/apps/$APP"
[ -d "$APP_DIR" ] || { echo "No app at $APP_DIR" >&2; exit 1; }

# Install Flutter when the build machine doesn't have it (Render static sites don't).
if ! command -v flutter >/dev/null 2>&1; then
  FLUTTER_DIR="${FLUTTER_HOME:-$HOME/flutter}"
  if [ ! -x "$FLUTTER_DIR/bin/flutter" ]; then
    echo "Installing Flutter (${FLUTTER_CHANNEL:-stable})…"
    git clone --depth 1 -b "${FLUTTER_CHANNEL:-stable}" https://github.com/flutter/flutter.git "$FLUTTER_DIR"
  fi
  export PATH="$FLUTTER_DIR/bin:$PATH"
fi
flutter --disable-analytics >/dev/null 2>&1 || true
flutter --version

cd "$APP_DIR"
NAME="$(grep -m1 '^name:' pubspec.yaml | awk '{print $2}')"
# Adds any missing web scaffolding (icons, manifest). Existing files such as web/index.html are kept.
flutter create --platforms=web --project-name "$NAME" . >/dev/null

MAPS_ENABLED=false
if [ -n "${GOOGLE_MAPS_WEB_KEY:-}" ]; then
  sed -i.bak "s#<!--MAPS_SCRIPT-->#<script src=\"https://maps.googleapis.com/maps/api/js?key=${GOOGLE_MAPS_WEB_KEY}&language=fr&region=GN\"></script>#" web/index.html
  rm -f web/index.html.bak
  MAPS_ENABLED=true
fi

flutter pub get
flutter build web --release \
  --dart-define=API_URL="${API_URL:-http://localhost:4000}" \
  --dart-define=MAPS_ENABLED="$MAPS_ENABLED"

echo "Built $APP → $APP_DIR/build/web (maps: $MAPS_ENABLED, api: ${API_URL:-http://localhost:4000})"
