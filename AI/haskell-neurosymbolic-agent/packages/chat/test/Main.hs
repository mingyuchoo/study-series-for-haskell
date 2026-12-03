module Main (main) where

import ConversationTest qualified
import InteractionTest qualified
import PolicyTest qualified
import PromptTest qualified
import Test.Tasty (defaultMain, testGroup)
import TurnTest qualified

main :: IO ()
main =
  defaultMain $
    testGroup
      "chat"
      [ testGroup "policy" PolicyTest.tests
      , testGroup "prompt" PromptTest.tests
      , testGroup "conversation" ConversationTest.tests
      , testGroup "interaction" InteractionTest.tests
      , testGroup "turn" TurnTest.tests
      ]
