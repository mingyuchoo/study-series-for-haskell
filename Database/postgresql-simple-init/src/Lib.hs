module Lib
  ( runApp
  ) where

import Adapters.PostgresRepository (PostgresRepo, initSchema, runWith)

import Application.UseCases
  ( createUserUC
  , deleteUserUC
  , getUserUC
  , listAllUsers
  , seedSampleData
  , updateUserUC
  )

import Control.Monad (join, void)

import Data.ByteString.Char8 qualified as BS
import Data.ByteString.Lazy.Char8 qualified as LBS

import Domain.Model (User (..))

import Infrastructure.Postgres (loadConnectInfoFromEnv, withConnection)

import Network.HTTP.Types (status200, status404)
import Network.Wai (Application, responseLBS)
import Network.Wai qualified as Wai
import Network.Wai.Handler.Warp (run)

import Text.Read (readMaybe)

mkApp :: (forall a. PostgresRepo a -> IO a) -> Application
mkApp runRepoAction req respond = case (requestMethod, pathInfo) of
  ("GET", []) -> respond $ ok "OK"
  ("GET", ["health"]) -> respond $ ok "healthy"
  ("GET", ["users"]) -> do
    users <- runRepoAction (listAllUsers :: PostgresRepo [User])
    respond $ ok (LBS.pack (unlines (map render users)))
  ("GET", ["users", "detail"]) -> do
    case lookupIntParam "id" of
      Nothing -> respond $ notFoundMsg "missing or invalid id"
      Just i -> do
        mu <- runRepoAction (getUserUC i :: PostgresRepo (Maybe User))
        case mu of
          Nothing -> respond $ notFoundMsg "user not found"
          Just u  -> respond $ ok (LBS.pack (render u))
  ("POST", ["users"]) ->
    case (lookupIntParam "id", lookupTextParam "name") of
      (Just i, Just n) -> do
        ok' <- runRepoAction (createUserUC (User i n) :: PostgresRepo Bool)
        case ok' of
          True  -> respond $ ok (LBS.pack "created")
          False -> respond $ ok (LBS.pack "skipped")
      _ -> respond $ notFoundMsg "missing id or name"
  ("PUT", ["users"]) ->
    case (lookupIntParam "id", lookupTextParam "name") of
      (Just i, Just n) -> do
        ok' <- runRepoAction (updateUserUC (User i n) :: PostgresRepo Bool)
        case ok' of
          True  -> respond $ ok (LBS.pack "updated")
          False -> respond $ ok (LBS.pack "not-updated")
      _ -> respond $ notFoundMsg "missing id or name"
  ("DELETE", ["users"]) ->
    case lookupIntParam "id" of
      Just i -> do
        ok' <- runRepoAction (deleteUserUC i :: PostgresRepo Bool)
        case ok' of
          True  -> respond $ ok (LBS.pack "deleted")
          False -> respond $ ok (LBS.pack "not-deleted")
      _ -> respond $ notFoundMsg "missing id"
  _ -> respond notFound
  where
    requestMethod = Wai.requestMethod req
    pathInfo = Wai.pathInfo req
    qs = Wai.queryString req
    ok = responseLBS status200 [("Content-Type", "text/plain; charset=utf-8")]
    notFound =
      responseLBS
        status404
        [("Content-Type", "text/plain")]
        (LBS.pack "not found")
    notFoundMsg m = responseLBS status404 [("Content-Type", "text/plain")] (LBS.pack m)
    render (User i n) = show i <> ": " <> n
    lookupParam k = join (lookup (BS.pack k) qs)
    lookupTextParam k = fmap BS.unpack (lookupParam k)
    lookupIntParam k = lookupTextParam k >>= readMaybe

runApp :: IO ()
runApp = do
  ci <- loadConnectInfoFromEnv
  withConnection ci $ \conn -> do
    initSchema conn
    void $ runWith conn (seedSampleData :: PostgresRepo Bool)
  putStrLn "[boot] 서버 시작: http://0.0.0.0:8000"
  withConnection ci $ \conn ->
    run 8000 (mkApp (runWith conn))
