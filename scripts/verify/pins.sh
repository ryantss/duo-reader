# Pinned Homebrew formulae. Source this file, then call install_hinge or install_xcodegen.
# hinge 0.3.1 is artemnovichkov/homebrew-tap @ a6279e7a5118e595b3342791658586373f021ff7.
# xcodegen 2.49.0 is Homebrew/homebrew-core @ 151100cd2ba21066c0d4e7913b194a73f844db8c.
# The formula files under scripts/ci/homebrew are those commits, copied in so install
# does not follow a moving tap.

install_pinned_formula() {
  name="$1"
  version="$2"
  if command -v "$name" >/dev/null 2>&1 && "$name" --version 2>/dev/null | grep -q "$version"; then
    return 0
  fi
  tap="$(brew --repository)/Library/Taps/duoreader/homebrew-pins"
  mkdir -p "$tap/Formula"
  cp "$ROOT/scripts/ci/homebrew/${name}.rb" "$tap/Formula/${name}.rb"
  if [ ! -d "$tap/.git" ]; then
    git -C "$tap" init -q
  fi
  git -C "$tap" add "Formula/${name}.rb"
  git -C "$tap" -c user.email="duo-reader@localhost" -c user.name="duo-reader" commit -q -m "pin ${name} ${version}" || true
  HOMEBREW_NO_AUTO_UPDATE=1 brew uninstall --force "$name" >/dev/null 2>&1 || true
  HOMEBREW_NO_AUTO_UPDATE=1 brew install "duoreader/pins/${name}"
  "$name" --version | grep -q "$version"
}

install_hinge() {
  install_pinned_formula hinge 0.3.1
}

install_xcodegen() {
  install_pinned_formula xcodegen 2.49.0
}
