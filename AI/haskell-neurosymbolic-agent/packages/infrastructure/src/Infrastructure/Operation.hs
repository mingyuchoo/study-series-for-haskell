module Infrastructure.Operation
  ( run
  ) where

import Data.Maybe (fromMaybe)
import Infrastructure.Scope (Scope)
import Infrastructure.Scope qualified as Scope
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import System.Timeout (timeout)

run :: Double -> (Scope -> IO (Either Error a)) -> IO (Either Error a)
run seconds operation =
  fromMaybe (Left Error.TimedOut)
    <$> timeout (round (seconds * 1000000)) (Scope.with operation)
