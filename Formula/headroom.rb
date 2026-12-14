class Headroom < Formula
  desc "Shows coding agents the memory, CPU, disk and battery left; queues heavy work"
  homepage "https://github.com/BuildBias/headroom"
  url "https://github.com/BuildBias/headroom/releases/download/v0.1.0/headroom-0.1.0-macos.tar.gz"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"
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
