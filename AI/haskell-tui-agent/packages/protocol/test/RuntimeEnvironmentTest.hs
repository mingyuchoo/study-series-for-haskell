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
        [("PATH", "/usr/bin"), ("OPENAI_API_KEY", "x")]
        ( RuntimeEnvironment.prepare
            Provider.Antigravity
            "/profile"
            [("PATH", "/usr/bin"), ("gemini_api_key", "secret"), ("OPENAI_API_KEY", "x")]
        )
  , testCase "Claude profile replaces credentials and home" $
      assertEqual
        "claude"
        [ ("PATH", "/usr/bin")
        , ("OPENAI_API_KEY", "x")
        , ("CLAUDE_CONFIG_DIR", "/profile")
        , ("DISABLE_AUTOUPDATER", "1")
        , ("DISABLE_UPDATES", "1")
        ]
        (RuntimeEnvironment.prepare Provider.Claude "/profile" inherited)
  , testCase "Codex profile removes OpenAI keys" $
      assertEqual
        "codex"
        [ ("PATH", "/usr/bin")
        , ("anthropic_api_key", "secret")
        , ("CLAUDE_CONFIG_DIR", "/home/me/.claude")
        , ("CODEX_HOME", "/profile")
        ]
        (RuntimeEnvironment.prepare Provider.Codex "/profile" inherited)
  ]
