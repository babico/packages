class Matty < Formula
  desc "Native Mattermost desktop client"
  homepage "https://karyalabs.dev/matty/"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/karyalabs/matty/releases/download/v1.8.1/Matty-1.8.1-macos-universal.zip"
      sha256 "c9bf63aa02770f3506b29aa21ab0434f3b6af53658766ceb66e62b5144071449"
    end
    on_intel do
      url "https://github.com/karyalabs/matty/releases/download/v1.8.1/Matty-1.8.1-macos-universal.zip"
      sha256 "c9bf63aa02770f3506b29aa21ab0434f3b6af53658766ceb66e62b5144071449"
    end

    version "1.8.1"

    def install
      system "unzip", "-q", pkgfiles.first
      app = Dir["*.app"].first
      appdir.install app
    end
  end

  on_linux do
    on_intel do
      url "https://github.com/karyalabs/matty/releases/download/v1.8.1/matty_1.8.1_amd64.deb"
      sha256 "9ceecf404b511b4dbc9138e59bb1f96d5f1d5914cb78c4ae5f7f01e2e118837d"
    end

    version "1.8.1"

    def install
      system "dpkg", "-x", pkgfiles.first, "."
      bin.install "usr/bin/matty"
    end
  end
end
