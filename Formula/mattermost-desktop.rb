class MattermostDesktop < Formula
  desc "Mattermost desktop application for team messaging"
  homepage "https://mattermost.com"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/mattermost/desktop/releases/download/v6.4.3/mattermost-desktop-6.4.3-mac-arm64.dmg"
      sha256 "d72b05a758da0c65be57f3db1d01960a56ad55f51e853a494bb75ee99b92dca1"
    end
    on_intel do
      url "https://github.com/mattermost/desktop/releases/download/v6.4.3/mattermost-desktop-6.4.3-mac-x64.dmg"
      sha256 "c4e1f530cf30caf536361126cb44a606e64b2947717d3a18c41e18029bd8d6df"
    end

    version "6.4.3"

    def install
      system "hdiutil", "attach", "-nobrowse", "-mountpoint", "#{var}/mount", pkgfiles.first
      mv "#{var}/mount/Mattermost.app", libexec
      system "hdiutil", "detach", "#{var}/mount"
      appdir.install libexec/"Mattermost.app"
    end
  end

  on_linux do
    url "https://github.com/mattermost/desktop/releases/download/v6.4.3/mattermost-desktop-6.4.3-linux-x86_64.rpm"
    sha256 "79580c064de7d1588612a66636e10cd0374d10fd9a8dc102bb0f55ffca6e3e22"
    version "6.4.3"

    def install
      system "rpm2cpio #{pkgfiles.first} | cpio -idmv"
      bin.install "usr/bin/mattermost-desktop" if File.exist?("usr/bin/mattermost-desktop")
    end
  end
end
