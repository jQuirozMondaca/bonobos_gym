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

"${FLUTTER_ROOT}/bin/flutter" --version
"${FLUTTER_ROOT}/bin/flutter" pub get --enforce-lockfile
"${FLUTTER_ROOT}/bin/flutter" build web --release
