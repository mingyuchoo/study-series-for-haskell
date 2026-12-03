module Chat.Completion
  ( Completion (..)
  ) where

import Data.Text (Text)

data Completion = Completion
  { sessionId :: Text
  , text :: Text
  }
  deriving stock (Eq, Show)
