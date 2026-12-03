module PromptTest (tests) where

import Chat.Prompt (Prompt (Prompt))
import Chat.Prompt qualified as Prompt
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Either (isRight)
import Data.Text (Text)
import Data.Text qualified as Text
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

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
  , testCase "session and model IDs cannot be read as options" $ do
      let withModel model = (prompt Nothing "hi") {Prompt.options = Prompt.defaultOptions {Prompt.model = model}}
      assertEqual
        "session like an option"
        False
        (accepted (prompt (Just "--dangerously-skip-permissions") "hi"))
      assertEqual "session with a space" False (accepted (prompt (Just "abc def") "hi"))
      assertEqual
        "session with a control character"
        False
        (accepted (prompt (Just "abc\ESC[2J") "hi"))
      assertEqual
        "ordinary session"
        True
        (accepted (prompt (Just "0199a213-81c0-7800-8aa1-bbab2a035a53") "hi"))
      assertEqual "model like an option" False (accepted (withModel (Just "--resume")))
      assertEqual "ordinary model" True (accepted (withModel (Just "claude-opus-4-1[1m]")))
      assertEqual "default model" True (accepted (withModel Nothing))
  , testCase "instructions combine the system prompt and the reply format" $ do
      let options custom replyFormat =
            Prompt.defaultOptions {Prompt.systemPrompt = custom, Prompt.replyFormat}
          org = ReplyFormat.instruction ReplyFormat.Org
      assertEqual "nothing" Nothing (Prompt.instructions (options Nothing ReplyFormat.Markdown))
      assertEqual
        "custom only"
        (Just "Be brief.")
        (Prompt.instructions (options (Just "Be brief.") ReplyFormat.Markdown))
      assertEqual "format only" org (Prompt.instructions (options Nothing ReplyFormat.Org))
      assertEqual
        "both"
        (("Be brief.\n\n" <>) <$> org)
        (Prompt.instructions (options (Just "Be brief.") ReplyFormat.Org))
      assertBool "org is named" (maybe False ("Org-mode" `Text.isInfixOf`) org)
  , testCase "system prompt limits are enforced" $ do
      let withSystem text =
            (prompt Nothing "hi")
              { Prompt.options = Prompt.defaultOptions {Prompt.systemPrompt = text}
              }
      assertEqual "none" True (accepted (withSystem Nothing))
      assertEqual "ordinary" True (accepted (withSystem (Just "- Answer in Korean.")))
      assertEqual "blank" False (accepted (withSystem (Just " \n")))
      assertEqual "nul" False (accepted (withSystem (Just "a\NULb")))
      assertEqual
        "at limit"
        True
        (accepted (withSystem (Just (Text.replicate Prompt.maxSystemPromptBytes "x"))))
      assertEqual
        "over limit"
        False
        (accepted (withSystem (Just (Text.replicate (Prompt.maxSystemPromptBytes + 1) "x"))))
  , testCase "standing instructions come before the turn's own" $ do
      let turn given =
            (prompt Nothing "hi")
              { Prompt.options = Prompt.defaultOptions {Prompt.systemPrompt = given}
              }
          combined standing given =
            (Prompt.withStandingInstructions standing (turn given)).options.systemPrompt
      assertEqual "both" (Just "profile\n\nturn") (combined (Just "profile") (Just "turn"))
      assertEqual "profile only" (Just "profile") (combined (Just "profile") Nothing)
      assertEqual "turn only" (Just "turn") (combined Nothing (Just "turn"))
      assertEqual "neither" Nothing (combined Nothing Nothing)
  ]
