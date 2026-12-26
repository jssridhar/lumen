cask "lumen" do
  version "1.1.0"
  sha256 :no_check # Replace with the SHA-256 from Lumen-v#{version}-arm64.dmg.sha256 after publishing the release

  url "https://github.com/jssridhar/lumen/releases/download/v#{version}/Lumen-v#{version}-arm64.dmg"
  name "Lumen"
  desc "Menu bar monitor for AI coding tool usage, cost, speed, and Mac system health"
  homepage "https://uselumen.app/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"

  app "Lumen.app"

  # Lumen is ad-hoc signed without an Apple Developer ID, so clear the download quarantine flag on install.
  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/Lumen.app"],
                   sudo: false
  end

  zap trash: [
    "~/Library/Application Support/app.uselumen.lumen",
    "~/Library/Group Containers/group.app.uselumen.lumen",
    "~/Library/Preferences/app.uselumen.lumen.plist",
  ]
end
