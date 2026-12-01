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

commandForSystem :: String -> String
commandForSystem = \case
  "darwin" -> "open"
  _ -> "xdg-open"

describe :: IOException -> Text
describe = Text.pack . show

open :: Text -> IO (Either Text ())
open url = first describe <$> try (callProcess (commandForSystem Info.os) [Text.unpack url])

make :: Authorizer IO
make = Authorizer {openUrl = open}
