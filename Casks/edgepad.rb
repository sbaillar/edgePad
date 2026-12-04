cask "edgepad" do
  version "0.4.0"
  sha256 "e989c50f57216616b30b67f30a6bbfce7f4532c7b9d68fee9b650ae16e1be7ce"

  url "https://github.com/sbaillar/edgePad/releases/download/v#{version}/EdgePad-#{version}.zip"
  name "EdgePad"
  desc "Trackpad edge gestures: volume, brightness, media, mic mute and meeting controls"
  homepage "https://github.com/sbaillar/edgePad"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :sonoma

  app "EdgePad.app"

  zap trash: [
    "~/Library/Application Support/EdgePad",
  ]

  caveats <<~EOS
    EdgePad is signed with its own certificate and is not notarized by Apple, so macOS
    blocks the first launch. Open EdgePad once, then choose
    System Settings > Privacy & Security > Open Anyway.

    It also needs Accessibility access (System Settings > Privacy & Security >
    Accessibility). EdgePad updates itself; the permission carries over.
  EOS
end
