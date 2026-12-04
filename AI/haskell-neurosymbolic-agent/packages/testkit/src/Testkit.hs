module Testkit
  ( ok
  , errorMessage
  , checkError
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import GHC.Stack (HasCallStack)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Test.Tasty.HUnit (Assertion, assertEqual)

ok :: (HasCallStack) => Either Error a -> a
ok = either (error . Text.unpack . Error.toMessage) id

errorMessage :: Either Error a -> Text
errorMessage = either Error.toMessage (const "ok")

checkError :: String -> Error -> Either Error a -> Assertion
checkError label expected result =
  assertEqual label (Error.toMessage expected) (errorMessage result)
