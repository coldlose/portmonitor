# Homebrew cask for a personal tap (github.com/OWNER/homebrew-tap → Casks/portmonitor.rb).
# Users install with:  brew install --cask OWNER/tap/portmonitor
#
# On each release, update `version` and `sha256` (printed by `./build.sh --zip`).
cask "portmonitor" do
  version "0.1.0"
  sha256 "REPLACE_WITH_SHA256_OF_ZIP"

  url "https://github.com/OWNER/portmonitor/releases/download/v#{version}/PortMonitor-#{version}.zip"
  name "PortMonitor"
  desc "Menu bar app that shows and stops local dev server ports"
  homepage "https://github.com/OWNER/portmonitor"

  depends_on macos: ">= :ventura"

  app "PortMonitor.app"

  zap trash: [
    "~/.config/portmonitor",
    "~/Library/Preferences/io.github.portmonitor.PortMonitor.plist",
  ]

  caveats <<~EOS
    PortMonitor is ad-hoc signed and not notarized.
    If macOS refuses to open it, run:
      xattr -dr com.apple.quarantine "#{appdir}/PortMonitor.app"
  EOS
end
