class Opencode < Formula
  desc "Open-source AI coding agent desktop client"
  homepage "https://opencode.ai"
  license "MIT"

  on_macos do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.5/opencode-desktop-mac-arm64.zip"
      sha256 "d27b1f647acba025e70555a4cd32ed05b405f00b4ec5ecf6e181fd3258672a1c"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.5/opencode-desktop-mac-x64.zip"
      sha256 "a56e657696d1d6d599e9c2ce0b378c7a496e7da5578581871334329d2280b88f"
    end

    version "2.6.5"

    def install
      system "unzip", "-q", pkgfiles.first
      app = Dir["*.app"].first
      appdir.install app
    end
  end

  on_linux do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.5/opencode-desktop-linux-arm64.deb"
      sha256 "b0d3b3e18550faaccfabe300e066b7b7361c48e70b7caf3f2b4d19a063dd9e77"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.5/opencode-desktop-linux-amd64.deb"
      sha256 "560b1c5be8e11e9564a8a824bd5def0e96f0cec218bbd4b1e8203055ade458a0"
    end

    version "2.6.5"

    def install
      system "dpkg", "-x", pkgfiles.first, "."
      bin.install "usr/bin/opencode" if File.exist?("usr/bin/opencode")
    end
  end
end
