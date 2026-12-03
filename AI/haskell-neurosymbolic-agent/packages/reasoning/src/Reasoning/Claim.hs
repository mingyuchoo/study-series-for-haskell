module Reasoning.Claim
  ( Claim
  , validate
  , toText
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe (lengthWord8)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Reasoning.Policy qualified as Policy

newtype Claim = Claim Text
  deriving stock (Eq, Show)

validate :: Text -> Either Error Claim
validate text
  | Text.null claim = Left (Error.InvalidInput "Claim must contain nonempty text")
  | lengthWord8 claim > Policy.maxClaimBytes =
      Left (Error.InvalidInput "Claim must be at most 4096 bytes")
  | Text.any (== '\NUL') claim =
      Left (Error.InvalidInput "Claim must not contain NUL characters")
  | otherwise = Right (Claim claim)
  where
    claim = Text.strip text

toText :: Claim -> Text
toText (Claim text) = text
