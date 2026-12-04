module Reasoning.Repair
  ( Limit
  , Repair (..)
  , Signal (..)
  , Outcome (..)
  , Move (..)
  , maxAttempts
  , admit
  , allowed
  , idle
  , step
  , request
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Read qualified as Read
import Kernel.Error (Error)
import Kernel.Error qualified as Error

{-@ newtype Limit = Limit {granted :: {v:Int | 1 <= v && v <= 5}} @-}
newtype Limit = Limit Int
  deriving stock (Eq, Show)

{-@ data Repair = Resting | Mending {mended :: {v:Int | 1 <= v}} @-}
data Repair
  = Resting
  | Mending {attempt :: Int}
  deriving stock (Eq, Show)

data Signal
  = Broke
  | Fixed
  | Stalled
  | Halted
  deriving stock (Eq, Show)

data Outcome
  = Repaired {attempts :: Int}
  | Exhausted {attempts :: Int}
  | Unchanged {attempts :: Int}
  deriving stock (Eq, Show)

{-@ data Move
      = Ask {asked :: {v:Int | 1 <= v}, ceiling :: {v:Int | asked <= v}}
      | Stop {reached :: Outcome}
      | Wait
  @-}
data Move
  = Ask {attempt :: Int, limit :: Int}
  | Stop Outcome
  | Wait
  deriving stock (Eq, Show)

{-@ maxAttempts :: {v:Int | v == 5} @-}
maxAttempts :: Int
maxAttempts = 5

refusal :: Error
refusal =
  Error.InvalidInput
    ("The number of repair attempts must be between 1 and " <> Text.pack (show maxAttempts))

admit :: Text -> Either Error Limit
admit text = case Read.decimal (Text.strip text) of
  Right (count, rest)
    | Text.null rest && count >= 1 && count <= toInteger maxAttempts ->
        Right (Limit (fromInteger count))
  _ -> Left refusal

{-@ allowed :: Limit -> {v:Int | 1 <= v && v <= 5} @-}
allowed :: Limit -> Int
allowed (Limit count) = count

idle :: Repair
idle = Resting

step :: Limit -> Repair -> Signal -> (Repair, Move)
step granted state signal = case (state, signal) of
  (_, Halted) -> (Resting, Wait)
  (Resting, Broke) -> (Mending {attempt = 1}, Ask {attempt = 1, limit})
  (Mending {attempt}, Broke)
    | attempt < limit -> (Mending {attempt = attempt + 1}, Ask {attempt = attempt + 1, limit})
    | otherwise -> (Resting, Stop Exhausted {attempts = attempt})
  (Mending {attempt}, Fixed) -> (Resting, Stop Repaired {attempts = attempt})
  (Mending {attempt}, Stalled) -> (Resting, Stop Unchanged {attempts = attempt})
  (Resting, _) -> (Resting, Wait)
  where
    limit = allowed granted

request :: Int -> Int -> Text
request attempt limit =
  Text.intercalate
    "\n"
    [ "The harness is asking you to repair this (attempt "
        <> Text.pack (show attempt)
        <> " of "
        <> Text.pack (show limit)
        <> "); the user did not write this message."
    , "Fix the code so that the project check above passes."
    , "Do not weaken, skip or delete tests to make it pass, and do not change the check itself."
    , "Do not run the check yourself: the harness runs it again after your turn and reports the result."
    ]
