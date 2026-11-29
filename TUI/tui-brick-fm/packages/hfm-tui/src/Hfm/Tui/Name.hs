module Hfm.Tui.Name
  ( Name (..)
  ) where

data Name = LeftList | RightList | ThemeList
  deriving (Eq, Ord, Show)
