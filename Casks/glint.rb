cask "glint" do
  version "0.2.0"
  sha256 "c3714bf95f92fe20f7d0b8cf5ea0ededbe36b9806aef797beb7f753958182deb"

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
