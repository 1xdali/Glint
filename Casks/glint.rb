cask "glint" do
  version "0.2.2"
  sha256 "c9f3476851f9ef830f728c7b6fbfb4ffb8be514ddb97005c9da7f64d5205d856"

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
