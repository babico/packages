class Opencode < Formula
  desc "Open-source AI coding agent desktop client"
  homepage "https://opencode.ai"
  license "MIT"

  on_macos do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.7/opencode-desktop-mac-arm64.zip"
      sha256 "a285b0b404f34ae25abd31855878fc21e727af3785dc80cb9e7d37903834a8ac"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.7/opencode-desktop-mac-x64.zip"
      sha256 "d6fe61a87eb99a2925c1bf6d8b183c7bdd441b9166757788aebcff29b02ebcbb"
    end

    version "2.6.7"

    def install
      system "unzip", "-q", pkgfiles.first
      app = Dir["*.app"].first
      appdir.install app
    end
  end

  on_linux do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.7/opencode-desktop-linux-arm64.deb"
      sha256 "cc5722fa87ee6aadd6cab9f82905b7421f2409261ece9bf587d545bb93f4ffc5"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.7/opencode-desktop-linux-amd64.deb"
      sha256 "f328f3c9c6653a03705f5e2eb962e98198183f3320816abe133cd9c8b94b0d0e"
    end

    version "2.6.7"

    def install
      system "dpkg", "-x", pkgfiles.first, "."
      bin.install "usr/bin/opencode" if File.exist?("usr/bin/opencode")
    end
  end
end
