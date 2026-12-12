class Tixati < Formula
  desc "Feature-rich BitTorrent client"
  homepage "https://tixati.com"
  license "Freeware"

  disable! if OS.mac?

  url "https://download.tixati.com/tixati_3.45-1_amd64.deb"
  sha256 "16a02ddcf59dbf2ccb10185de32288cb0c6646c620f1bb71e20e519c3a1910a9"
  version "3.45"

  def install
    system "dpkg", "-x", pkgfiles.first, "."
    bin.install "usr/bin/tixati" if File.exist?("usr/bin/tixati")
  end
end
