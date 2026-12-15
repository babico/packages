class MattermostDesktop < Formula
  desc "Mattermost desktop application for team messaging"
  homepage "https://mattermost.com"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/mattermost/desktop/releases/download/v6.4.2/mattermost-desktop-6.4.2-mac-arm64.dmg"
      sha256 "20b7e3c7b4e1b1ec156317191138ca843ebb01cdc12276ead48e8efe71933940"
    end
    on_intel do
      url "https://github.com/mattermost/desktop/releases/download/v6.4.2/mattermost-desktop-6.4.2-mac-x64.dmg"
      sha256 "b34b29218c90d8e15b1602502dced5c31da2fb2318caf59f9bda4b9704ed9512"
    end

    version "6.4.2"

    def install
      system "hdiutil", "attach", "-nobrowse", "-mountpoint", "#{var}/mount", pkgfiles.first
      mv "#{var}/mount/Mattermost.app", libexec
      system "hdiutil", "detach", "#{var}/mount"
      appdir.install libexec/"Mattermost.app"
    end
  end

  on_linux do
    url "https://github.com/mattermost/desktop/releases/download/v6.4.2/mattermost-desktop-6.4.2-linux-x86_64.rpm"
    sha256 "9174854581c127bda894cd2aa356cafca6cb1c38159809fd16399df72a488395"
    version "6.4.2"

    def install
      system "rpm2cpio #{pkgfiles.first} | cpio -idmv"
      bin.install "usr/bin/mattermost-desktop" if File.exist?("usr/bin/mattermost-desktop")
    end
  end
end
