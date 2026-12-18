class Opencode < Formula
  desc "Open-source AI coding agent desktop client"
  homepage "https://opencode.ai"
  license "MIT"

  on_macos do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.4/opencode-desktop-mac-arm64.zip"
      sha256 "3ecb13464c403b788472283ab3aea6cfb0feee217431ccd872cdc1cc48378518"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.4/opencode-desktop-mac-x64.zip"
      sha256 "10d2d57ba4e633bd208bda3b8e7722561bd268788eff8d006eb393730e46624a"
    end

    version "2.6.4"

    def install
      system "unzip", "-q", pkgfiles.first
      app = Dir["*.app"].first
      appdir.install app
    end
  end

  on_linux do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.4/opencode-desktop-linux-arm64.deb"
      sha256 "d2e7e55e8e39985de0b405662ef96ed9b7711270a8bd694ab4914425b9079dc6"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.4/opencode-desktop-linux-amd64.deb"
      sha256 "a78c13757363e961c85a11ca5550fae7ded5f4aa62de9b7a8b9ec9a910b2c011"
    end

    version "2.6.4"

    def install
      system "dpkg", "-x", pkgfiles.first, "."
      bin.install "usr/bin/opencode" if File.exist?("usr/bin/opencode")
    end
  end
end
