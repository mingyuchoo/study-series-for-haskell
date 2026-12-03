module Application.Roles.Agent
  ( Agent (..)
  ) where

import Application.Roles.Operator (Operator)
import Chat.Completion (Completion)
import Chat.Prompt (Prompt)
import Kernel.Error (Error)
import Kernel.Provider (Provider)

data Agent m = Agent
  { provider :: Provider
  , prompt :: Prompt -> Operator m -> m (Either Error Completion)
  }
