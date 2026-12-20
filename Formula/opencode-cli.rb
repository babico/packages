class OpencodeCli < Formula
  desc "Open-source AI coding agent CLI"
  homepage "https://opencode.ai"
  license "MIT"

  on_macos do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.6/opencode-darwin-arm64.zip"
      sha256 "bb743972e90a818371c432e7076646b7fb2872b94c8b3ebd31717de4c636253d"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.6/opencode-darwin-x64.zip"
      sha256 "2a428599e550cfd22b70a761c16d06b83f3e77f60ff6e136457e9bff33131caa"
    end

    version "2.6.6"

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
      url "https://opencode.ai/files/bin/2.6.6/opencode-linux-arm64.tar.gz"
      sha256 "503b9673ef2d38ff0ac9253388b9eb51a239d7d11af2fc8388d9872e0a67bba2"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.6/opencode-linux-x64.tar.gz"
      sha256 "66c939505a2f03124afbe472501be419ab12c41458563ae09932c8bc6aa5072e"
    end

    version "2.6.6"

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
