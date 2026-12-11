class Gh < Formula
  desc "GitHub's official command line tool"
  homepage "https://cli.github.com"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/cli/cli/releases/download/v2.107.0/gh_2.107.0_macOS_arm64.zip"
      sha256 "91e143fc21df77ec3130b7e68711f71075dd6aae330296f25fc8819a2f574fbe"
    end
    on_intel do
      url "https://github.com/cli/cli/releases/download/v2.107.0/gh_2.107.0_macOS_amd64.zip"
      sha256 "fdaeb8bc75e2af94ef5beb57723c9d7521e546070479dffa370f98de95f006be"
    end

    version "2.107.0"

    def install
      system "unzip", "-q", pkgfiles.first
      bin.install Dir["*/gh"].first
    end
  end

  on_linux do
    on_arm do
      url "https://github.com/cli/cli/releases/download/v2.107.0/gh_2.107.0_linux_armv6.deb"
      sha256 "d52be457e21092162d307e4ea91c6eb4bed85b50e6a6d1bd7fc56e94b3fd4bc6"
    end
    on_intel do
      url "https://github.com/cli/cli/releases/download/v2.107.0/gh_2.107.0_linux_amd64.deb"
      sha256 "eef63efde703127117947baa68b4b21d29b3959a839a5ff131bcbad5e1967ba2"
    end

    version "2.107.0"

    def install
      system "dpkg", "-x", pkgfiles.first, "."
      bin.install "usr/bin/gh"
    end
  end
end
