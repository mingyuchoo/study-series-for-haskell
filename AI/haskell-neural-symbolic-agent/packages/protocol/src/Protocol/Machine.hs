module Protocol.Machine
  ( Input (..)
  , Command (..)
  , Need (..)
  ) where

import Chat.Completion (Completion)
import Chat.Interaction qualified as Interaction
import Data.Aeson (Value)
import Kernel.Error (Error)
import Kernel.Event (Event)

data Input
  = Received Value
  | Decided Interaction.Response
  | Exited (Either Error ())
  deriving stock (Eq, Show)

data Command
  = Send Value
  | Emit Event
  | CloseInput
  deriving stock (Eq, Show)

data Need
  = Message
  | Decision Interaction.Request
  | Exit
  | Halt (Either Error Completion)
  deriving stock (Eq, Show)
