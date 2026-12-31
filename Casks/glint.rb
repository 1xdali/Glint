cask "glint" do
  version "0.2.8"
  sha256 "e25978fac2f588748a69029e4e2e6e9159bade570ea2c42703a2b89166e34eea"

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
