# Homebrew cask of Notchestra, for a tap (github.com/<dono>/homebrew-notchestra, Casks/notchestra.rb).
# scripts/release.sh writes dist/notchestra.rb with the version and the sha256 of the DMG it built,
# and with NOTCHESTRA_RELEASE_URL in release_url when it is set. See docs/LANCAMENTO.md.
cask "notchestra" do
  version "0.1.0"
  sha256 :no_check

  # Where the DMG of each version is published, without the file name. The default is the GitHub
  # release of the version (tag v<version>) in the project's repository.
  release_url = "https://github.com/bcampelo/notchestra/releases/download/v#{version}"

  url "#{release_url}/Notchestra-#{version}.dmg"
  name "Notchestra"
  desc "Coordinates AI coding agent CLIs from the notch"
  homepage "https://github.com/bcampelo/notchestra"

  depends_on macos: ">= :sonoma"

  app "Notchestra.app"

  zap trash: [
    "~/Library/Application Support/Notchestra",
    "~/Library/Preferences/dev.notchestra.Notchestra.plist",
  ]
end
