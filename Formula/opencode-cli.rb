class OpencodeCli < Formula
  desc "Open-source AI coding agent CLI"
  homepage "https://opencode.ai"
  license "MIT"

  on_macos do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.5/opencode-darwin-arm64.zip"
      sha256 "a382e36fb99b01ef514c3320f570344c0ab40afbea54489eee70b8387e485081"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.5/opencode-darwin-x64.zip"
      sha256 "3f519c538615d02f78118a869d4ab048713056c8f2da3a551ad7073386eabf14"
    end

    version "2.6.5"

    def install
      if File.exist?("opencode")
        bin.install "opencode"
      else
        system "unzip", "-q", pkgfiles.first
        bin.install "opencode"
      end
    end
  end

  on_linux do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.5/opencode-linux-arm64.tar.gz"
      sha256 "4e0eff937a94ea45a354ad91b8de361893e339b6dd8ee75551f2f4ced71bcb00"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.5/opencode-linux-x64.tar.gz"
      sha256 "cf5c94301005eb2691aa526a1fb5f2295ad87cea960b8c10af1efa3e0857c668"
    end

    version "2.6.5"

    def install
      if File.exist?("opencode")
        bin.install "opencode"
      else
        system "tar", "xzf", pkgfiles.first
        bin.install "opencode"
      end
    end
  end
end
