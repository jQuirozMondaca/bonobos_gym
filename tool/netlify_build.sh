#!/usr/bin/env bash
set -euo pipefail

FLUTTER_VERSION="${FLUTTER_VERSION:-3.50.0}"
CACHE_ROOT="${NETLIFY_CACHE_DIR:-${HOME}/.cache}"
FLUTTER_ROOT="${CACHE_ROOT}/flutter-${FLUTTER_VERSION}"
ARCHIVE="${TMPDIR:-/tmp}/flutter-linux-${FLUTTER_VERSION}.tar.xz"

if [[ ! -x "${FLUTTER_ROOT}/bin/flutter" ]]; then
  mkdir -p "${CACHE_ROOT}" "${FLUTTER_ROOT}"
  curl --fail --location --silent --show-error --retry 3 \
    "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
    --output "${ARCHIVE}"
  tar --extract --xz --file "${ARCHIVE}" --directory "${FLUTTER_ROOT}" \
    --strip-components=1
  rm -f "${ARCHIVE}"
fi

# The first invocation builds the Flutter tool if needed and writes
# bin/cache/flutter.version.json.
"${FLUTTER_ROOT}/bin/flutter" --version

# Flutter reads its version with `git -c ... log`. In environments where git
# only allows plain read-only commands, that call fails and Flutter caches the
# version as 0.0.0-unknown, which makes `pub get` reject packages that need a
# minimum Flutter SDK. Repair the cached version file from the known release.
VERSION_FILE="${FLUTTER_ROOT}/bin/cache/flutter.version.json"
if [[ ! -f "${VERSION_FILE}" ]] || grep -q '0.0.0-unknown' "${VERSION_FILE}"; then
  echo "Repairing Flutter version metadata for ${FLUTTER_VERSION}"
  FRAMEWORK_REVISION="$((cd "${FLUTTER_ROOT}" && git log -n 1 --pretty=format:%H) 2>/dev/null || true)"
  FRAMEWORK_DATE="$((cd "${FLUTTER_ROOT}" && git log -n 1 --pretty=format:%ad --date=iso) 2>/dev/null || true)"
  FLUTTER_VERSION="${FLUTTER_VERSION}" \
  FRAMEWORK_REVISION="${FRAMEWORK_REVISION}" \
  FRAMEWORK_DATE="${FRAMEWORK_DATE}" \
  VERSION_FILE="${VERSION_FILE}" \
  ENGINE_VERSION_FILE="${FLUTTER_ROOT}/bin/internal/engine.version" \
  python3 - <<'PY'
import json
import os
import re

path = os.environ["VERSION_FILE"]
try:
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)
except (OSError, ValueError):
    data = {}

revision = os.environ.get("FRAMEWORK_REVISION", "").strip()
if not re.fullmatch(r"[0-9a-f]{40}", revision):
    revision = data.get("engineRevision") or "unknown"

date = os.environ.get("FRAMEWORK_DATE", "").strip()
if not re.match(r"^\d{4}-\d{2}-\d{2}", date):
    date = data.get("engineCommitDate") or "1970-01-01 00:00:00.000"

engine_revision = data.get("engineRevision")
if not engine_revision:
    try:
        with open(os.environ["ENGINE_VERSION_FILE"], encoding="utf-8") as handle:
            engine_revision = handle.read().strip()
    except OSError:
        engine_revision = revision

version = os.environ["FLUTTER_VERSION"]
data.update(
    {
        "frameworkVersion": version,
        "channel": "stable",
        "repositoryUrl": "https://github.com/flutter/flutter.git",
        "frameworkRevision": revision,
        "frameworkCommitDate": date,
        "engineRevision": engine_revision,
        "flutterVersion": version,
    }
)
data.setdefault("dartSdkVersion", "unknown")
data.setdefault("devToolsVersion", "unknown")

with open(path, "w", encoding="utf-8") as handle:
    json.dump(data, handle, indent=2)
PY
  "${FLUTTER_ROOT}/bin/flutter" --version
fi

"${FLUTTER_ROOT}/bin/flutter" pub get --enforce-lockfile
"${FLUTTER_ROOT}/bin/flutter" build web --release
