module AuthorizationUrlTest (tests) where

import Data.Foldable (for_)
import Data.Text (Text)
import Data.Text qualified as Text
import Fixture qualified
import Kernel.Error qualified as Error
import Protocol.AuthorizationUrl qualified as AuthorizationUrl
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

claudeUrl :: Text
claudeUrl = "https://claude.com/cai/oauth/authorize?state=fixture"

tests :: [TestTree]
tests =
  [ testCase "extracts Claude link from terminal hyperlink" $
      assertEqual
        "url"
        (Just claudeUrl)
        ( AuthorizationUrl.claudeLoginUrl
            ("If browser did not open: \ESC]8;;" <> claudeUrl <> "\ESC\\" <> claudeUrl)
        )
  , testCase "skips bare schemes before the link" $
      assertEqual
        "url"
        (Just claudeUrl)
        (AuthorizationUrl.claudeLoginUrl ("Open https:// or " <> claudeUrl))
  , testCase "rejects untrusted Claude links"
      $ for_
        [ "https://evil.test/oauth/authorize"
        , "https://claude.ai/privacy"
        , "https://claude.ai:8443/oauth/authorize"
        , "https://user@claude.ai/oauth/authorize"
        , "http://claude.ai/oauth/authorize"
        , "https://claude.ai.evil.test/oauth/authorize"
        , "https://evil.test/?next=https://claude.ai/oauth/authorize"
        ]
      $ \candidate ->
        assertEqual (Text.unpack candidate) Nothing (AuthorizationUrl.claudeLoginUrl candidate)
  , testCase "accepts OpenAI sign-in origins"
      $ for_
        [ "https://auth.openai.com/authorize?state=x"
        , "https://auth.openai.com/codex/device"
        ]
      $ \url ->
        assertEqual (Text.unpack url) url (Fixture.ok (AuthorizationUrl.validateCodexUrl url))
  , testCase "rejects untrusted Codex URLs"
      $ for_
        [ "file:///secret"
        , "http://auth.openai.com/authorize"
        , "https://auth.openai.com.evil.test/"
        , "https://evil@auth.openai.com/"
        , "https://auth.openai.com:8443/"
        , "https://auth.openai.com/\nx"
        , "https://auth.openai.com\\@evil.test/"
        ]
      $ \url ->
        Fixture.checkError
          (Text.unpack url)
          (Error.LoginFailed "unexpected sign-in URL origin")
          (AuthorizationUrl.validateCodexUrl url)
  ]
