cask "headroom" do
  version "0.2.2"
  sha256 "5d7e5ec855b4497e241604653119b5815726b6fda118edf59c364730be51d5cd"

  url "https://github.com/BuildBias/headroom/releases/download/v#{version}/headroom-#{version}-macos.tar.gz"
  name "Headroom"
  desc "Shows coding agents the memory, CPU, disk and battery left; queues heavy work"
  homepage "https://github.com/BuildBias/headroom"

  depends_on macos: :sonoma

  app "headroom-#{version}/Headroom.app"
  binary "#{appdir}/Headroom.app/Contents/Helpers/headroom"

  uninstall quit: "com.buildbias.headroom"

  zap trash: "~/Library/Preferences/com.buildbias.headroom.plist"

  caveats <<~EOS
    run: headroom install
  EOS
end
