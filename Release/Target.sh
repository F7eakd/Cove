# Build the native app by default, or set COVE_ARCH to cross-compile.
case "${COVE_ARCH:-$(uname -m)}" in
  arm64) xray=Xray-macos-arm64-v8a.zip; sing=sing-box-1.12.12-darwin-arm64 ;;
  x86_64) xray=Xray-macos-64.zip; sing=sing-box-1.12.12-darwin-amd64 ;;
  *) echo "COVE_ARCH must be arm64 or x86_64" >&2; exit 1 ;;
esac
target="${COVE_ARCH:-$(uname -m)}-apple-macos14.0"
