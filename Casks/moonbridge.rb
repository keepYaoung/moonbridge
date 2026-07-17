# Homebrew cask for moonbridge.
#
# Until tagged releases ship a prebuilt .app, install from source
# (see README "빌드 & 실행"). This cask targets the GitHub release
# artifact `moonbridge.app.zip` and must have its sha256 filled in per
# release. Usage once published:
#
#   brew install --cask keepYaoung/moonbridge/moonbridge
#
cask "moonbridge" do
  version "0.1.0"
  sha256 :no_check # replace with the release zip's sha256 when tagging

  url "https://github.com/keepYaoung/moonbridge/releases/download/v#{version}/moonbridge.app.zip"
  name "moonbridge"
  desc "Menu bar app unifying Sunshine, Moonlight and WireGuard"
  homepage "https://github.com/keepYaoung/moonbridge"

  depends_on formula: "headscale-cli"
  depends_on cask: "moonlight"

  app "moonbridge.app"

  caveats <<~EOS
    moonbridge manages Sunshine, which must be installed separately:
      brew install lizardbyte/homebrew/sunshine

    On first launch, grant Screen Recording and Accessibility permissions
    (menu → 진단 has shortcuts).
  EOS
end
