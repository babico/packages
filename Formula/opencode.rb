class Opencode < Formula
  desc "Open-source AI coding agent desktop client"
  homepage "https://opencode.ai"
  license "MIT"

  on_macos do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.6/opencode-desktop-mac-arm64.zip"
      sha256 "20af1d334cabf606299df88e18bd460328e5a5eee0e3f6ac34af21cd7edd197d"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.6/opencode-desktop-mac-x64.zip"
      sha256 "627f71551e728a99124491b4629edbfd0bd19a5c585a223a4e8a6ac3f126676e"
    end

    version "2.6.6"

    def install
      system "unzip", "-q", pkgfiles.first
      app = Dir["*.app"].first
      appdir.install app
    end
  end

  on_linux do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.6/opencode-desktop-linux-arm64.deb"
      sha256 "5aa1540be3658a0d4a89bfd71e9469e214bfc18508b14b637e4bd4d47fe2c031"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.6/opencode-desktop-linux-amd64.deb"
      sha256 "be39967703c866ae75b9fe7cb30be967316b3bba93a506536f5f57f13e3fc98a"
    end

    version "2.6.6"

    def install
      system "dpkg", "-x", pkgfiles.first, "."
      bin.install "usr/bin/opencode" if File.exist?("usr/bin/opencode")
    end
  end
end
