class Opencode < Formula
  desc "Open-source AI coding agent desktop client"
  homepage "https://opencode.ai"
  license "MIT"

  on_macos do
    on_arm do
      url "https://opencode.ai/files/bin/2.7.0/opencode-desktop-mac-arm64.zip"
      sha256 "0b5defbacda6f0abb482a9ccf1f2aa725c3ea67c844f8ee4072634884bb1beee"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.7.0/opencode-desktop-mac-x64.zip"
      sha256 "87459f93e78ae2b2b8e12e3eae506417eb52efdc52ad6ae9b7b64bfcf2549baf"
    end

    version "2.7.0"

    def install
      system "unzip", "-q", pkgfiles.first
      app = Dir["*.app"].first
      appdir.install app
    end
  end

  on_linux do
    on_arm do
      url "https://opencode.ai/files/bin/2.7.0/opencode-desktop-linux-arm64.deb"
      sha256 "665905a35e84307d78c10a4394229742fde87798d0ad07b03d7063121d724573"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.7.0/opencode-desktop-linux-amd64.deb"
      sha256 "91dabb70d54d4887b5c7f693d7dcdf5ecae32eb41dcb1ee5bc9e5fbbcd4bfc77"
    end

    version "2.7.0"

    def install
      system "dpkg", "-x", pkgfiles.first, "."
      bin.install "usr/bin/opencode" if File.exist?("usr/bin/opencode")
    end
  end
end
