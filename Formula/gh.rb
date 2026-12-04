class Gh < Formula
  desc "GitHub's official command line tool"
  homepage "https://cli.github.com"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/cli/cli/releases/download/v2.106.1/gh_2.106.1_macOS_arm64.zip"
      sha256 "629e8b6ea3d0e915091e65ef6477515c839885eba7c188383dc8773702c746d1"
    end
    on_intel do
      url "https://github.com/cli/cli/releases/download/v2.106.1/gh_2.106.1_macOS_amd64.zip"
      sha256 "58e9120d5a62718d5e9f467478e58177fe27a5764c421181742bcd10d961a5ba"
    end

    version "2.106.1"

    def install
      system "unzip", "-q", pkgfiles.first
      bin.install Dir["*/gh"].first
    end
  end

  on_linux do
    on_arm do
      url "https://github.com/cli/cli/releases/download/v2.106.1/gh_2.106.1_linux_armv6.deb"
      sha256 "e75e76349ab09f206322289340125316a393354e0915df6083a99649159084bc"
    end
    on_intel do
      url "https://github.com/cli/cli/releases/download/v2.106.1/gh_2.106.1_linux_amd64.deb"
      sha256 "a59bff59fb9652db1047e4574d0cdfb8be907fbc46921edea60555b3a43abcf8"
    end

    version "2.106.1"

    def install
      system "dpkg", "-x", pkgfiles.first, "."
      bin.install "usr/bin/gh"
    end
  end
end
