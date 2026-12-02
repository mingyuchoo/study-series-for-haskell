module Infrastructure.AntigravityChat
  ( make
  ) where

import Application.Roles.Agent (Agent (Agent))
import Application.Roles.Agent qualified as Agent
import Infrastructure.AntigravityConnection qualified as AntigravityConnection
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.TurnDriver qualified as TurnDriver
import Kernel.Provider qualified as Provider
import Protocol.AntigravityTurn qualified as Machine

make :: RuntimeContext -> Agent IO
make context =
  Agent
    { provider = Provider.Antigravity
    , prompt =
        TurnDriver.overRpc
          AntigravityConnection.withConnection
          Machine.start
          Machine.step
          Machine.need
          context
    }
