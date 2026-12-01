module Infrastructure.RuntimeContext
  ( RuntimeContext (..)
  , provider
  , runExclusive
  , runTurn
  , spawn
  ) where

import Data.Text (Text)
import Infrastructure.Operation qualified as Operation
import Infrastructure.Parallel (Parallel)
import Infrastructure.Process (Process)
import Infrastructure.Process qualified as Process
import Infrastructure.Profile (Profile)
import Infrastructure.Profile qualified as Profile
import Infrastructure.Scope (Scope)
import Kernel.Error (Error)
import Kernel.Provider (Provider)

data RuntimeContext = RuntimeContext
  { profile :: Profile
  , executable :: String
  , cwd :: FilePath
  , timeout :: Double
  , clientVersion :: Text
  , parallel :: Parallel
  }

provider :: RuntimeContext -> Provider
provider context = Profile.provider context.profile

runExclusive :: RuntimeContext -> (Scope -> IO (Either Error a)) -> IO (Either Error a)
runExclusive context operation =
  Operation.run context.timeout (Profile.withLock context.profile . operation)

runTurn
  :: RuntimeContext -> IO () -> (Scope -> IO (Either Error a)) -> IO (Either Error a)
runTurn context onWait operation =
  Operation.run context.timeout (Profile.withLockWaiting onWait context.profile . operation)

spawn :: RuntimeContext -> Scope -> [Text] -> IO (Either Error Process)
spawn context scope arguments = do
  description <- Process.spec context.profile context.executable context.cwd arguments
  either (pure . Left) (Process.spawn scope) description
