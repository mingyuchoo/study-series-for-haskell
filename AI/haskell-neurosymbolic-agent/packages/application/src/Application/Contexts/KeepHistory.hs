module Application.Contexts.KeepHistory
  ( Keeping (..)
  , record
  , recall
  ) where

import Application.Roles.Chronicle (Chronicle)
import Application.Roles.Chronicle qualified as Chronicle
import Data.Text (Text)
import Kernel.Error (Error)

data Keeping
  = Kept
  | Forgotten
  deriving stock (Eq, Show)

record
  :: (Applicative m) => Keeping -> Chronicle m -> Maybe Text -> Text -> m (Either Error ())
record keeping chronicle session text = case keeping of
  Kept -> chronicle.append session text
  Forgotten -> pure (Right ())

recall :: (Applicative m) => Keeping -> Chronicle m -> m (Either Error (Maybe [Text]))
recall keeping chronicle = case keeping of
  Kept -> fmap Just <$> chronicle.recent
  Forgotten -> pure (Right Nothing)
