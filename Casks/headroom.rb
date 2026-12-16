cask "headroom" do
  version "0.3.5"
  sha256 "3f9893761d7c512b3c71ee96712ab8d6b5cc0bd6aafc37e28b1d65dc6117a7cc"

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
