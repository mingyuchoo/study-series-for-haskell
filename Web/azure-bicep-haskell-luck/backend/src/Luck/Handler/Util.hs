module Luck.Handler.Util
    ( liftEither
    , note404
    , runDB
    ) where

import           Control.Monad.Except       (throwError)
import           Control.Monad.IO.Class     (liftIO)
import           Control.Monad.Reader       (ask)
import           Data.Pool                  (Pool)
import           Data.Text                  (Text)
import           Database.PostgreSQL.Simple (Connection)
import           Luck.App                   (AppEnv (..), AppM)
import           Luck.Error                 (DomainError (..))
import           Luck.Web.Error             (toServerError)

runDB :: (Pool Connection -> IO a) -> AppM a
runDB f = do
  env <- ask
  liftIO (f (envPool env))

liftEither :: Either DomainError a -> AppM a
liftEither = either (throwError . toServerError) pure

note404 :: Text -> Maybe a -> AppM a
note404 msg = maybe (throwError (toServerError (NotFound msg))) pure
