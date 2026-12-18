class CodexCli < Formula
  desc "OpenAI Codex coding agent CLI"
  homepage "https://github.com/openai/codex"
  license "Apache-2.0"

  on_macos do
    on_arm do
      url "https://github.com/openai/codex/releases/download/rust-v0.179.0/codex-package-aarch64-apple-darwin.tar.gz"
      sha256 "f5ddaf7d46079c0129c96a7f338aaa45720dc01ff0c27354c211e7beeecc9333"
    end
    on_intel do
      url "https://github.com/openai/codex/releases/download/rust-v0.179.0/codex-package-x86_64-apple-darwin.tar.gz"
      sha256 "5010d99ff76640592280ef1a9af4b784ea7dd035baddca03894bc32892c03f61"
    end

    version "0.179.0"

    def install
      unless File.exist?("bin/codex")
        system "tar", "xzf", pkgfiles.first
      end
      libexec.install Dir["*"]
      bin.install_symlink libexec/"bin/codex"
      bin.install_symlink libexec/"bin/codex-code-mode-host" if File.exist?(libexec/"bin/codex-code-mode-host")
    end
  end

  on_linux do
    on_arm do
      url "https://github.com/openai/codex/releases/download/rust-v0.179.0/codex-package-aarch64-unknown-linux-musl.tar.gz"
      sha256 "2e03124a73bd05e332fca1d82beccdcdc05890ec3629fba919aa4044bec7d179"
    end
    on_intel do
      url "https://github.com/openai/codex/releases/download/rust-v0.179.0/codex-package-x86_64-unknown-linux-musl.tar.gz"
      sha256 "415bdd1152999b6d54c36986fb8f0b6fcf0ed6dfd1fdeab6f3137273cf1eb3cf"
    end

    version "0.179.0"

    def install
      unless File.exist?("bin/codex")
        system "tar", "xzf", pkgfiles.first
      end
      libexec.install Dir["*"]
      bin.install_symlink libexec/"bin/codex"
      bin.install_symlink libexec/"bin/codex-code-mode-host" if File.exist?(libexec/"bin/codex-code-mode-host")
    end
  end
end
