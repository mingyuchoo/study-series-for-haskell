module Application.Roles.Operator
  ( Operator (..)
  , silent
  ) where

import Chat.Interaction qualified as Interaction
import Kernel.Event (Event)

data Operator m = Operator
  { emit :: Event -> m ()
  , respond :: Interaction.Request -> m Interaction.Response
  }

silent :: (Applicative m) => Operator m
silent = Operator {emit = const (pure ()), respond = const (pure Interaction.Deny)}
