module InteractionTest (tests) where

import Chat.Interaction (Question (Question))
import Chat.Interaction qualified as Interaction
import Data.Either (isRight)
import Data.Text (Text)
import Data.Text qualified as Text
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

question :: Text -> Question
question identifier =
  Question {id = identifier, text = identifier, options = [], multiSelect = False}

accepted :: [Question] -> Bool
accepted = isRight . Interaction.validateQuestions

tests :: [TestTree]
tests =
  [ testCase "question sets are validated" $ do
      assertEqual "one" True (accepted [question "a"])
      assertEqual "none" False (accepted [])
      assertEqual "duplicate" False (accepted [question "a", question "a"])
      assertEqual "empty id" False (accepted [question ""])
      assertEqual
        "too many"
        False
        (accepted [question (Text.pack (show index)) | index <- [0 .. Interaction.maxQuestions]])
  ]
