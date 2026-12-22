cask "headroom" do
  version "0.3.12"
  sha256 "2fa5e543f9e3452352fcf837710efe0eed78535b52910e5e8c750b98af04a607"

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
