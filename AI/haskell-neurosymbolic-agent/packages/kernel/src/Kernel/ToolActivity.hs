module Kernel.ToolActivity
  ( Status (..)
  , Effect (..)
  , Output (..)
  , ToolActivity (..)
  , refine
  , alters
  , edited
  ) where

import Data.Text (Text)

data Status = Pending | Running | Completed | Failed
  deriving stock (Eq, Show)

data Effect
  = Inspects
  | Edits [Text]
  | Unclear
  deriving stock (Eq, Show)

data Output
  = Piece Text
  | Whole Text
  deriving stock (Eq, Show)

data ToolActivity = ToolActivity
  { id :: Text
  , name :: Maybe Text
  , status :: Status
  , effect :: Maybe Effect
  , subject :: Maybe Text
  , command :: Maybe Text
  , output :: Maybe Output
  , exit :: Maybe Int
  }
  deriving stock (Eq, Show)

refine :: Maybe Effect -> Maybe Effect -> Maybe Effect
refine known reported = case (known, reported) of
  (Just (Edits paths), Just (Edits [])) -> Just (Edits paths)
  (_, Just stated) -> Just stated
  (_, Nothing) -> known

alters :: ToolActivity -> Bool
alters activity = activity.effect /= Just Inspects

edited :: ToolActivity -> [Text]
edited activity = case activity.effect of
  Just (Edits paths) -> paths
  _ -> []
