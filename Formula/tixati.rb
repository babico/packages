class Tixati < Formula
  desc "Feature-rich BitTorrent client"
  homepage "https://tixati.com"
  license "Freeware"

  disable! if OS.mac?

  url "https://download.tixati.com/tixati_3.46-1_amd64.deb"
  sha256 "ca04295a4162d45893db71ae9c980817d09a425730bd84b88bfc471e7c466654"
  version "3.46"

  def install
    system "dpkg", "-x", pkgfiles.first, "."
    bin.install "usr/bin/tixati" if File.exist?("usr/bin/tixati")
  end
end
