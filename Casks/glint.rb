cask "glint" do
  version "0.2.5"
  sha256 "6921f010185c88b1106309bd9098c34bd169790cdf0fb9dd19e0a8b8a3ab78f8"

  url "https://github.com/1xdali/Glint/releases/download/v#{version}/Glint-#{version}.dmg"
  name "Glint"
  desc "Native menu bar screenshot, annotation, OCR, and screen recording tool"
  homepage "https://github.com/1xdali/Glint"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "Glint.app"

  uninstall quit: "org.glint.capture"
end
