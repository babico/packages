class Rustdesk < Formula
  desc "Open-source remote desktop software"
  homepage "https://rustdesk.com"
  license "AGPL-3.0"

  on_macos do
    on_arm do
      url "https://github.com/rustdesk/rustdesk/releases/download/1.5.5/rustdesk-1.5.5-aarch64.dmg"
      sha256 "9ba7e31579d205f8e45aa2701f476f0bd42800f816a98167adec51202c98eb0a"
    end
    on_intel do
      url "https://github.com/rustdesk/rustdesk/releases/download/1.5.5/rustdesk-1.5.5-x86_64.dmg"
      sha256 "394f9951c073bc5c6e26a99fe91da84f97287fb4ba933f626bd1afeb90a0120c"
    end

    version "1.5.5"

    def install
      system "hdiutil", "attach", "-nobrowse", "-mountpoint", "#{var}/mount", pkgfiles.first
      mv "#{var}/mount/RustDesk.app", libexec
      system "hdiutil", "detach", "#{var}/mount"
      appdir.install libexec/"RustDesk.app"
    end
  end

  on_linux do
    on_arm do
      url "https://github.com/rustdesk/rustdesk/releases/download/1.5.5/rustdesk-1.5.5-aarch64.deb"
      sha256 "3d9e5f106b7844a306f6b7041075c47510693b62b3aff3b37d69edb99e5d2520"
    end
    on_intel do
      url "https://github.com/rustdesk/rustdesk/releases/download/1.5.5/rustdesk-1.5.5-x86_64.deb"
      sha256 "351ad84e10042e061170287ef5332c9fd8d2c8a41596441ea1fefbc452f4f26f"
    end

    version "1.5.5"

    def install
      system "dpkg", "-x", pkgfiles.first, "."
      bin.install "usr/bin/rustdesk" if File.exist?("usr/bin/rustdesk")
    end
  end
end
