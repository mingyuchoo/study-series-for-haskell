module Infrastructure.SystemBrowser
  ( commandForSystem
  , make
  ) where

import Application.Roles.Authorizer (Authorizer (Authorizer))
import Application.Roles.Authorizer qualified as Authorizer
import Control.Exception (IOException, try)
import Data.Bifunctor (first)
import Data.Text (Text)
import Data.Text qualified as Text
import System.Info qualified as Info
import System.Process (callProcess)

commandForSystem :: String -> (String, [String])
commandForSystem = \case
  "darwin" -> ("open", [])
  "mingw32" -> ("rundll32", ["url.dll,FileProtocolHandler"])
  _ -> ("xdg-open", [])

describe :: IOException -> Text
describe = Text.pack . show

open :: Text -> IO (Either Text ())
open url = first describe <$> try (callProcess command (arguments <> [Text.unpack url]))
  where
    (command, arguments) = commandForSystem Info.os

make :: Authorizer IO
make = Authorizer {openUrl = open}
