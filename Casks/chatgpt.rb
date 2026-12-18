cask "chatgpt" do
  version :latest
  sha256 :no_check

  url "https://persistent.oaistatic.com/codex-app-prod/ChatGPT.dmg"
  name "ChatGPT"
  desc "OpenAI ChatGPT desktop app with Codex"
  homepage "https://developers.openai.com/codex/app"

  app "ChatGPT.app"
end
