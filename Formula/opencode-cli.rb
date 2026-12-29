class OpencodeCli < Formula
  desc "Open-source AI coding agent CLI"
  homepage "https://opencode.ai"
  license "MIT"

  on_macos do
    on_arm do
      url "https://opencode.ai/files/bin/2.7.0/opencode-darwin-arm64.zip"
      sha256 "241b846a3008c6b5ca091f50d9cedcfcebd21b298d51e9b83c451bb2821a055c"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.7.0/opencode-darwin-x64.zip"
      sha256 "d6de7ff9c2d230d1db7b0ef7be6b94c586c6bf88c719b9b2c35be849b8781061"
    end

    version "2.7.0"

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
      url "https://opencode.ai/files/bin/2.7.0/opencode-linux-arm64.tar.gz"
      sha256 "15ed34ebf68256a86b808ccbd99d32e9ab654186487c06d8199acb662edb498a"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.7.0/opencode-linux-x64.tar.gz"
      sha256 "da3079ad0a80fa2c4c751ac5a14e1d6f7877f2529cbc417a039fe563e7171c60"
    end

    version "2.7.0"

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
