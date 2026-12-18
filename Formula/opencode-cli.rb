class OpencodeCli < Formula
  desc "Open-source AI coding agent CLI"
  homepage "https://opencode.ai"
  license "MIT"

  on_macos do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.4/opencode-darwin-arm64.zip"
      sha256 "48cf893a28a3df18c03a541a2174dfe35fd0cdb316ceb841544500bcfaafc197"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.4/opencode-darwin-x64.zip"
      sha256 "f96d1a9c8db1c083edcff77414a8ff401449d66f388a817d3492eca99da63a18"
    end

    version "2.6.4"

    def install
      if File.exist?("opencode")
        bin.install "opencode"
      else
        system "unzip", "-q", pkgfiles.first
        bin.install "opencode"
      end
    end
  end

  on_linux do
    on_arm do
      url "https://opencode.ai/files/bin/2.6.4/opencode-linux-arm64.tar.gz"
      sha256 "14416c34a8b777a9f4f1631eb17b6c4d075c0c7b9a715d45eb7782217437af19"
    end
    on_intel do
      url "https://opencode.ai/files/bin/2.6.4/opencode-linux-x64.tar.gz"
      sha256 "df2551f1e95cb7f2a2582643303693faf09d0cda16689d5f9f7b1ff380bdd170"
    end

    version "2.6.4"

    def install
      if File.exist?("opencode")
        bin.install "opencode"
      else
        system "tar", "xzf", pkgfiles.first
        bin.install "opencode"
      end
    end
  end
end
