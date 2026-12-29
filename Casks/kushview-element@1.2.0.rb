cask "kushview-element@1.2.0" do
  version "1.2.0"
  sha256 "3a9e0d8ba828aed74f6b1a85b21fa7195d87919f7cd826286b64cd1681598ee3"

  url "https://github.com/mac-music/homebrew-element/releases/download/#{version}/element-#{version}-macos-universal.zip"
  name "Kushview Element"
  desc "Modular audio plugin host (VST/VST3/AU/LV2/CLAP)"
  homepage "https://kushview.net/element/"

  depends_on :macos

  app "Element.app"
end
