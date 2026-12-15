cask "headroom" do
  version "0.2.1"
  sha256 "b941c1a1a483b45c69eab7c1d3440b608475befbc7ace2f873374836889d5503"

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
