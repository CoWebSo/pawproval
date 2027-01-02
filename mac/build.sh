#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

usage() {
  cat >&2 <<'END'
Usage:
  build.sh                 build this checkout, install it to ~/Applications and start it
  build.sh latest          install the latest release instead (doesn't need Xcode)
  build.sh test            run the tests
  build.sh zip <version>   build Pawproval.zip for a release
END
  exit 2
}

build_dir=$(mktemp -d)
trap 'rm -rf "$build_dir"' EXIT
app="$build_dir/Pawproval.app"

compile() {
  xcrun swiftc -swift-version 6 -target "$(uname -m)-apple-macos15.0" "$@"
}

build() {
  local version=${1:-0}
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp Info.plist "$app/Contents/"
  cp Pawproval.icns release-key.pub "$app/Contents/Resources/"
  plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"
  compile -O -parse-as-library Sources/*.swift -o "$app/Contents/MacOS/Pawproval"
  # Ad-hoc signature, because there is no developer certificate.
  codesign --force --sign - "$app"
}

install() {
  local target="$HOME/Applications/Pawproval.app"
  pkill -f "$target/Contents/MacOS/Pawproval" || true
  mkdir -p "$HOME/Applications"
  rm -rf "$target"
  ditto "$app" "$target"
  open "$target"
  echo "Installed $target"
}

case "${1:-}" in
  '')
    build
    install
    ;;
  latest)
    gh release download --repo github.com/CoWebSo/pawproval --pattern Pawproval.zip --pattern Pawproval.zip.sig --dir "$build_dir"
    # Whoever can change a release on GitHub still lacks the private half of the key.
    echo "pawproval namespaces=\"pawproval-release\" $(cat release-key.pub)" > "$build_dir/signers"
    ssh-keygen -Y verify -I pawproval -n pawproval-release -f "$build_dir/signers" \
      -s "$build_dir/Pawproval.zip.sig" < "$build_dir/Pawproval.zip"
    ditto -x -k "$build_dir/Pawproval.zip" "$build_dir"
    codesign --verify --strict "$app"
    install
    ;;
  test)
    compile Sources/{GitHub,Models,Reader,Shell,Updater,WaitingItem}.swift Tests/main.swift -o "$build_dir/tests"
    "$build_dir/tests"
    ;;
  zip)
    [[ -n "${2:-}" ]] || usage
    build "$2"
    ditto -c -k --keepParent "$app" Pawproval.zip
    ;;
  *)
    usage
    ;;
esac
