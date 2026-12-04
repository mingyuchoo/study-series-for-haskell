module RuntimeEnvironmentTest (tests) where

import Data.Text (Text)
import Kernel.Provider qualified as Provider
import Protocol.RuntimeEnvironment qualified as RuntimeEnvironment
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

inherited :: [(Text, Text)]
inherited =
  [ ("PATH", "/usr/bin")
  , ("anthropic_api_key", "secret")
  , ("CLAUDE_CONFIG_DIR", "/home/me/.claude")
  , ("OPENAI_API_KEY", "x")
  ]

tests :: [TestTree]
tests =
  [ testCase "Antigravity profile removes Google keys" $
      assertEqual
        "antigravity"
        [("PATH", "/usr/bin")]
        ( RuntimeEnvironment.prepare
            Provider.Antigravity
            "/profile"
            [("PATH", "/usr/bin"), ("gemini_api_key", "secret"), ("OPENAI_API_KEY", "x")]
        )
  , testCase "Claude profile replaces credentials and home" $
      assertEqual
        "claude"
        [ ("PATH", "/usr/bin")
        , ("CLAUDE_CONFIG_DIR", "/profile")
        , ("DISABLE_AUTOUPDATER", "1")
        , ("DISABLE_UPDATES", "1")
        ]
        (RuntimeEnvironment.prepare Provider.Claude "/profile" inherited)
  , testCase "Codex profile removes OpenAI keys" $
      assertEqual
        "codex"
        [ ("PATH", "/usr/bin")
        , ("CODEX_HOME", "/profile")
        ]
        (RuntimeEnvironment.prepare Provider.Codex "/profile" inherited)
  , testCase "only listed variables are inherited" $
      assertEqual
        "codex"
        [ ("PATH", "/usr/bin")
        , ("https_proxy", "http://proxy")
        , ("LC_ALL", "ko_KR.UTF-8")
        , ("AWS_PROFILE", "dev")
        , ("CODEX_HOME", "/profile")
        ]
        ( RuntimeEnvironment.prepare
            Provider.Codex
            "/profile"
            [ ("PATH", "/usr/bin")
            , ("https_proxy", "http://proxy")
            , ("LC_ALL", "ko_KR.UTF-8")
            , ("GITHUB_TOKEN", "secret")
            , ("AWS_SECRET_ACCESS_KEY", "secret")
            , ("HASKELL_AGENT_PASS_ENV", "AWS_PROFILE, OPENAI_API_KEY")
            , ("AWS_PROFILE", "dev")
            , ("OPENAI_API_KEY", "x")
            ]
        )
  , testCase "the SSH agent socket is not handed to a runtime unless asked for" $ do
      let offered = [("PATH", "/usr/bin"), ("SSH_AUTH_SOCK", "/run/agent")]
          asked = offered <> [("HASKELL_AGENT_PASS_ENV", "SSH_AUTH_SOCK")]
      assertEqual
        "dropped"
        [("PATH", "/usr/bin")]
        (RuntimeEnvironment.prepare Provider.Antigravity "/profile" offered)
      assertEqual
        "passed on request"
        offered
        (RuntimeEnvironment.prepare Provider.Antigravity "/profile" asked)
      assertEqual
        "the same list serves checks"
        [("PATH", "/usr/bin")]
        (RuntimeEnvironment.reduced offered)
  ]
