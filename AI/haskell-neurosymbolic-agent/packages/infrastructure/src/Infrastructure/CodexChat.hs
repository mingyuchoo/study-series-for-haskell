module Infrastructure.CodexChat
  ( make
  ) where

import Application.Roles.Agent (Agent (Agent))
import Application.Roles.Agent qualified as Agent
import Infrastructure.CodexConnection qualified as CodexConnection
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.TurnDriver qualified as TurnDriver
import Kernel.Provider qualified as Provider
import Protocol.CodexTurn qualified as Machine

make :: RuntimeContext -> Agent IO
make context =
  Agent
    { provider = Provider.Codex
    , prompt =
        TurnDriver.overRpc
          CodexConnection.withConnection
          Machine.start
          Machine.step
          Machine.need
          context
    }
