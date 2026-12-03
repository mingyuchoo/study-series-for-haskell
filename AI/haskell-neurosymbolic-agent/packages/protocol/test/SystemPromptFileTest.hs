module SystemPromptFileTest (tests) where

import Chat.Prompt qualified as Prompt
import Data.ByteString qualified as ByteString
import Data.Either (isLeft)
import Protocol.SystemPromptFile qualified as SystemPromptFile
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

tests :: [TestTree]
tests =
  [ testCase "a blank file carries no instructions" $
      assertEqual
        "blank"
        (Right Nothing)
        (SystemPromptFile.decode "/p/system-prompt.md" " \n\t\n")
  , testCase "instructions are trimmed" $
      assertEqual
        "trimmed"
        (Right (Just "- Answer in Korean."))
        (SystemPromptFile.decode "/p/system-prompt.md" "\n- Answer in Korean.\n")
  , testCase "invalid UTF-8 and oversized files are rejected" $ do
      assertBool
        "undecodable"
        (isLeft (SystemPromptFile.decode "/p/system-prompt.md" "\xff\xfe"))
      assertBool
        "oversized"
        ( isLeft
            ( SystemPromptFile.decode
                "/p/system-prompt.md"
                (ByteString.replicate (Prompt.maxSystemPromptBytes + 1) 120)
            )
        )
  ]
