class CodexCli < Formula
  desc "OpenAI Codex coding agent CLI"
  homepage "https://github.com/openai/codex"
  license "Apache-2.0"

  on_macos do
    on_arm do
      url "https://github.com/openai/codex/releases/download/rust-v0.180.0/codex-package-aarch64-apple-darwin.tar.gz"
      sha256 "5f97f7d00c22de7823bfd2da5561a0f76c444749b7b0917fd6ffaa33831934b1"
    end
    on_intel do
      url "https://github.com/openai/codex/releases/download/rust-v0.180.0/codex-package-x86_64-apple-darwin.tar.gz"
      sha256 "e3f772f590c2faf3bfee44c96b3c24f6491cc5b142356a32a567110afede27de"
    end

    version "0.180.0"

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
      url "https://github.com/openai/codex/releases/download/rust-v0.180.0/codex-package-aarch64-unknown-linux-musl.tar.gz"
      sha256 "bb96fb69894e0047233cb116a231cb14048c48245dd3a78cc4133925e5c580d8"
    end
    on_intel do
      url "https://github.com/openai/codex/releases/download/rust-v0.180.0/codex-package-x86_64-unknown-linux-musl.tar.gz"
      sha256 "2cb8bcc392ab7d5a18e767bbd7350fbd88d499ada25d6ba7baaf33dc10b70cb2"
    end

    version "0.180.0"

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
