class OpencodeCli < Formula
  desc "Open-source AI coding agent CLI"
  homepage "https://opencode.ai"
  license "MIT"

  on_macos do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.7/opencode-darwin-arm64.zip"
      sha256 "d9e33dc8611784f98bfdf290a43fa3cd08c6c3da81e241bea583fe09c728ce51"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.7/opencode-darwin-x64.zip"
      sha256 "b13e35a091aa5660a878ec47f572665c954259de610bdcbbe8377f2a6ee9350c"
    end

    version "2.6.7"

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
      url "https://opencode.ai/files/bin/2.6.7/opencode-linux-arm64.tar.gz"
      sha256 "0dfa90d9c80b232d017b6d14432306e47ed491eb9e99efdf2a8c2b4e261ee184"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.7/opencode-linux-x64.tar.gz"
      sha256 "528ca8f31e1260ac12e3a1898227637fec5254fd0286f0b56dbe740b8ba87217"
    end

    version "2.6.7"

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
