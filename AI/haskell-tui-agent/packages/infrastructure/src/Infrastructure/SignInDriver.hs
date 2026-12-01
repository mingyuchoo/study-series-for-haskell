module Infrastructure.SignInDriver
  ( advance
  ) where

import Data.Foldable (traverse_)
import Identity.SignIn (SignIn)
import Identity.SignIn qualified as SignIn
import Kernel.Event (Event)

advance :: (Event -> IO ()) -> SignIn -> SignIn.Signal -> IO SignIn
advance emit state signal = do
  let (next, events) = SignIn.step state signal
  traverse_ emit events
  pure next
