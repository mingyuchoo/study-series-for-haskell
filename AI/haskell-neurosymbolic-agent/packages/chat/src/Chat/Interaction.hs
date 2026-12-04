module Chat.Interaction
  ( Question (..)
  , Request (..)
  , Response (..)
  , maxQuestions
  , validateQuestions
  ) where

import Data.List (group, sort)
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error

data Question = Question
  { id :: Text
  , text :: Text
  , options :: [Text]
  , multiSelect :: Bool
  }
  deriving stock (Eq, Show)

data Request
  = ToolPermission {tool :: Text, input :: Text}
  | CommandApproval {command :: Maybe Text, reason :: Maybe Text}
  | FileChangeApproval {reason :: Maybe Text}
  | Questions [Question]
  | StatementApproval {claim :: Text, definitions :: Maybe Text, statement :: Text}
  | PropertyApproval {claim :: Text, invocation :: Text, program :: Text}
  deriving stock (Eq, Show)

data Response
  = Allow
  | Deny
  | Answers [(Text, [Text])]
  | Cancelled
  deriving stock (Eq, Show)

{-@ maxQuestions :: {v:Int | v == 16} @-}
maxQuestions :: Int
maxQuestions = 16

hasUniqueNonemptyIds :: [Question] -> Bool
hasUniqueNonemptyIds questions =
  not (any Text.null ids) && length (group (sort ids)) == length ids
  where
    ids = map (.id) questions

{-@ validateQuestions :: [Question] -> Either Error {v:[Question] | 0 < len v && len v <= 16} @-}
validateQuestions :: [Question] -> Either Error [Question]
validateQuestions questions
  | count == 0 || count > maxQuestions =
      Left (Error.ProtocolViolation "Unsupported question count")
  | not (hasUniqueNonemptyIds questions) =
      Left (Error.ProtocolViolation "Duplicate or empty question ID")
  | otherwise = Right questions
  where
    count = length questions
