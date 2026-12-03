module ProviderTest (tests) where

import Data.Foldable (for_)
import Data.Text qualified as Text
import Kernel.Error qualified as Error
import Kernel.Provider qualified as Provider
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

tests :: [TestTree]
tests =
  [ testCase "names round trip" $
      for_ Provider.all $ \value ->
        assertEqual
          (Text.unpack (Provider.name value))
          (Just value)
          (Provider.ofText (Provider.name value))
  , testCase "chatgpt alias selects codex" $
      assertEqual "chatgpt" (Just Provider.Codex) (Provider.ofText "ChatGPT")
  , testCase "agy alias selects antigravity" $
      assertEqual "agy" (Just Provider.Antigravity) (Provider.ofText "AGY")
  , testCase "unknown name is rejected" $
      assertEqual "gemini" Nothing (Provider.ofText "gemini")
  , testCase "signed-out message names recovery command" $
      assertEqual
        "message"
        "ChatGPT / Codex is signed out; use /login to sign in"
        (Error.toMessage (Error.SignedOut Provider.Codex))
  ]
