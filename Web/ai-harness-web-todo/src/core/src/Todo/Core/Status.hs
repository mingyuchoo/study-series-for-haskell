{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE LambdaCase         #-}

module Todo.Core.Status
  ( TransitionError (..)
  , allowedTransitions
  , canTransition
  , isTerminal
  , transition
  ) where

import Todo.Core.Types (Status (..))

data TransitionError = SameStatus Status
                     | ForbiddenTransition Status Status
  deriving stock (Eq, Show)

allowedTransitions :: Status -> [Status]
allowedTransitions = \case
  Pending -> [InProgress, Done, Archived]
  InProgress -> [Pending, Done, Archived]
  Done -> [Pending, Archived]
  Archived -> []

isTerminal :: Status -> Bool
isTerminal = null . allowedTransitions

canTransition :: Status -> Status -> Bool
canTransition from to = to `elem` allowedTransitions from

transition :: Status -> Status -> Either TransitionError Status
transition from to
  | from == to = Left (SameStatus from)
  | canTransition from to = Right to
  | otherwise = Left (ForbiddenTransition from to)
