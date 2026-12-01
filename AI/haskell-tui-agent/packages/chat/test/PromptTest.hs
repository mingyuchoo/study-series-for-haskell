module PromptTest (tests) where

import Chat.Prompt (Prompt (Prompt))
import Chat.Prompt qualified as Prompt
import Data.Either (isRight)
import Data.Text (Text)
import Data.Text qualified as Text
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

prompt :: Maybe Text -> Text -> Prompt
prompt sessionId text = Prompt {text, sessionId, options = Prompt.defaultOptions}

accepted :: Prompt -> Bool
accepted = isRight . Prompt.validate

tests :: [TestTree]
tests =
  [ testCase "text limits are enforced" $ do
      assertEqual "blank" False (accepted (prompt Nothing " \n"))
      assertEqual
        "at limit"
        True
        (accepted (prompt Nothing (Text.replicate Prompt.maxTextBytes "x")))
      assertEqual
        "over limit"
        False
        (accepted (prompt Nothing (Text.replicate (Prompt.maxTextBytes + 1) "x")))
      assertEqual
        "multibyte over limit"
        False
        (accepted (prompt Nothing (Text.replicate (Prompt.maxTextBytes `div` 3 + 1) "가")))
  , testCase "session id limits are enforced" $ do
      assertEqual "empty" False (accepted (prompt (Just "") "hi"))
      assertEqual
        "at limit"
        True
        (accepted (prompt (Just (Text.replicate Prompt.maxSessionIdBytes "s")) "hi"))
      assertEqual
        "over limit"
        False
        (accepted (prompt (Just (Text.replicate (Prompt.maxSessionIdBytes + 1) "s")) "hi"))
  ]
