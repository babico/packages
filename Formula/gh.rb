class Gh < Formula
  desc "GitHub's official command line tool"
  homepage "https://cli.github.com"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/cli/cli/releases/download/v2.108.0/gh_2.108.0_macOS_arm64.zip"
      sha256 "1d64e18a3b08c9c22109179b4c7e71efee59851afdcf36a67f0dbedbb77dc509"
    end
    on_intel do
      url "https://github.com/cli/cli/releases/download/v2.108.0/gh_2.108.0_macOS_amd64.zip"
      sha256 "6cbee34b495083414c5d24539741b1cd0628ac96f8ee1007ca205f1a4a3f50c4"
    end

    version "2.108.0"

    def install
      system "unzip", "-q", pkgfiles.first
      bin.install Dir["*/gh"].first
    end
  end

  on_linux do
    on_arm do
      url "https://github.com/cli/cli/releases/download/v2.108.0/gh_2.108.0_linux_armv6.deb"
      sha256 "5260581d82409079b77fbd6dfb16e31566f57079fc7959cd0be27e915d2f357e"
    end
    on_intel do
      url "https://github.com/cli/cli/releases/download/v2.108.0/gh_2.108.0_linux_amd64.deb"
      sha256 "76a64c047e63e296c7dc193ec56918dd852b6da8f1dbeeab5e60eb1faed01b7f"
    end

    version "2.108.0"

    def install
      system "dpkg", "-x", pkgfiles.first, "."
      bin.install "usr/bin/gh"
    end
  end
end
