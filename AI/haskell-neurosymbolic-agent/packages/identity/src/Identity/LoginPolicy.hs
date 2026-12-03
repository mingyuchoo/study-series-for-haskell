module Identity.LoginPolicy
  ( validate
  ) where

import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider

validate :: Provider -> Bool -> Either Error ()
validate provider deviceCode = case (provider, deviceCode) of
  (Provider.Claude, True) -> deviceCodeUnsupported
  (Provider.Antigravity, True) -> deviceCodeUnsupported
  _ -> Right ()

deviceCodeUnsupported :: Either Error ()
deviceCodeUnsupported =
  Left (Error.InvalidInput "Device-code login is only supported by Codex")
