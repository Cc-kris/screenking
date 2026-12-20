# Homebrew cask template, filled at release: the Release workflow sets `version`
# and `sha256` (the SHA-256 of ScreenKing-macOS.dmg as listed in SHA256SUMS) and
# attaches the filled freefall.rb to the release. The zero placeholder below
# never matches a real download, so an unfilled cask fails closed.
cask "screenking" do
  version "0.0.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/Cc-kris/screenking/releases/download/v#{version}/ScreenKing-macOS.dmg",
      verified: "github.com/Cc-kris/screenking/"
  name "ScreenKing"
  desc "Open-source voice and screen agent that clicks and types in your apps"
  homepage "https://github.com/Cc-kris/screenking/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"

  app "ScreenKing.app"

  zap trash: [
    "~/.config/screenking",
    "~/.screenking",
    "~/Library/Application Support/ScreenKing",
    "~/Library/Logs/ScreenKing",
    "~/Library/Preferences/ai.freefall.app.plist",
  ]

  caveats <<~EOS
    ScreenKing is not notarized yet. The first time you open it, macOS blocks it:
    open System Settings > Privacy & Security and click Open Anyway.
  EOS
end
