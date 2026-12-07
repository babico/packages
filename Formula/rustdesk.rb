class Rustdesk < Formula
  desc "Open-source remote desktop software"
  homepage "https://rustdesk.com"
  license "AGPL-3.0"

  on_macos do
    on_arm do
      url "https://github.com/rustdesk/rustdesk/releases/download/1.5.4/rustdesk-1.5.4-aarch64.dmg"
      sha256 "efac60042299af7e924c2fb0f1139cfee94bce05bd5e073a2e7cbc423af598ab"
    end
    on_intel do
      url "https://github.com/rustdesk/rustdesk/releases/download/1.5.4/rustdesk-1.5.4-x86_64.dmg"
      sha256 "cfeeefec7576a4a2c2ab1d438edbb83060121c5c35db462de021a938873a0a00"
    end

    version "1.5.4"

    def install
      system "hdiutil", "attach", "-nobrowse", "-mountpoint", "#{var}/mount", pkgfiles.first
      mv "#{var}/mount/RustDesk.app", libexec
      system "hdiutil", "detach", "#{var}/mount"
      appdir.install libexec/"RustDesk.app"
    end
  end

  on_linux do
    url "https://github.com/rustdesk/rustdesk/releases/download/1.5.4/rustdesk-1.5.4-x86_64.deb"
    sha256 "a211bbc1bc90c613fc337d3d93030f0e922a37bb6c53126f3a36a3c678f0a696"
    version "1.5.4"

    def install
      system "dpkg", "-x", pkgfiles.first, "."
      bin.install "usr/bin/rustdesk" if File.exist?("usr/bin/rustdesk")
    end
  end
end
