module Luck.App
    ( AppEnv (..)
    , AppM
    , runAppM
    ) where

import           Control.Monad.Reader       (ReaderT, runReaderT)
import           Data.Pool                  (Pool)
import           Database.PostgreSQL.Simple (Connection)
import           Luck.Config                (Config)
import           Luck.Email                 (EmailSender)
import           Servant                    (Handler)
import           Servant.Auth.Server        (JWTSettings)

data AppEnv = AppEnv
  { envPool   :: Pool Connection
  , envJwt    :: JWTSettings
  , envConfig :: Config
  , envEmail  :: EmailSender
  }

type AppM = ReaderT AppEnv Handler

runAppM :: AppEnv -> AppM a -> Handler a
runAppM env action = runReaderT action env
