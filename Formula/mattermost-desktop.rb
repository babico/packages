class MattermostDesktop < Formula
  desc "Mattermost desktop application for team messaging"
  homepage "https://mattermost.com"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/mattermost/desktop/releases/download/v6.4.1/mattermost-desktop-6.4.1-mac-arm64.dmg"
      sha256 "e463bc949ec9a37a2f97885c32bc6f2c413d3bb87e6fd0b882ec2415220d6ea5"
    end
    on_intel do
      url "https://github.com/mattermost/desktop/releases/download/v6.4.1/mattermost-desktop-6.4.1-mac-x64.dmg"
      sha256 "ce3b3855cc3607e0342d0216e101f46da434c49ebc9b77df8967279eaa6819f8"
    end

    version "6.4.1"

    def install
      system "hdiutil", "attach", "-nobrowse", "-mountpoint", "#{var}/mount", pkgfiles.first
      mv "#{var}/mount/Mattermost.app", libexec
      system "hdiutil", "detach", "#{var}/mount"
      appdir.install libexec/"Mattermost.app"
    end
  end

  on_linux do
    url "https://github.com/mattermost/desktop/releases/download/v6.4.1/mattermost-desktop-6.4.1-linux-x86_64.rpm"
    sha256 "24d533a1c2da4fb6080d7983b488e947522720070f6687e7926b89579181b7a5"
    version "6.4.1"

    def install
      system "rpm2cpio #{pkgfiles.first} | cpio -idmv"
      bin.install "usr/bin/mattermost-desktop" if File.exist?("usr/bin/mattermost-desktop")
    end
  end
end
