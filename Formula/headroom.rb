class Headroom < Formula
  desc "Shows coding agents the memory, CPU, disk and battery left; queues heavy work"
  homepage "https://github.com/BuildBias/headroom"
  url "https://github.com/BuildBias/headroom/releases/download/v0.2.1/headroom-0.2.1-macos.tar.gz"
  sha256 "b941c1a1a483b45c69eab7c1d3440b608475befbc7ace2f873374836889d5503"
  license "MIT"

  depends_on :macos

  def install
    libexec.install "bin", "hooks"
    (bin/"headroom").write_env_script libexec/"bin/headroom", HEADROOM_ROOT: opt_libexec
  end

  def caveats
    <<~EOS
      Add the hooks to Claude Code and Codex:
        headroom install
    EOS
  end

  test do
    assert_match(/go|light|stop/, shell_output("#{bin}/headroom status"))
  end
end
