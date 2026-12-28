cask "headroom" do
  version "0.3.24"
  sha256 "ae46b5eaa9beebda6c9a819ae2017183e2a85183e5d8791fa37de1db6bff7176"

  url "https://github.com/BuildBias/headroom/releases/download/v#{version}/headroom-#{version}-macos.tar.gz"
  name "Headroom"
  desc "Shows coding agents the memory, CPU, disk and battery left; queues heavy work"
  homepage "https://github.com/BuildBias/headroom"

  depends_on macos: :sonoma

  app "headroom-#{version}/Headroom.app"
  binary "#{appdir}/Headroom.app/Contents/Helpers/headroom"

  uninstall quit: "com.buildbias.headroom"

  zap trash: [
    "~/Library/Application Support/Headroom",
    "~/Library/Caches/com.buildbias.headroom",
    "~/Library/HTTPStorages/com.buildbias.headroom",
    "~/Library/Preferences/com.buildbias.headroom.plist",
    "~/Library/Saved Application State/com.buildbias.headroom.savedState",
    "~/Library/WebKit/com.buildbias.headroom",
  ]

  caveats <<~EOS
    run: headroom install
  EOS
end
